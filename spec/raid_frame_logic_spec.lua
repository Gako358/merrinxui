describe("RaidFrameLogic", function()
	local L

	local CLASS_BUFF_IDS = {
		1126,
		5232,
		6756,
		5234,
		8907,
		9884,
		9885,
		21849,
		21850,
		467,
		782,
		1075,
		8914,
		9756,
		9910,
		1459,
		1460,
		1461,
		10156,
		10157,
		23028,
		1243,
		1244,
		1245,
		2791,
		10937,
		10938,
		21562,
		21564,
		14752,
		14818,
		14819,
		27681,
		19740,
		19742,
		20217,
	}

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/RaidFrameLogic.lua"))("MerrinxUI", ns)
		L = ns.RaidFrameLogic
	end)

	it("S-03 constants match the plan exactly", function()
		assert.are.same({ "party", "raid20", "raid40", "mainTank" }, L.LAYOUTS)
		assert.are.same({ "party", "raid20", "raid40" }, L.GROUP_LAYOUTS)
		assert.are.same({ party = 5, raid20 = 20, raid40 = 40, mainTank = 8 }, L.MAX_UNITS)
		assert.are.same({ party = "Party", raid20 = "Raid 20", raid40 = "Raid 40", mainTank = "Main Tanks" }, L.LABELS)
		assert.are.same({
			party = "[@raid6,exists] hide; [group] show; hide",
			raid20 = "[@raid21,exists] hide; [@raid6,exists] show; hide",
			raid40 = "[@raid21,exists] show; hide",
			mainTank = "[group:raid] show; hide",
			solo = "[group] hide; show",
		}, L.VISIBILITY)
		assert.are.same({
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
		}, L.ATTRIBUTE_ORDER)
		assert.are.same({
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
		}, L.CLASS_ORDER)
		assert.are.same({
			buffsMine = "HELPFUL|PLAYER",
			buffsAny = "HELPFUL",
			center = "HARMFUL|IMPORTANT",
			dispelMine = "HARMFUL|RAID",
			dispelAny = "HARMFUL|RAID_PLAYER_DISPELLABLE",
			important = "HARMFUL|IMPORTANT",
			allDebuffs = "HARMFUL",
			allBuffs = "HELPFUL",
			buffsRaid = "HELPFUL|RAID_IN_COMBAT",
		}, L.FILTERS)
		assert.are.same(
			{ all = "HARMFUL", raid = "HARMFUL|RAID_IN_COMBAT", dispellable = "HARMFUL|RAID" },
			L.DEBUFF_SCOPES
		)
		assert.are.same({
			"HARMFUL",
			"HELPFUL",
			"HELPFUL|PLAYER",
			"HARMFUL|RAID",
			"HARMFUL|RAID_PLAYER_DISPELLABLE",
			"HARMFUL|RAID_IN_COMBAT",
			"HARMFUL|IMPORTANT",
			"HELPFUL|RAID_IN_COMBAT",
		}, L.FILTER_TOKENS)
		assert.are.same(
			{ Magic = { 0.2, 0.6, 1 }, Curse = { 0.6, 0, 1 }, Disease = { 0.6, 0.4, 0 }, Poison = { 0, 0.6, 0 } },
			L.DISPEL_COLORS
		)
		assert.are.same({ 0.2, 0.75, 0.3 }, L.DEFAULT_HEALTH)
		assert.are.same({ 0.35, 0.35, 0.35 }, L.STATUS_COLOR)
		assert.are.equal("Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES", L.ROLE_TEXTURE)
		assert.are.same({
			ready = "Interface\\RaidFrame\\ReadyCheck-Ready",
			notready = "Interface\\RaidFrame\\ReadyCheck-NotReady",
			waiting = "Interface\\RaidFrame\\ReadyCheck-Waiting",
		}, L.READY_TEXTURES)
		assert.are.equal("Interface\\RaidFrame\\Raid-Icon-Rez", L.REZ_TEXTURE)
		assert.are.equal("Interface\\GroupFrame\\UI-Group-LeaderIcon", L.LEADER_TEXTURE)
		assert.are.equal("Interface\\GroupFrame\\UI-Group-AssistantIcon", L.ASSIST_TEXTURE)
		assert.are.same({
			renew = "Interface\\Icons\\Spell_Holy_Renew",
			swp = "Interface\\Icons\\Spell_Shadow_ShadowWordPain",
			poison = "Interface\\Icons\\Spell_Nature_CorrosiveBreath",
			curse = "Interface\\Icons\\Spell_Shadow_CurseOfSargeras",
			boss = "Interface\\Icons\\Spell_Shadow_DeathScream",
			shield = "Interface\\Icons\\Spell_Holy_PowerWordShield",
			shieldWall = "Interface\\Icons\\Ability_Warrior_ShieldWall",
		}, L.SAMPLE_ICONS)
		assert.are.equal(1, L.BORDER)
		assert.are.equal(2, L.DISPEL_THICKNESS)
		assert.are.equal(2, L.AURA_INSET)
		assert.are.equal(1, L.AURA_SPACING)
		assert.are.equal(4, L.DISPEL_STYLE_CUSTOM)
		assert.is_nil(L.PROBE_ABSENT_SPELL)
		assert.are.same({ vertical = "Vertical", horizontal = "Horizontal" }, L.GROW_VALUES)
		assert.are.same({ group = "Group", role = "Role", class = "Class", name = "Name" }, L.SORT_VALUES)
		assert.are.same({
			TOPLEFT = "Top left",
			TOP = "Top",
			TOPRIGHT = "Top right",
			LEFT = "Left",
			CENTER = "Center",
			RIGHT = "Right",
			BOTTOMLEFT = "Bottom left",
			BOTTOM = "Bottom",
			BOTTOMRIGHT = "Bottom right",
		}, L.ANCHOR_VALUES)
		assert.are.same(
			{ AUTO = "Automatic", RIGHT = "Right", LEFT = "Left", UP = "Up", DOWN = "Down" },
			L.GROWTH_VALUES
		)
		assert.are.same({ "Magic", "Curse", "Disease", "Poison" }, L.DISPEL_TYPES)
		assert.are.same({ border = "Border", tint = "Health tint", both = "Border and tint" }, L.DISPEL_STYLE_VALUES)
		assert.are.same(
			{ all = "All debuffs", raid = "Raid debuffs", dispellable = "Dispellable by me" },
			L.SCOPE_VALUES
		)
		assert.are.same({
			border = "Border",
			tint = "Health tint",
			glow = "Glow",
			borderTint = "Border and tint",
			borderGlow = "Border and glow",
			tintGlow = "Tint and glow",
			all = "Border, tint and glow",
		}, L.AGGRO_STYLE_VALUES)
		assert.are.same({ [1] = "Any threat", [2] = "Has aggro", [3] = "Tanking only" }, L.AGGRO_LEVEL_VALUES)
		assert.are.same({ "threat", "aggro", "tanking" }, L.AGGRO_COLOR_KEYS)
		assert.are.same({
			{ 0.49, 0.51, 0.5, 1 },
			{ 0.49, 0.51, 0, 0.5 },
			{ 0.5, 1, 0.49, 0.51 },
			{ 0, 0.5, 0.49, 0.51 },
		}, L.AGGRO_GLOW_COORDS)
	end)

	it("HEALER_BUFFS and DEFENSIVE_BUFFS are disjoint flat arrays of spell IDs", function()
		local seen = {}
		for _, id in ipairs(L.HEALER_BUFFS) do
			assert.are.equal("number", type(id))
			assert.is_nil(seen[id])
			seen[id] = true
		end
		for _, id in ipairs(L.DEFENSIVE_BUFFS) do
			assert.are.equal("number", type(id))
			assert.is_nil(seen[id])
			seen[id] = true
		end
	end)

	it("HEALER_BUFFS lists every Forever healer rank and landing aura ID", function()
		assert.are.equal(81, #L.HEALER_BUFFS)
		local seen = {}
		for _, id in ipairs(L.HEALER_BUFFS) do
			seen[id] = true
		end
		local newIds = {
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
			401859,
			1240826,
			1240827,
			401877,
			1240848,
			1240849,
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
		}
		for _, id in ipairs(newIds) do
			assert.is_true(seen[id] == true, "missing " .. id)
		end
	end)

	it("HEALER_BUFFS never contains long class buffs", function()
		local seen = {}
		for _, id in ipairs(L.HEALER_BUFFS) do
			seen[id] = true
		end
		for _, id in ipairs(CLASS_BUFF_IDS) do
			assert.is_nil(seen[id])
		end
	end)

	it("LayoutForCount maps roster size to layout keys", function()
		assert.are.equal("solo", L.LayoutForCount(0))
		assert.are.equal("party", L.LayoutForCount(1))
		assert.are.equal("party", L.LayoutForCount(5))
		assert.are.equal("raid20", L.LayoutForCount(6))
		assert.are.equal("raid20", L.LayoutForCount(20))
		assert.are.equal("raid40", L.LayoutForCount(21))
		assert.are.equal("raid40", L.LayoutForCount(40))
	end)

	it("SortAttributes maps sort keys to header attributes and falls back to group", function()
		assert.are.same({ "GROUP", "1,2,3,4,5,6,7,8", "INDEX" }, L.SortAttributes("group"))
		assert.are.same({ "ASSIGNEDROLE", "TANK,HEALER,DAMAGER,NONE", "INDEX" }, L.SortAttributes("role"))
		assert.are.same({ "CLASS", table.concat(L.CLASS_ORDER, ","), "INDEX" }, L.SortAttributes("class"))
		assert.are.same({ false, false, "NAME" }, L.SortAttributes("name"))
		assert.are.same({ "GROUP", "1,2,3,4,5,6,7,8", "INDEX" }, L.SortAttributes("unknown"))
	end)

	it("GrowAttributes builds point and column attributes for vertical and horizontal growth", function()
		assert.are.same(
			{ point = "TOP", xOffset = 0, yOffset = -2, columnAnchorPoint = "LEFT", columnSpacing = 2 },
			L.GrowAttributes("vertical", 2)
		)
		assert.are.same(
			{ point = "LEFT", xOffset = 2, yOffset = 0, columnAnchorPoint = "TOP", columnSpacing = 2 },
			L.GrowAttributes("horizontal", 2)
		)
	end)

	it("HeaderAttributes builds party defaults combining sort and grow attributes", function()
		local cfg = {
			width = 120,
			height = 48,
			spacing = 2,
			unitsPerColumn = 5,
			grow = "vertical",
			sort = "group",
			showPlayer = true,
		}
		assert.are.same({
			["mui-width"] = 120,
			["mui-height"] = 48,
			showParty = true,
			showRaid = true,
			showPlayer = true,
			showSolo = false,
			groupFilter = "1,2,3,4,5,6,7,8",
			groupBy = "GROUP",
			groupingOrder = "1,2,3,4,5,6,7,8",
			sortMethod = "INDEX",
			sortDir = "ASC",
			point = "TOP",
			xOffset = 0,
			yOffset = -2,
			columnAnchorPoint = "LEFT",
			columnSpacing = 2,
			maxColumns = 1,
			unitsPerColumn = 5,
		}, L.HeaderAttributes("party", cfg))
	end)

	it("HeaderAttributes marks raid layouts showParty false and computes raid40 columns", function()
		local raid40 = {
			width = 72,
			height = 34,
			spacing = 1,
			unitsPerColumn = 5,
			grow = "vertical",
			sort = "group",
			showPlayer = false,
		}
		local attrs = L.HeaderAttributes("raid40", raid40)
		assert.is_false(attrs.showParty)
		assert.is_true(attrs.showRaid)
		assert.are.equal(8, attrs.maxColumns)
		assert.are.equal(-1, attrs.yOffset)
		assert.are.equal(1, attrs.columnSpacing)
	end)

	it("HeaderAttributes clamps unitsPerColumn to MAX_UNITS", function()
		local raid20 = {
			width = 90,
			height = 40,
			spacing = 2,
			unitsPerColumn = 99,
			grow = "vertical",
			sort = "group",
			showPlayer = false,
		}
		local attrs = L.HeaderAttributes("raid20", raid20)
		assert.are.equal(20, attrs.unitsPerColumn)
		assert.are.equal(1, attrs.maxColumns)
	end)

	it("HeaderAttributes ignores sort for mainTank and forces role grouping", function()
		local mainTank = {
			width = 100,
			height = 32,
			spacing = 2,
			unitsPerColumn = 8,
			grow = "vertical",
			sort = "group",
			showPlayer = false,
		}
		assert.are.same({
			["mui-width"] = 100,
			["mui-height"] = 32,
			showParty = false,
			showRaid = true,
			showPlayer = true,
			showSolo = false,
			groupFilter = "MAINTANK,MAINASSIST",
			groupBy = "ROLE",
			groupingOrder = "MAINTANK,MAINASSIST",
			sortMethod = "INDEX",
			sortDir = "ASC",
			point = "TOP",
			xOffset = 0,
			yOffset = -2,
			columnAnchorPoint = "LEFT",
			columnSpacing = 2,
			maxColumns = 1,
			unitsPerColumn = 8,
		}, L.HeaderAttributes("mainTank", mainTank))
	end)

	it("HeaderAttributes applies sort name to raid20 and keeps the group filter", function()
		local raid20 = {
			width = 90,
			height = 40,
			spacing = 2,
			unitsPerColumn = 5,
			grow = "vertical",
			sort = "name",
			showPlayer = false,
		}
		local attrs = L.HeaderAttributes("raid20", raid20)
		assert.are.equal("1,2,3,4,5,6,7,8", attrs.groupFilter)
		assert.is_false(attrs.groupBy)
		assert.is_false(attrs.groupingOrder)
		assert.are.equal("NAME", attrs.sortMethod)
	end)

	it("Bounds computes the grid size for each layout and honours horizontal grow", function()
		assert.are.same(
			{ 120, 248 },
			{ L.Bounds("party", { width = 120, height = 48, spacing = 2, unitsPerColumn = 5, grow = "vertical" }) }
		)
		assert.are.same(
			{ 366, 208 },
			{ L.Bounds("raid20", { width = 90, height = 40, spacing = 2, unitsPerColumn = 5, grow = "vertical" }) }
		)
		assert.are.same(
			{ 583, 174 },
			{ L.Bounds("raid40", { width = 72, height = 34, spacing = 1, unitsPerColumn = 5, grow = "vertical" }) }
		)
		assert.are.same(
			{ 100, 270 },
			{ L.Bounds("mainTank", { width = 100, height = 32, spacing = 2, unitsPerColumn = 8, grow = "vertical" }) }
		)
		assert.are.same(
			{ 608, 48 },
			{ L.Bounds("party", { width = 120, height = 48, spacing = 2, unitsPerColumn = 5, grow = "horizontal" }) }
		)
	end)

	it("GridPositions lays out units in columns of unitsPerColumn and honours horizontal grow", function()
		local partyCfg = { width = 120, height = 48, spacing = 2, unitsPerColumn = 5, grow = "vertical" }
		assert.are.same(
			{ { x = 0, y = 0 }, { x = 0, y = -50 }, { x = 0, y = -100 } },
			L.GridPositions("party", partyCfg, 3)
		)

		local raid20Cfg = { width = 90, height = 40, spacing = 2, unitsPerColumn = 5, grow = "vertical" }
		local positions = L.GridPositions("raid20", raid20Cfg, 7)
		assert.are.same({ x = 92, y = 0 }, positions[6])

		local horizontalCfg = { width = 120, height = 48, spacing = 2, unitsPerColumn = 5, grow = "horizontal" }
		assert.are.same({ { x = 0, y = 0 }, { x = 122, y = 0 } }, L.GridPositions("party", horizontalCfg, 2))
	end)

	it("BarHeights splits the frame height between health and power", function()
		assert.are.same({ 41, 4 }, { L.BarHeights(48, true, 4) })
		assert.are.same({ 30, 0 }, { L.BarHeights(32, false, 3) })
		assert.are.same({ 3, 4 }, { L.BarHeights(10, true, 12) })
		assert.are.same({ 46, 0 }, { L.BarHeights(48, true, 0) })
	end)

	it("AuraPoint anchors the aura container to the content frame corner and insets inward", function()
		assert.are.same({ "BOTTOMLEFT", "BOTTOMLEFT", 2, 2 }, { L.AuraPoint("BOTTOMLEFT", 2) })
		assert.are.same({ "TOPRIGHT", "TOPRIGHT", -2, -2 }, { L.AuraPoint("TOPRIGHT", 2) })
		assert.are.same({ "TOPLEFT", "TOPLEFT", 2, -2 }, { L.AuraPoint("TOPLEFT", 2) })
		assert.are.same({ "BOTTOMRIGHT", "BOTTOMRIGHT", -2, 2 }, { L.AuraPoint("BOTTOMRIGHT", 2) })
		assert.are.same({ "CENTER", "CENTER", 0, 0 }, { L.AuraPoint("CENTER", 2) })
		assert.are.same({ "BOTTOMLEFT", "BOTTOMLEFT", 2, 2 }, { L.AuraPoint("unknown", 2) })
	end)

	it("AuraPoint also anchors the 4 edge points and applies the extra x/y offset", function()
		assert.are.same({ "TOP", "TOP", 0, -2 }, { L.AuraPoint("TOP", 2) })
		assert.are.same({ "BOTTOM", "BOTTOM", 0, 2 }, { L.AuraPoint("BOTTOM", 2) })
		assert.are.same({ "LEFT", "LEFT", 2, 0 }, { L.AuraPoint("LEFT", 2) })
		assert.are.same({ "RIGHT", "RIGHT", -2, 0 }, { L.AuraPoint("RIGHT", 2) })
		assert.are.same({ "LEFT", "LEFT", 5, 4 }, { L.AuraPoint("LEFT", 2, 3, 4) })
		assert.are.same({ "TOPRIGHT", "TOPRIGHT", -12, -22 }, { L.AuraPoint("TOPRIGHT", 2, -10, -20) })
	end)

	it("AuraGrowth flows right from left anchors and left from right anchors", function()
		assert.are.equal("RIGHT", L.AuraGrowth("BOTTOMLEFT"))
		assert.are.equal("RIGHT", L.AuraGrowth("TOPLEFT"))
		assert.are.equal("RIGHT", L.AuraGrowth("CENTER"))
		assert.are.equal("RIGHT", L.AuraGrowth("TOP"))
		assert.are.equal("RIGHT", L.AuraGrowth("BOTTOM"))
		assert.are.equal("RIGHT", L.AuraGrowth("LEFT"))
		assert.are.equal("LEFT", L.AuraGrowth("RIGHT"))
		assert.are.equal("LEFT", L.AuraGrowth("TOPRIGHT"))
		assert.are.equal("LEFT", L.AuraGrowth("BOTTOMRIGHT"))
	end)

	it("ResolveGrowth keeps an explicit direction and falls back to AuraGrowth for AUTO", function()
		assert.are.equal("LEFT", L.ResolveGrowth("TOPRIGHT", "AUTO"))
		assert.are.equal("RIGHT", L.ResolveGrowth("BOTTOMLEFT", "AUTO"))
		assert.are.equal("UP", L.ResolveGrowth("TOPRIGHT", "UP"))
		assert.are.equal("DOWN", L.ResolveGrowth("BOTTOMLEFT", "DOWN"))
		assert.are.equal("LEFT", L.ResolveGrowth("BOTTOMLEFT", "LEFT"))
	end)

	it("GrowthOffset steps icons along the resolved growth direction", function()
		assert.are.same({ 0, 0 }, { L.GrowthOffset("RIGHT", 1, 16, 1) })
		assert.are.same({ 34, 0 }, { L.GrowthOffset("RIGHT", 3, 16, 1) })
		assert.are.same({ -15, 0 }, { L.GrowthOffset("LEFT", 2, 14, 1) })
		assert.are.same({ 0, -34 }, { L.GrowthOffset("DOWN", 3, 16, 1) })
		assert.are.same({ 0, 15 }, { L.GrowthOffset("UP", 2, 14, 1) })
	end)

	it("AuraFlow pins the first icon at corner/side anchors and nils out for centred anchors", function()
		assert.are.same({
			point = "TOPRIGHT",
			relPoint = "TOPRIGHT",
			x = -2,
			y = -2,
			axis = "HORIZONTAL",
			growX = "LEFT",
			growY = "DOWN",
		}, L.AuraFlow("TOPRIGHT", "AUTO", 2, 0, 0, 20))

		assert.are.same({
			point = "TOPLEFT",
			relPoint = "TOPRIGHT",
			x = -22,
			y = -2,
			axis = "HORIZONTAL",
			growX = "RIGHT",
			growY = "DOWN",
		}, L.AuraFlow("TOPRIGHT", "RIGHT", 2, 0, 0, 20))

		assert.are.same({
			point = "TOPRIGHT",
			relPoint = "RIGHT",
			x = -2,
			y = 10,
			axis = "VERTICAL",
			growX = "LEFT",
			growY = "DOWN",
		}, L.AuraFlow("RIGHT", "DOWN", 2, 0, 0, 20))

		assert.are.same({
			point = "TOPLEFT",
			relPoint = "LEFT",
			x = 2,
			y = 10,
			axis = "HORIZONTAL",
			growX = "RIGHT",
			growY = "DOWN",
		}, L.AuraFlow("LEFT", "AUTO", 2, 0, 0, 20))

		assert.are.same({
			point = "BOTTOMLEFT",
			relPoint = "BOTTOMLEFT",
			x = 7,
			y = 5,
			axis = "VERTICAL",
			growX = "RIGHT",
			growY = "UP",
		}, L.AuraFlow("BOTTOMLEFT", "UP", 2, 5, 3, 20))

		assert.are.same({
			point = "BOTTOMRIGHT",
			relPoint = "BOTTOMRIGHT",
			x = -2,
			y = 2,
			axis = "VERTICAL",
			growX = "LEFT",
			growY = "UP",
		}, L.AuraFlow("BOTTOMRIGHT", "UP", 2, 0, 0, 20))

		assert.is_nil(L.AuraFlow("TOP", "AUTO", 2, 0, 0, 20))
		assert.is_nil(L.AuraFlow("BOTTOM", "UP", 2, 0, 0, 20))
		assert.is_nil(L.AuraFlow("CENTER", "LEFT", 2, 0, 0, 20))
	end)

	it("StatusText reports offline, ghost or dead, else nothing", function()
		assert.are.equal("Offline", L.StatusText(false, false, false))
		assert.are.equal("Ghost", L.StatusText(true, true, true))
		assert.are.equal("Dead", L.StatusText(true, true, false))
		assert.is_nil(L.StatusText(true, false, false))
		assert.is_nil(L.StatusText(nil, nil, nil))
	end)

	it("HealthColor prioritises status, then class colour, then the default", function()
		local classColors = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43 } }
		assert.are.same({ 0.35, 0.35, 0.35 }, { L.HealthColor("WARRIOR", true, "Dead", classColors) })
		assert.are.same({ 0.78, 0.61, 0.43 }, { L.HealthColor("WARRIOR", true, nil, classColors) })
		assert.are.same({ 0.2, 0.75, 0.3 }, { L.HealthColor("WARRIOR", false, nil, classColors) })
		assert.are.same({ 0.2, 0.75, 0.3 }, { L.HealthColor("UNKNOWN", true, nil, classColors) })
	end)

	it("ThreatColor maps numeric threat status to a border colour", function()
		assert.are.same({ 1, 0, 0 }, { L.ThreatColor(3) })
		assert.are.same({ 1, 0.5, 0 }, { L.ThreatColor(2) })
		assert.are.same({ 1, 1, 0.47 }, { L.ThreatColor(1) })
		assert.is_nil(L.ThreatColor(0))
		assert.is_nil(L.ThreatColor(nil))
	end)

	it("AggroColor gates by minimum level, uses custom colours and falls back to ThreatColor", function()
		assert.are.same({ 1, 0, 0 }, { L.AggroColor(3, 2, nil) })
		assert.are.same({ 1, 0.5, 0 }, { L.AggroColor(2, 2, nil) })
		assert.is_nil(L.AggroColor(1, 2, nil))
		assert.are.same({ 1, 1, 0.47 }, { L.AggroColor(1, 1, nil) })

		assert.is_nil(L.AggroColor(0, 1))
		assert.is_nil(L.AggroColor(nil, 1))
		assert.is_nil(L.AggroColor(4, 1))
		assert.is_nil(L.AggroColor(2, 3))

		assert.is_nil(L.AggroColor(1, nil))
		assert.are.same({ 1, 0.5, 0 }, { L.AggroColor(2, nil) })

		assert.are.same({ 1, 1, 0.47 }, { L.AggroColor(1, 0) })

		assert.are.same({ 0, 0, 1 }, { L.AggroColor(3, 3, { tanking = { r = 0, g = 0, b = 1 } }) })
		assert.are.same({ 1, 0, 0 }, { L.AggroColor(3, 3, { tanking = { r = "x" } }) })
	end)

	it("AggroStyleFlags maps every style value and defaults to border", function()
		assert.are.same({ true, false, false }, { L.AggroStyleFlags("border") })
		assert.are.same({ false, true, false }, { L.AggroStyleFlags("tint") })
		assert.are.same({ false, false, true }, { L.AggroStyleFlags("glow") })
		assert.are.same({ true, true, false }, { L.AggroStyleFlags("borderTint") })
		assert.are.same({ true, false, true }, { L.AggroStyleFlags("borderGlow") })
		assert.are.same({ false, true, true }, { L.AggroStyleFlags("tintGlow") })
		assert.are.same({ true, true, true }, { L.AggroStyleFlags("all") })
		assert.are.same({ true, false, false }, { L.AggroStyleFlags(nil) })
		assert.are.same({ true, false, false }, { L.AggroStyleFlags("bogus") })
	end)

	it("AggroColorMap returns fresh default copies and applies overrides", function()
		local a = L.AggroColorMap(nil)
		local b = L.AggroColorMap(nil)
		assert.are.same(a, b)
		assert.are_not.equal(a, b)
		assert.are.same({ r = 1, g = 1, b = 0.47 }, a.threat)
		assert.are.same({ r = 1, g = 0.5, b = 0 }, a.aggro)
		assert.are.same({ r = 1, g = 0, b = 0 }, a.tanking)

		local overridden = L.AggroColorMap({ aggro = { r = 0, g = 1, b = 0 } })
		assert.are.same({ r = 0, g = 1, b = 0 }, overridden.aggro)
	end)

	it("RangeAlpha fades out of range only when range checking is on and resolved", function()
		assert.are.equal(1, L.RangeAlpha(true, true, true, 0.4))
		assert.are.equal(0.4, L.RangeAlpha(false, true, true, 0.4))
		assert.are.equal(1, L.RangeAlpha(false, false, true, 0.4))
		assert.are.equal(1, L.RangeAlpha(false, true, false, 0.4))
		assert.are.equal(1, L.RangeAlpha(nil, nil, true, 0.4))
	end)

	it("ReadyCheckTexture looks up the ready check icon by status", function()
		assert.are.equal(L.READY_TEXTURES.ready, L.ReadyCheckTexture("ready"))
		assert.are.equal(L.READY_TEXTURES.notready, L.ReadyCheckTexture("notready"))
		assert.are.equal(L.READY_TEXTURES.waiting, L.ReadyCheckTexture("waiting"))
		assert.is_nil(L.ReadyCheckTexture("unknown"))
		assert.is_nil(L.ReadyCheckTexture(nil))
	end)

	it("RoleCoords returns the LFG icon quadrant for each role", function()
		assert.are.same({ 0, 19 / 64, 22 / 64, 41 / 64 }, { L.RoleCoords("TANK") })
		assert.are.same({ 20 / 64, 39 / 64, 1 / 64, 20 / 64 }, { L.RoleCoords("HEALER") })
		assert.are.same({ 20 / 64, 39 / 64, 22 / 64, 41 / 64 }, { L.RoleCoords("DAMAGER") })
		assert.is_nil(L.RoleCoords("NONE"))
		assert.is_nil(L.RoleCoords(nil))
	end)

	it("LeaderTexture prefers the leader icon, then assistant in a raid", function()
		assert.are.equal(L.LEADER_TEXTURE, L.LeaderTexture(true, false, false))
		assert.are.equal(L.LEADER_TEXTURE, L.LeaderTexture(true, true, true))
		assert.are.equal(L.ASSIST_TEXTURE, L.LeaderTexture(false, true, true))
		assert.is_nil(L.LeaderTexture(false, true, false))
		assert.is_nil(L.LeaderTexture(false, false, true))
	end)

	it("DebuffFilter resolves the configured scope and defaults to all harmful auras", function()
		assert.are.equal("HARMFUL", L.DebuffFilter("all"))
		assert.are.equal("HARMFUL|RAID_IN_COMBAT", L.DebuffFilter("raid"))
		assert.are.equal("HARMFUL|RAID", L.DebuffFilter("dispellable"))
		assert.are.equal("HARMFUL", L.DebuffFilter("unknown"))
		assert.are.equal("HARMFUL", L.DebuffFilter(nil))
	end)

	it("DispelFilter switches between the player-only and raid-wide dispel filter", function()
		assert.are.equal(L.FILTERS.dispelMine, L.DispelFilter(true))
		assert.are.equal(L.FILTERS.dispelAny, L.DispelFilter(false))
		assert.are.equal(L.FILTERS.dispelAny, L.DispelFilter(nil))
	end)

	it("DispelColor looks up known dispel types and ignores the rest", function()
		assert.are.same({ 0.2, 0.6, 1 }, { L.DispelColor("Magic") })
		assert.are.same({ 0.6, 0, 1 }, { L.DispelColor("Curse") })
		assert.are.same({ 0.6, 0.4, 0 }, { L.DispelColor("Disease") })
		assert.are.same({ 0, 0.6, 0 }, { L.DispelColor("Poison") })
		assert.is_nil(L.DispelColor(""))
		assert.is_nil(L.DispelColor("None"))
		assert.is_nil(L.DispelColor("Bleed"))
		assert.is_nil(L.DispelColor(nil))
	end)

	it("DispelColor prefers a custom colour when it has numeric r/g/b, else the default", function()
		local custom = { Magic = { r = 1, g = 0, b = 0 } }
		assert.are.same({ 1, 0, 0 }, { L.DispelColor("Magic", custom) })
		assert.are.same({ 0.2, 0.6, 1 }, { L.DispelColor("Magic") })
		assert.are.same({ 0.6, 0, 1 }, { L.DispelColor("Curse", custom) })
		assert.is_nil(L.DispelColor("Bleed", custom))
		assert.are.same({ 0.2, 0.6, 1 }, { L.DispelColor("Magic", { Magic = { r = "x", g = 0, b = 0 } }) })
	end)

	it("DispelColorMap fills all 4 dispel types with the resolved colour", function()
		local custom = { Magic = { r = 1, g = 0, b = 0 } }
		assert.are.same({
			Magic = { r = 1, g = 0, b = 0 },
			Curse = { r = 0.6, g = 0, b = 1 },
			Disease = { r = 0.6, g = 0.4, b = 0 },
			Poison = { r = 0, g = 0.6, b = 0 },
		}, L.DispelColorMap(custom))
		assert.are.same({
			Magic = { r = 0.2, g = 0.6, b = 1 },
			Curse = { r = 0.6, g = 0, b = 1 },
			Disease = { r = 0.6, g = 0.4, b = 0 },
			Poison = { r = 0, g = 0.6, b = 0 },
		}, L.DispelColorMap(nil))
	end)

	it("PlainAura strips secret fields and coerces secret booleans to false", function()
		local secret = {}
		local function isSecret(v)
			return v == secret
		end
		assert.is_nil(L.PlainAura(nil, isSecret))
		assert.is_nil(L.PlainAura({ spellId = secret }, isSecret))
		assert.is_nil(L.PlainAura({ auraInstanceID = secret }, isSecret))

		local aura = {
			auraInstanceID = 1,
			spellId = 100,
			name = secret,
			icon = "icon",
			applications = 1,
			duration = 10,
			expirationTime = 20,
			dispelName = secret,
			isBossAura = secret,
			isFromPlayerOrPlayerPet = true,
		}
		assert.are.same({
			auraInstanceID = 1,
			spellId = 100,
			icon = "icon",
			applications = 1,
			duration = 10,
			expirationTime = 20,
			isBossAura = false,
			isFromPlayerOrPlayerPet = true,
			category = false,
			important = false,
		}, L.PlainAura(aura, isSecret))
	end)

	it("ParseSpellInput parses IDs and names, rejecting empty, too long or non-positive IDs", function()
		assert.are.same({ id = 774 }, L.ParseSpellInput(" 774 "))
		assert.are.same({ name = "Renew" }, L.ParseSpellInput("Renew"))

		local id0, err0 = L.ParseSpellInput("0")
		assert.is_nil(id0)
		assert.are.equal("invalid ID", err0)

		local idNeg, errNeg = L.ParseSpellInput("-5")
		assert.is_nil(idNeg)
		assert.are.equal("invalid ID", errNeg)

		local idEmpty, errEmpty = L.ParseSpellInput("")
		assert.is_nil(idEmpty)
		assert.are.equal("empty", errEmpty)

		local idBlank, errBlank = L.ParseSpellInput("  ")
		assert.is_nil(idBlank)
		assert.are.equal("empty", errBlank)

		local idNil, errNil = L.ParseSpellInput(nil)
		assert.is_nil(idNil)
		assert.are.equal("empty", errNil)

		local idLong, errLong = L.ParseSpellInput(string.rep("a", 101))
		assert.is_nil(idLong)
		assert.are.equal("too long", errLong)

		assert.are.same({ name = "12abc" }, L.ParseSpellInput("12abc"))
	end)

	it("EntryKey builds a stable dedupe key preferring the ID", function()
		assert.are.equal("id:774", L.EntryKey({ id = 774 }))
		assert.are.equal("name:renew", L.EntryKey({ name = "Renew" }))
		assert.are.equal("id:774", L.EntryKey({ id = 774, name = "Renew" }))
		assert.is_nil(L.EntryKey({}))
	end)

	it("AddEntry appends unique entries and reports duplicates and invalid entries", function()
		local list = {}
		local ok, err = L.AddEntry(list, { id = 774 }, false)
		assert.is_true(ok)
		assert.is_nil(err)
		assert.are.equal(774, list[1].id)
		assert.is_nil(list[1].mineOnly)

		local ok2, err2 = L.AddEntry(list, { id = 774 }, false)
		assert.is_false(ok2)
		assert.are.equal("duplicate", err2)

		local ok3, err3 = L.AddEntry(list, {}, false)
		assert.is_false(ok3)
		assert.are.equal("invalid", err3)

		local ok4 = L.AddEntry(list, { name = "Renew", mineOnly = true }, true)
		assert.is_true(ok4)
		assert.is_true(list[2].mineOnly)
	end)

	it("FindEntry and RemoveEntry locate and remove entries by key", function()
		local list = { { id = 1 }, { id = 2 } }
		local entry, index = L.FindEntry(list, "id:2")
		assert.are.same({ id = 2 }, entry)
		assert.are.equal(2, index)
		assert.is_nil((L.FindEntry(list, "id:99")))

		assert.is_true(L.RemoveEntry(list, "id:2"))
		assert.are.equal(1, #list)
		assert.is_false(L.RemoveEntry(list, "id:2"))
	end)

	it("EntryLabel formats id or name entries and appends mine-only", function()
		local nameOf = function(id)
			return id == 139 and "Renew" or nil
		end
		assert.are.equal("Renew (139)", L.EntryLabel({ id = 139 }, nameOf))
		assert.are.equal("139", L.EntryLabel({ id = 139 }, nil))
		assert.are.equal("Renew", L.EntryLabel({ name = "Renew" }, nil))
		assert.are.equal("Renew (mine)", L.EntryLabel({ name = "Renew", mineOnly = true }, nil))
	end)

	it("EntryValues maps every entry key to its label", function()
		local nameOf = function(id)
			return id == 139 and "Renew" or nil
		end
		local list = { { id = 139 }, { name = "Mark of the Wild" } }
		assert.are.same(
			{ ["id:139"] = "Renew (139)", ["name:mark of the wild"] = "Mark of the Wild" },
			L.EntryValues(list, nameOf)
		)
	end)

	it("BuffList copies user entries first, then built-in IDs, deduped by EntryKey", function()
		assert.are.same(
			{ { id = 139, mineOnly = true }, { id = 774, builtin = true } },
			L.BuffList({ 139, 774 }, { { id = 139, mineOnly = true } })
		)

		local nameOf = function(id)
			return id == 774 and "Rejuvenation" or nil
		end
		assert.are.same(
			{ { id = 139, mineOnly = true }, { id = 774, name = "Rejuvenation", builtin = true } },
			L.BuffList({ 139, 774 }, { { id = 139, mineOnly = true } }, nameOf)
		)

		assert.are.same({ { id = 1, builtin = true } }, L.BuffList({ 1 }, nil))
		assert.are.same({ { name = "Mark of the Wild" } }, L.BuffList(nil, { { name = "Mark of the Wild" } }))
	end)

	it("Index maps entries and their spell families by ID and name", function()
		local families = { byName = { renew = { 139, 6074 } }, nameById = { [139] = "renew" } }
		local list = { { id = 139 }, { name = "Renew" } }
		local index = L.Index(list, families)
		assert.are.equal(2, index.count)
		assert.are.same(list[1], index.ids[139])
		assert.are.same(list[1], index.ids[6074])
		assert.are.same(list[2], index.names["renew"])

		local noFamilies = L.Index({ { id = 10 } }, nil)
		assert.are.same({ id = 10 }, noFamilies.ids[10])
	end)

	it("built-in entries match only their exact spell ID", function()
		local nameOf = function(id)
			if id == 139 then
				return "Renew"
			elseif id == 6074 then
				return "Mark of the Wild"
			end
		end
		local families = {
			byName = { renew = { 139, 99999 }, ["mark of the wild"] = { 1126 } },
			nameById = { [139] = "renew", [6074] = "mark of the wild" },
		}

		local index = L.Index(L.BuffList({ 139, 6074 }, {}, nameOf), families)
		assert.is_not_nil(index.ids[139])
		assert.is_not_nil(index.ids[6074])
		assert.is_nil(index.ids[99999])
		assert.is_nil(index.ids[1126])
		assert.is_nil(index.names.renew)

		local withUser = L.Index(L.BuffList({ 139, 6074 }, { { name = "Renew" } }, nameOf), families)
		assert.is_not_nil(withUser.ids[99999])
	end)

	it("Match looks up by ID first, then lowercased name", function()
		local index = L.Index({ { id = 139 }, { name = "Mark of the Wild" } }, nil)
		assert.are.same({ id = 139 }, L.Match(index, 139, nil))
		assert.are.same({ name = "Mark of the Wild" }, L.Match(index, nil, "Mark Of The Wild"))
		assert.is_nil(L.Match(index, 999, "nothing"))
		assert.is_nil(L.Match(nil, 139, nil))
	end)

	it("ListIds splits mine and any spell IDs and reports unresolved names", function()
		local list = {
			{ id = 774, mineOnly = true },
			{ name = "Power Word: Fortitude", mineOnly = false },
			{ name = "Unknown" },
		}
		local families = { byName = { ["power word: fortitude"] = { 1243, 1244 } }, nameById = {} }
		local mine, any, unresolved, mineEntries, anyEntries = L.ListIds(list, families)
		assert.are.same({ [774] = true }, mine)
		assert.are.same({ [1243] = true, [1244] = true }, any)
		assert.are.same({ "name:unknown" }, unresolved)
		assert.are.equal(1, mineEntries)
		assert.are.equal(1, anyEntries)

		local families2 = { byName = { renew = { 139, 6074 } }, nameById = { [139] = "renew" } }
		local mine2, _, _, mineEntries2 = L.ListIds({ { id = 139, mineOnly = true } }, families2)
		assert.are.same({ [139] = true, [6074] = true }, mine2)
		assert.are.equal(1, mineEntries2)
	end)

	it("SplitMax reserves a slot for the any group only when both groups have entries", function()
		assert.are.same({ 1, 2 }, { L.SplitMax(3, 1, 5) })
		assert.are.same({ 2, 1 }, { L.SplitMax(3, 5, 5) })
		assert.are.same({ 0, 3 }, { L.SplitMax(3, 0, 5) })
		assert.are.same({ 2, 0 }, { L.SplitMax(3, 2, 0) })
		assert.are.same({ 1, 0 }, { L.SplitMax(1, 1, 1) })
		assert.are.same({ 0, 0 }, { L.SplitMax(2, 0, 0) })
	end)

	it("BuffGroups builds include-only groups from resolved entries", function()
		local list = {
			{ id = 774, mineOnly = true },
			{ name = "Power Word: Fortitude", mineOnly = false },
			{ name = "Unknown" },
		}
		local families = { byName = { ["power word: fortitude"] = { 1243, 1244 } }, nameById = {} }

		local empty = L.BuffGroups({}, families, 3)
		assert.are.same({
			listMine = { enabled = false, max = 1, ids = {} },
			listAny = { enabled = false, max = 1, ids = {} },
		}, empty)
		assert.is_nil(empty.category)

		local groups = L.BuffGroups(list, families, 3)
		assert.are.same({
			listMine = { enabled = true, max = 1, ids = { [774] = true } },
			listAny = { enabled = true, max = 1, ids = { [1243] = true, [1244] = true } },
		}, groups)
		assert.is_nil(groups.category)
	end)

	it("BuffGroups folds the any group into listMine and disables listAny when ownOnly is true", function()
		local list = {
			{ id = 774, mineOnly = true },
			{ name = "Power Word: Fortitude", mineOnly = false },
		}
		local families = { byName = { ["power word: fortitude"] = { 1243, 1244 } }, nameById = {} }

		local groups = L.BuffGroups(list, families, 3, true)
		assert.is_false(groups.listAny.enabled)
		assert.are.same({}, groups.listAny.ids)
		assert.are.same({ [774] = true, [1243] = true, [1244] = true }, groups.listMine.ids)
	end)

	it("BuffGroups removes hidden IDs and disables emptied groups", function()
		local list = {
			{ id = 774, mineOnly = true },
			{ name = "Power Word: Fortitude", mineOnly = false },
		}
		local families = { byName = { ["power word: fortitude"] = { 1243, 1244 } }, nameById = {} }

		local groups = L.BuffGroups(list, families, 3, nil, { [774] = true })
		assert.is_false(groups.listMine.enabled)
		assert.are.same({}, groups.listMine.ids)
		assert.is_true(groups.listAny.enabled)
		assert.are.same({ [1243] = true, [1244] = true }, groups.listAny.ids)
	end)

	it("BuffGroups never returns an unrestricted or empty enabled group", function()
		local nameOf = function(id)
			return id == 774 and "Rejuvenation" or nil
		end
		local families = { byName = { ["power word: fortitude"] = { 1243, 1244 } }, nameById = {} }
		local lists = {
			{},
			L.BuffList({ 774, 1058 }, {}, nameOf),
			L.BuffList({ 774 }, { { name = "Power Word: Fortitude", mineOnly = false } }, nameOf),
		}
		local ownOnlys = { false, true }
		local hiddenSets = {
			false,
			{ [774] = true },
			{ [774] = true, [1058] = true, [1243] = true, [1244] = true },
		}
		local maxes = { 1, 3 }

		for _, list in ipairs(lists) do
			for _, ownOnly in ipairs(ownOnlys) do
				for _, hiddenIds in ipairs(hiddenSets) do
					for _, max in ipairs(maxes) do
						local groups = L.BuffGroups(list, families, max, ownOnly, hiddenIds)
						assert.is_nil(groups.category)
						for _, group in pairs(groups) do
							if group.enabled then
								assert.is_not_nil(next(group.ids))
							end
						end
					end
				end
			end
		end
	end)

	it("SelectDebuffs orders listed, boss, typed then category auras and truncates or excludes", function()
		local A = { auraInstanceID = 1, spellId = 100, category = true }
		local B = { auraInstanceID = 2, spellId = 200, dispelName = "Poison" }
		local C = { auraInstanceID = 3, spellId = 300, isBossAura = true }
		local D = { auraInstanceID = 4, spellId = 400 }
		local E = { auraInstanceID = 5, spellId = 500, category = true }
		local auras = { A, B, C, D, E }
		local list = L.Index({ { id = 400 } })
		local blacklist = L.Index({ { id = 500 } })

		assert.are.same({ D, C, B }, L.SelectDebuffs(auras, { list = list, blacklist = blacklist, max = 3 }))
		assert.are.same({ D, C, B, A }, L.SelectDebuffs(auras, { list = list, blacklist = blacklist, max = 5 }))
		assert.are.same(
			{ D, B, A },
			L.SelectDebuffs(auras, { list = list, blacklist = blacklist, max = 5, exclude = 3 })
		)
	end)

	it("SelectBuffs keeps only listed auras and ignores the category flag", function()
		local R = { spellId = 139, name = "Renew", isFromPlayerOrPlayerPet = true, category = true }
		local F = { spellId = 1243, name = "Power Word: Fortitude", isFromPlayerOrPlayerPet = false }
		local M = { spellId = 1126, name = "Mark of the Wild" }
		local auras = { R, F, M }
		local empty = L.Index({})

		assert.are.same({}, L.SelectBuffs(auras, { list = empty, blacklist = empty, max = 10, listActive = false }))

		local list = L.Index({
			{ id = 139, mineOnly = true },
			{ name = "Power Word: Fortitude", mineOnly = true },
			{ id = 1126, mineOnly = false },
		})
		assert.are.same({ R, M }, L.SelectBuffs(auras, { list = list, blacklist = empty, max = 10, listActive = true }))

		local hiddenRenew = L.Index({ { id = 139 } })
		assert.are.same(
			{},
			L.SelectBuffs(auras, { list = empty, blacklist = hiddenRenew, max = 10, listActive = false })
		)
	end)

	it("SelectBuffs with ownOnly also requires isFromPlayerOrPlayerPet", function()
		local R = { spellId = 139, name = "Renew", isFromPlayerOrPlayerPet = true, category = true }
		local F = { spellId = 1243, name = "Power Word: Fortitude", isFromPlayerOrPlayerPet = false, category = true }
		local auras = { R, F }
		local empty = L.Index({})

		assert.are.same(
			{},
			L.SelectBuffs(auras, { list = empty, blacklist = empty, max = 10, listActive = false, ownOnly = true })
		)

		local list = L.Index({ { id = 1243, mineOnly = false } })
		assert.are.same(
			{},
			L.SelectBuffs(auras, { list = list, blacklist = empty, max = 10, listActive = true, ownOnly = true })
		)

		local withRenew = L.Index({ { id = 139, mineOnly = false }, { id = 1243, mineOnly = false } })
		assert.are.same(
			{ R },
			L.SelectBuffs(auras, { list = withRenew, blacklist = empty, max = 10, listActive = true, ownOnly = true })
		)
	end)

	it("long class buffs from any caster are never selected or included with the built-in list", function()
		local nameOf = function()
			return nil
		end
		local list = L.BuffList(L.HEALER_BUFFS, {}, nameOf)
		local index = L.Index(list)
		local empty = L.Index({})

		local healerIds = { 425277, 401877, 1238215 }
		local auras = {}
		for _, id in ipairs(CLASS_BUFF_IDS) do
			auras[#auras + 1] = { spellId = id, isFromPlayerOrPlayerPet = false }
		end
		for _, id in ipairs(healerIds) do
			auras[#auras + 1] = { spellId = id, isFromPlayerOrPlayerPet = false }
		end

		local selected = L.SelectBuffs(auras, { list = index, blacklist = empty, max = 20 })
		assert.are.equal(#healerIds, #selected)
		for _, aura in ipairs(selected) do
			local isHealer = false
			for _, id in ipairs(healerIds) do
				if aura.spellId == id then
					isHealer = true
				end
			end
			assert.is_true(isHealer)
		end

		local groups = L.BuffGroups(list, nil, 3)
		assert.is_true(groups.listAny.enabled)
		assert.are.equal(3, groups.listAny.max)
		local anyCount = 0
		for _ in pairs(groups.listAny.ids) do
			anyCount = anyCount + 1
		end
		assert.are.equal(81, anyCount)
		assert.is_true(groups.listAny.ids[1240849])
		for _, id in ipairs(CLASS_BUFF_IDS) do
			assert.is_nil(groups.listAny.ids[id])
		end
		assert.is_false(groups.listMine.enabled)

		local ownGroups = L.BuffGroups(list, nil, 3, true)
		assert.is_false(ownGroups.listAny.enabled)
		assert.is_true(ownGroups.listMine.enabled)
		local mineCount = 0
		for _ in pairs(ownGroups.listMine.ids) do
			mineCount = mineCount + 1
		end
		assert.are.equal(81, mineCount)
	end)

	it("PickCenter prefers a non-hidden boss aura, then an important one, else nothing", function()
		local empty = L.Index({})
		local boss = { auraInstanceID = 2, spellId = 20, isBossAura = true }
		local important = { auraInstanceID = 1, spellId = 10, important = true }

		assert.are.same(boss, L.PickCenter({ important, boss }, { blacklist = empty }))
		assert.are.same(important, L.PickCenter({ important }, { blacklist = empty }))
		assert.is_nil(L.PickCenter({}, { blacklist = empty }))

		local hiddenBoss = L.Index({ { id = 20 } })
		assert.is_nil(L.PickCenter({ boss }, { blacklist = hiddenBoss }))
	end)

	it("DispelAura reports the first dispellable aura, optionally restricted to a set of IDs", function()
		local auras = {
			{ auraInstanceID = 1, spellId = 10, dispelName = "None" },
			{ auraInstanceID = 2, spellId = 20, dispelName = "Magic" },
			{ auraInstanceID = 3, spellId = 30, dispelName = "Poison" },
		}
		assert.are.equal("Magic", L.DispelAura(auras, nil))
		assert.are.equal("Poison", L.DispelAura(auras, { [3] = true }))
		assert.is_nil(L.DispelAura({}, nil))
	end)

	it("ParseSlash reads the raid slash command grammar case-insensitively", function()
		assert.are.same({ action = "options" }, L.ParseSlash(""))
		assert.are.same({ action = "test" }, L.ParseSlash("TEST"))
		assert.are.same({ action = "test", layout = "party" }, L.ParseSlash("test party"))
		assert.are.same({ action = "test", layout = "party" }, L.ParseSlash("test 5"))
		assert.are.same({ action = "test", layout = "raid20" }, L.ParseSlash("test 20"))
		assert.are.same({ action = "test", layout = "raid20" }, L.ParseSlash("test raid20"))
		assert.are.same({ action = "test", layout = "raid40" }, L.ParseSlash("test 40"))
		assert.are.same({ action = "test", layout = "raid40" }, L.ParseSlash("test raid40"))
		assert.are.same({ action = "off" }, L.ParseSlash("test off"))
		assert.are.same({ action = "off" }, L.ParseSlash("off"))
		assert.are.same({ action = "usage" }, L.ParseSlash("bogus"))
	end)

	it("SampleUnits builds deterministic preview roster records", function()
		local party = L.SampleUnits("party", 13)
		assert.are.equal(13, #party)
		assert.are.equal("Sample 1", party[1].name)
		assert.are.equal("WARRIOR", party[1].class)
		assert.are.equal("TANK", party[1].role)
		assert.is_true(party[1].leader)
		assert.are.equal(8, party[1].marker)
		assert.are.equal(3, party[1].threat)
		assert.are.equal(0.63, party[1].health)
		assert.are.equal(0.63, party[1].power)

		assert.are.equal("PALADIN", party[2].class)
		assert.are.equal("HEALER", party[2].role)
		assert.is_true(party[2].assist)
		assert.are.equal(0.96, party[2].health)
		assert.are.equal(0.76, party[2].power)

		assert.are.equal(1, party[3].marker)
		assert.are.equal(2, party[3].threat)
		assert.are.equal("Magic", party[3].dispel)
		assert.are.equal(1, party[4].threat)
		assert.are.equal("Poison", party[4].dispel)
		assert.are.equal("DAMAGER", party[5].role)
		assert.is_nil(party[5].threat)
		assert.is_nil(party[5].marker)
		assert.is_nil(party[5].dispel)
		assert.are.equal("Dead", party[9].status)
		assert.are.equal("Offline", party[13].status)
		assert.is_nil(party[5].status)
		assert.is_nil(party[5].ready)

		local mainTank = L.SampleUnits("mainTank", 2)
		assert.are.equal("TANK", mainTank[1].role)
		assert.are.equal("TANK", mainTank[2].role)
	end)

	it("SampleAuras cycles debuffs by index modulo 3 and marks a boss centre on index 2", function()
		local a1 = L.SampleAuras(1)
		assert.are.same({
			{ icon = L.SAMPLE_ICONS.swp, duration = 18, remaining = 12, applications = 0, dispelName = "Magic" },
		}, a1.debuffs)
		assert.are.same({
			{ icon = L.SAMPLE_ICONS.renew, duration = 15, remaining = 9, applications = 0 },
			{ icon = L.SAMPLE_ICONS.shield, duration = 30, remaining = 20, applications = 0 },
		}, a1.buffs)
		assert.is_nil(a1.center)
		assert.are.same({
			{ icon = L.SAMPLE_ICONS.shieldWall, duration = 10, remaining = 7, applications = 0 },
		}, a1.defensives)

		local a2 = L.SampleAuras(2)
		assert.are.same({
			{ icon = L.SAMPLE_ICONS.poison, duration = 30, remaining = 20, applications = 3, dispelName = "Poison" },
			{ icon = L.SAMPLE_ICONS.curse, duration = 60, remaining = 40, applications = 0, dispelName = "Curse" },
		}, a2.debuffs)
		assert.are.same(
			{ icon = L.SAMPLE_ICONS.boss, duration = 10, remaining = 6, applications = 0, isBossAura = true },
			a2.center
		)
		assert.are.same({}, a2.defensives)

		local a3 = L.SampleAuras(3)
		assert.are.same({}, a3.debuffs)
		assert.is_nil(a3.center)
		assert.are.same({}, a3.defensives)
	end)
end)
