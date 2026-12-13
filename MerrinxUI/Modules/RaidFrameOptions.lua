local addonName, ns = ...

local Options = {}
ns.RaidFrameOptions = Options
Options.selected = {}

local Registry = LibStub("AceConfigRegistry-3.0")
local APP_NAME = "MerrinxUI"

local TAB_ORDER = { general = 1, party = 2, raid20 = 3, raid40 = 4, mainTank = 5, auras = 6 }

local function notifyChange()
	Registry:NotifyChange(APP_NAME)
end

local function spellName(id)
	local name = C_Spell.GetSpellName(id)
	if type(name) ~= "string" or issecretvalue(name) then
		return nil
	end
	return name
end

local function resolveSpellName(id)
	if type(C_Spell) ~= "table" or type(C_Spell.GetSpellInfo) ~= "function" then
		return nil
	end
	local info = C_Spell.GetSpellInfo(id)
	if type(info) ~= "table" or type(info.name) ~= "string" or issecretvalue(info.name) then
		return nil
	end
	return info.name
end

local function resolveEntry(parsed)
	if parsed.id then
		return { id = parsed.id, name = resolveSpellName(parsed.id) }
	end
	return { name = parsed.name }
end

local function familiesForBuffs()
	local cm = ns.addon:GetModule("CooldownManager", true)
	return cm and cm:Families()
end

local function listStatusText(module)
	local text = "Buffs and defensives show only listed spells, in and out of combat."
	local families = familiesForBuffs()
	local _, _, unresolvedBuffs = ns.RaidFrameLogic.ListIds(module.db.profile.auras.buffs, families)
	local _, _, unresolvedDefensives = ns.RaidFrameLogic.ListIds(module.db.profile.auras.defensives, families)
	if #unresolvedBuffs > 0 then
		text = text .. "\nUnresolved buffs: " .. table.concat(unresolvedBuffs, ", ")
	end
	if #unresolvedDefensives > 0 then
		text = text .. "\nUnresolved defensives: " .. table.concat(unresolvedDefensives, ", ")
	end
	return text
end

local function validSelection(module, listKey)
	local key = Options.selected[listKey]
	if type(key) ~= "string" then
		return nil
	end
	local list = module.db.profile.auras[listKey]
	if ns.RaidFrameLogic.FindEntry(list, key) then
		return key
	end
	Options.selected[listKey] = nil
	return nil
end

local function auraListGroup(module, listKey, label, order, isBuff)
	local args = {
		add = {
			type = "input",
			name = "Add",
			order = 1,
			usage = "Spell ID or spell name",
			get = function()
				return ""
			end,
			validate = function(_, text)
				local L = ns.RaidFrameLogic
				local parsed, err = L.ParseSpellInput(text)
				if not parsed then
					return err
				end
				local key = L.EntryKey(parsed)
				if key then
					for _, entry in ipairs(module.db.profile.auras[listKey]) do
						if L.EntryKey(entry) == key then
							return "duplicate"
						end
					end
				end
				return true
			end,
			set = function(_, text)
				local L = ns.RaidFrameLogic
				local parsed = L.ParseSpellInput(text)
				if not parsed then
					return
				end
				local ok = L.AddEntry(module.db.profile.auras[listKey], resolveEntry(parsed), isBuff)
				if ok then
					module:Refresh()
					notifyChange()
				end
			end,
		},
		select = {
			type = "select",
			name = "Entries",
			order = 2,
			values = function()
				return ns.RaidFrameLogic.EntryValues(module.db.profile.auras[listKey], spellName)
			end,
			get = function()
				return validSelection(module, listKey)
			end,
			set = function(_, value)
				Options.selected[listKey] = value
				notifyChange()
			end,
		},
		remove = {
			type = "execute",
			name = "Remove",
			order = 4,
			disabled = function()
				return validSelection(module, listKey) == nil
			end,
			func = function()
				local key = validSelection(module, listKey)
				if key and ns.RaidFrameLogic.RemoveEntry(module.db.profile.auras[listKey], key) then
					Options.selected[listKey] = nil
					module:Refresh()
					notifyChange()
				end
			end,
		},
	}
	if isBuff then
		args.mineOnly = {
			type = "toggle",
			name = "Mine only",
			order = 3,
			disabled = function()
				return validSelection(module, listKey) == nil
			end,
			get = function()
				local key = validSelection(module, listKey)
				local entry = key and ns.RaidFrameLogic.FindEntry(module.db.profile.auras[listKey], key)
				return entry ~= nil and entry.mineOnly == true
			end,
			set = function(_, value)
				local key = validSelection(module, listKey)
				local entry = key and ns.RaidFrameLogic.FindEntry(module.db.profile.auras[listKey], key)
				if entry then
					entry.mineOnly = value == true
					module:Refresh()
					notifyChange()
				end
			end,
		}
	end
	return { type = "group", name = label, inline = true, order = order, args = args }
end

local function aggroHighlightGroup(module)
	local function get(key)
		return function()
			return module.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			module.db.profile[key] = value
			module:Refresh()
			notifyChange()
		end
	end
	local function notAggro()
		return not module.db.profile.aggro
	end
	local function styleFlags()
		return ns.RaidFrameLogic.AggroStyleFlags(module.db.profile.aggroStyle)
	end

	local args = {
		aggro = { type = "toggle", name = "Enabled", order = 1, get = get("aggro"), set = set("aggro") },
		aggroStyle = {
			type = "select",
			name = "Style",
			order = 2,
			values = function()
				return ns.RaidFrameLogic.AGGRO_STYLE_VALUES
			end,
			disabled = notAggro,
			get = get("aggroStyle"),
			set = set("aggroStyle"),
		},
		aggroMinLevel = {
			type = "select",
			name = "Minimum threat",
			order = 3,
			values = function()
				return ns.RaidFrameLogic.AGGRO_LEVEL_VALUES
			end,
			desc = "Any threat: higher threat than the tank. Has aggro: tanking, possibly insecurely. "
				.. "Tanking only: securely tanking.",
			disabled = notAggro,
			get = get("aggroMinLevel"),
			set = set("aggroMinLevel"),
		},
		aggroThickness = {
			type = "range",
			name = "Border thickness",
			order = 4,
			min = 1,
			max = 8,
			step = 1,
			disabled = function()
				local hasBorder = styleFlags()
				return notAggro() or not hasBorder
			end,
			get = get("aggroThickness"),
			set = set("aggroThickness"),
		},
		aggroTintAlpha = {
			type = "range",
			name = "Tint opacity",
			order = 5,
			min = 5,
			max = 100,
			step = 5,
			disabled = function()
				local _, hasTint = styleFlags()
				return notAggro() or not hasTint
			end,
			get = get("aggroTintAlpha"),
			set = set("aggroTintAlpha"),
		},
		aggroGlowSize = {
			type = "range",
			name = "Glow size",
			order = 6,
			min = 2,
			max = 16,
			step = 1,
			disabled = function()
				local _, _, hasGlow = styleFlags()
				return notAggro() or not hasGlow
			end,
			get = get("aggroGlowSize"),
			set = set("aggroGlowSize"),
		},
		aggroGlowAlpha = {
			type = "range",
			name = "Glow opacity",
			order = 7,
			min = 10,
			max = 100,
			step = 5,
			disabled = function()
				local _, _, hasGlow = styleFlags()
				return notAggro() or not hasGlow
			end,
			get = get("aggroGlowAlpha"),
			set = set("aggroGlowAlpha"),
		},
		aggroResetColors = {
			type = "execute",
			name = "Reset colours",
			order = 9,
			disabled = notAggro,
			func = function()
				for key, c in pairs(ns.RaidFrameLogic.AggroColorMap(nil)) do
					module.db.profile.aggroColors[key] = { r = c.r, g = c.g, b = c.b }
				end
				module:Refresh()
				notifyChange()
			end,
		},
	}

	for i, key in ipairs(ns.RaidFrameLogic.AGGRO_COLOR_KEYS) do
		local label = key:sub(1, 1):upper() .. key:sub(2)
		args["aggroColor" .. label] = {
			type = "color",
			name = ns.RaidFrameLogic.AGGRO_LEVEL_VALUES[i] .. " colour",
			hasAlpha = false,
			order = 8 + i * 0.1,
			disabled = notAggro,
			get = function()
				local c = module.db.profile.aggroColors[key]
				return c.r, c.g, c.b
			end,
			set = function(_, r, g, b)
				local c = module.db.profile.aggroColors[key]
				c.r, c.g, c.b = r, g, b
				module:Refresh()
				notifyChange()
			end,
		}
	end

	return {
		type = "group",
		name = "Aggro highlight",
		inline = true,
		order = 20,
		args = args,
	}
end

local function generalTab(module)
	local function get(key)
		return function()
			return module.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			module.db.profile[key] = value
			module:Refresh()
			notifyChange()
		end
	end
	return {
		type = "group",
		name = "General",
		order = TAB_ORDER.general,
		args = {
			font = {
				type = "select",
				name = "Font",
				order = 1,
				dialogControl = "LSM30_Font",
				values = function()
					return ns.Media:Values("font", module.db.profile.font)
				end,
				get = get("font"),
				set = set("font"),
			},
			barTexture = {
				type = "select",
				name = "Bar texture",
				order = 2,
				dialogControl = "LSM30_Statusbar",
				values = function()
					return ns.Media:Values("statusbar", module.db.profile.barTexture)
				end,
				get = get("barTexture"),
				set = set("barTexture"),
			},
			fontSize = {
				type = "range",
				name = "Font size",
				order = 3,
				min = 8,
				max = 20,
				step = 1,
				get = get("fontSize"),
				set = set("fontSize"),
			},
			bgOpacity = {
				type = "range",
				name = "Background opacity",
				order = 4,
				min = 0,
				max = 100,
				step = 5,
				get = get("bgOpacity"),
				set = set("bgOpacity"),
			},
			classColor = {
				type = "toggle",
				name = "Class colored health",
				order = 5,
				get = get("classColor"),
				set = set("classColor"),
			},
			rangeFade = {
				type = "toggle",
				name = "Range fade",
				order = 6,
				get = get("rangeFade"),
				set = set("rangeFade"),
			},
			rangeAlpha = {
				type = "range",
				name = "Range fade alpha",
				order = 7,
				min = 0,
				max = 100,
				step = 5,
				get = get("rangeAlpha"),
				set = set("rangeAlpha"),
			},
			roleIcon = { type = "toggle", name = "Role icon", order = 8, get = get("roleIcon"), set = set("roleIcon") },
			leaderIcon = {
				type = "toggle",
				name = "Leader icon",
				order = 9,
				get = get("leaderIcon"),
				set = set("leaderIcon"),
			},
			raidMarker = {
				type = "toggle",
				name = "Raid marker",
				order = 10,
				get = get("raidMarker"),
				set = set("raidMarker"),
			},
			readyCheck = {
				type = "toggle",
				name = "Ready check",
				order = 11,
				get = get("readyCheck"),
				set = set("readyCheck"),
			},
			resurrect = {
				type = "toggle",
				name = "Resurrect icon",
				order = 12,
				get = get("resurrect"),
				set = set("resurrect"),
			},
			incomingHeals = {
				type = "toggle",
				name = "Incoming heals",
				order = 14,
				get = get("incomingHeals"),
				set = set("incomingHeals"),
			},
			absorbs = {
				type = "toggle",
				name = "Absorbs",
				desc = "Shows absorb shields from the right end of the health bar",
				order = 15,
				get = get("absorbs"),
				set = set("absorbs"),
			},
			soloPlayer = {
				type = "toggle",
				name = "Show player while solo",
				order = 16,
				get = get("soloPlayer"),
				set = set("soloPlayer"),
			},
			unitTooltip = {
				type = "toggle",
				name = "Unit tooltip",
				order = 17,
				get = get("unitTooltip"),
				set = set("unitTooltip"),
			},
			auraTooltip = {
				type = "toggle",
				name = "Aura tooltip",
				desc = "When enabled, hovering an icon makes it the mouse focus, which breaks @mouseover keybind "
					.. "casting while over icons.",
				order = 18,
				get = get("auraTooltip"),
				set = set("auraTooltip"),
			},
			tooltipHideInCombat = {
				type = "toggle",
				name = "Hide tooltips in combat",
				order = 19,
				get = get("tooltipHideInCombat"),
				set = set("tooltipHideInCombat"),
			},
			aggroHighlight = aggroHighlightGroup(module),
		},
	}
end

local function anchorValues()
	return ns.RaidFrameLogic.ANCHOR_VALUES
end

local function growthValues()
	return ns.RaidFrameLogic.GROWTH_VALUES
end

local function layoutAurasGroup(module, key)
	local function get(field)
		return function()
			return module.db.profile.layouts[key].auras[field]
		end
	end
	local function set(field)
		return function(_, value)
			module.db.profile.layouts[key].auras[field] = value
			module:Refresh()
			notifyChange()
		end
	end

	local debuffsGroup = {
		type = "group",
		name = "Debuffs",
		inline = true,
		order = 1,
		args = {
			debuffs = { type = "toggle", name = "Debuffs", order = 1, get = get("debuffs"), set = set("debuffs") },
			debuffSize = {
				type = "range",
				name = "Size",
				order = 2,
				min = 8,
				max = 40,
				step = 1,
				get = get("debuffSize"),
				set = set("debuffSize"),
			},
			debuffMax = {
				type = "range",
				name = "Max",
				order = 3,
				min = 1,
				max = 8,
				step = 1,
				get = get("debuffMax"),
				set = set("debuffMax"),
			},
			debuffAnchor = {
				type = "select",
				name = "Anchor",
				order = 4,
				values = anchorValues,
				get = get("debuffAnchor"),
				set = set("debuffAnchor"),
			},
			debuffX = {
				type = "range",
				name = "X offset",
				order = 5,
				min = -40,
				max = 40,
				step = 1,
				get = get("debuffX"),
				set = set("debuffX"),
			},
			debuffY = {
				type = "range",
				name = "Y offset",
				order = 6,
				min = -40,
				max = 40,
				step = 1,
				get = get("debuffY"),
				set = set("debuffY"),
			},
			debuffGrowth = {
				type = "select",
				name = "Growth",
				order = 7,
				values = growthValues,
				get = get("debuffGrowth"),
				set = set("debuffGrowth"),
			},
		},
	}

	local buffsGroup = {
		type = "group",
		name = "Buffs",
		inline = true,
		order = 2,
		args = {
			buffs = { type = "toggle", name = "Buffs", order = 1, get = get("buffs"), set = set("buffs") },
			buffSize = {
				type = "range",
				name = "Size",
				order = 2,
				min = 8,
				max = 40,
				step = 1,
				get = get("buffSize"),
				set = set("buffSize"),
			},
			buffMax = {
				type = "range",
				name = "Max",
				order = 3,
				min = 1,
				max = 8,
				step = 1,
				get = get("buffMax"),
				set = set("buffMax"),
			},
			buffAnchor = {
				type = "select",
				name = "Anchor",
				order = 4,
				values = anchorValues,
				get = get("buffAnchor"),
				set = set("buffAnchor"),
			},
			buffX = {
				type = "range",
				name = "X offset",
				order = 5,
				min = -40,
				max = 40,
				step = 1,
				get = get("buffX"),
				set = set("buffX"),
			},
			buffY = {
				type = "range",
				name = "Y offset",
				order = 6,
				min = -40,
				max = 40,
				step = 1,
				get = get("buffY"),
				set = set("buffY"),
			},
			buffGrowth = {
				type = "select",
				name = "Growth",
				order = 7,
				values = growthValues,
				get = get("buffGrowth"),
				set = set("buffGrowth"),
			},
		},
	}

	local defensivesGroup = {
		type = "group",
		name = "Defensives",
		inline = true,
		order = 3,
		args = {
			defensives = {
				type = "toggle",
				name = "Defensives",
				order = 1,
				get = get("defensives"),
				set = set("defensives"),
			},
			defensiveSize = {
				type = "range",
				name = "Size",
				order = 2,
				min = 8,
				max = 40,
				step = 1,
				get = get("defensiveSize"),
				set = set("defensiveSize"),
			},
			defensiveMax = {
				type = "range",
				name = "Max",
				order = 3,
				min = 1,
				max = 4,
				step = 1,
				get = get("defensiveMax"),
				set = set("defensiveMax"),
			},
			defensiveAnchor = {
				type = "select",
				name = "Anchor",
				order = 4,
				values = anchorValues,
				get = get("defensiveAnchor"),
				set = set("defensiveAnchor"),
			},
			defensiveX = {
				type = "range",
				name = "X offset",
				order = 5,
				min = -40,
				max = 40,
				step = 1,
				get = get("defensiveX"),
				set = set("defensiveX"),
			},
			defensiveY = {
				type = "range",
				name = "Y offset",
				order = 6,
				min = -40,
				max = 40,
				step = 1,
				get = get("defensiveY"),
				set = set("defensiveY"),
			},
			defensiveGrowth = {
				type = "select",
				name = "Growth",
				order = 7,
				values = growthValues,
				get = get("defensiveGrowth"),
				set = set("defensiveGrowth"),
			},
		},
	}

	local centerGroup = {
		type = "group",
		name = "Centre",
		inline = true,
		order = 4,
		args = {
			center = { type = "toggle", name = "Center icon", order = 1, get = get("center"), set = set("center") },
			centerSize = {
				type = "range",
				name = "Size",
				order = 2,
				min = 10,
				max = 48,
				step = 1,
				get = get("centerSize"),
				set = set("centerSize"),
			},
			centerAnchor = {
				type = "select",
				name = "Anchor",
				order = 3,
				values = anchorValues,
				get = get("centerAnchor"),
				set = set("centerAnchor"),
			},
			centerX = {
				type = "range",
				name = "X offset",
				order = 4,
				min = -40,
				max = 40,
				step = 1,
				get = get("centerX"),
				set = set("centerX"),
			},
			centerY = {
				type = "range",
				name = "Y offset",
				order = 5,
				min = -40,
				max = 40,
				step = 1,
				get = get("centerY"),
				set = set("centerY"),
			},
		},
	}

	local textGroup = {
		type = "group",
		name = "Text",
		inline = true,
		order = 5,
		args = {
			timerFontSize = {
				type = "range",
				name = "Timer font size",
				order = 1,
				min = 6,
				max = 16,
				step = 1,
				get = get("timerFontSize"),
				set = set("timerFontSize"),
			},
			swipe = { type = "toggle", name = "Cooldown swipe", order = 2, get = get("swipe"), set = set("swipe") },
			durationText = {
				type = "toggle",
				name = "Duration text",
				order = 3,
				get = get("durationText"),
				set = set("durationText"),
			},
		},
	}

	return {
		type = "group",
		name = "Auras",
		inline = true,
		order = 11,
		args = {
			debuffs = debuffsGroup,
			buffs = buffsGroup,
			defensives = defensivesGroup,
			center = centerGroup,
			text = textGroup,
		},
	}
end

local function layoutTab(module, key, order)
	local isMainTank = key == "mainTank"
	local function get(field)
		return function()
			return module.db.profile.layouts[key][field]
		end
	end
	local function set(field)
		return function(_, value)
			module.db.profile.layouts[key][field] = value
			module:Refresh()
			notifyChange()
		end
	end
	local args = {
		preview = {
			type = "execute",
			name = "Preview",
			order = 1,
			func = function()
				module:SetPreview(key)
			end,
		},
		width = {
			type = "range",
			name = "Width",
			order = 2,
			min = 40,
			max = 300,
			step = 1,
			get = get("width"),
			set = set("width"),
		},
		height = {
			type = "range",
			name = "Height",
			order = 3,
			min = 16,
			max = 120,
			step = 1,
			get = get("height"),
			set = set("height"),
		},
		spacing = {
			type = "range",
			name = "Spacing",
			order = 4,
			min = 0,
			max = 20,
			step = 1,
			get = get("spacing"),
			set = set("spacing"),
		},
		grow = {
			type = "select",
			name = "Grow direction",
			order = 5,
			values = function()
				return ns.RaidFrameLogic.GROW_VALUES
			end,
			get = get("grow"),
			set = set("grow"),
		},
		unitsPerColumn = {
			type = "range",
			name = "Units per column",
			order = 7,
			min = 1,
			max = ns.RaidFrameLogic.MAX_UNITS[key],
			step = 1,
			get = get("unitsPerColumn"),
			set = set("unitsPerColumn"),
		},
		power = { type = "toggle", name = "Power bar", order = 9, get = get("power"), set = set("power") },
		powerHeight = {
			type = "range",
			name = "Power bar height",
			order = 10,
			min = 1,
			max = 12,
			step = 1,
			get = get("powerHeight"),
			set = set("powerHeight"),
		},
		auras = layoutAurasGroup(module, key),
	}
	if not isMainTank then
		args.sort = {
			type = "select",
			name = "Sort",
			order = 6,
			values = function()
				return ns.RaidFrameLogic.SORT_VALUES
			end,
			get = get("sort"),
			set = set("sort"),
		}
		args.showPlayer = {
			type = "toggle",
			name = "Show player",
			order = 8,
			get = get("showPlayer"),
			set = set("showPlayer"),
		}
	end
	return {
		type = "group",
		name = ns.RaidFrameLogic.LABELS[key],
		order = order,
		args = args,
	}
end

local function aurasTab(module)
	local function getAuras(field)
		return function()
			return module.db.profile.auras[field]
		end
	end
	local function setAuras(field)
		return function(_, value)
			module.db.profile.auras[field] = value
			module:Refresh()
			notifyChange()
		end
	end

	local dispelColorArgs = {}
	for i, name in ipairs(ns.RaidFrameLogic.DISPEL_TYPES) do
		dispelColorArgs["dispelColor" .. name] = {
			type = "color",
			name = name .. " colour",
			desc = "In combat, colour changes apply after /reload.",
			hasAlpha = false,
			order = 9 + i * 0.1,
			get = function()
				local c = module.db.profile.auras.dispelColors[name]
				return c.r, c.g, c.b
			end,
			set = function(_, r, g, b)
				local c = module.db.profile.auras.dispelColors[name]
				c.r, c.g, c.b = r, g, b
				module:Refresh()
				notifyChange()
			end,
		}
	end
	dispelColorArgs.resetColors = {
		type = "execute",
		name = "Reset colours",
		order = 9.5,
		func = function()
			for name, c in pairs(ns.RaidFrameLogic.DispelColorMap(nil)) do
				module.db.profile.auras.dispelColors[name] = { r = c.r, g = c.g, b = c.b }
			end
			module:Refresh()
			notifyChange()
		end,
	}

	local buffsGroup = auraListGroup(module, "buffs", "Buffs", 10, true)
	buffsGroup.args.info = {
		type = "description",
		order = 0,
		name = "Adds to the built-in healer buff list.",
	}

	local args = {
		limitation = {
			type = "description",
			order = 1,
			name = "In combat the game hides aura details from addons. Buff and defensive lists, 'mine only' and "
				.. "hidden spells still apply in combat by spell ID; spell names count only if they match a known "
				.. "spell. The debuff list and hidden debuffs apply out of combat only; in combat the default "
				.. "debuff categories are shown.",
		},
		debuffScope = {
			type = "select",
			name = "Debuff scope",
			order = 2,
			values = function()
				return ns.RaidFrameLogic.SCOPE_VALUES
			end,
			get = function()
				return module.db.profile.auras.debuffScope
			end,
			set = function(_, value)
				module.db.profile.auras.debuffScope = value
				module:Refresh()
				notifyChange()
			end,
		},
		dispelHighlight = {
			type = "toggle",
			name = "Dispel highlight",
			order = 3,
			get = function()
				return module.db.profile.auras.dispelHighlight
			end,
			set = function(_, value)
				module.db.profile.auras.dispelHighlight = value
				module:Refresh()
				notifyChange()
			end,
		},
		dispelIconBorder = {
			type = "toggle",
			name = "Dispel icon border",
			order = 4,
			get = function()
				return module.db.profile.auras.dispelIconBorder
			end,
			set = function(_, value)
				module.db.profile.auras.dispelIconBorder = value
				module:Refresh()
				notifyChange()
			end,
		},
		onlyDispellable = {
			type = "toggle",
			name = "Only dispellable by me",
			desc = "In combat, 'all types' shows debuffs someone in your group can dispel",
			order = 5,
			get = function()
				return module.db.profile.auras.onlyDispellable
			end,
			set = function(_, value)
				module.db.profile.auras.onlyDispellable = value
				module:Refresh()
				notifyChange()
			end,
		},
		ownBuffsOnly = {
			type = "toggle",
			name = "Own buffs only",
			desc = "Only show listed buffs that you cast yourself.",
			order = 6,
			get = getAuras("ownBuffsOnly"),
			set = setAuras("ownBuffsOnly"),
		},
		dispelStyle = {
			type = "select",
			name = "Dispel style",
			order = 7,
			values = function()
				return ns.RaidFrameLogic.DISPEL_STYLE_VALUES
			end,
			get = getAuras("dispelStyle"),
			set = setAuras("dispelStyle"),
		},
		dispelThickness = {
			type = "range",
			name = "Dispel border thickness",
			order = 8,
			min = 1,
			max = 6,
			step = 1,
			get = getAuras("dispelThickness"),
			set = setAuras("dispelThickness"),
		},
		dispelTintAlpha = {
			type = "range",
			name = "Dispel tint alpha",
			order = 9,
			min = 5,
			max = 100,
			step = 5,
			get = getAuras("dispelTintAlpha"),
			set = setAuras("dispelTintAlpha"),
		},
		buffs = buffsGroup,
		debuffs = auraListGroup(module, "debuffs", "Debuffs", 11, false),
		defensives = auraListGroup(module, "defensives", "Defensives", 12, false),
		hidden = auraListGroup(module, "blacklist", "Hidden", 13, false),
		status = {
			type = "description",
			order = 20,
			name = function()
				return listStatusText(module)
			end,
		},
	}
	for key, def in pairs(dispelColorArgs) do
		args[key] = def
	end

	return {
		type = "group",
		name = "Auras",
		order = TAB_ORDER.auras,
		args = args,
	}
end

function Options.Build(module)
	local function get(key)
		return function()
			return module.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			module.db.profile[key] = value
			module:Refresh()
			notifyChange()
		end
	end
	return {
		type = "group",
		name = "RaidFrames",
		childGroups = "tab",
		args = {
			enabled = { type = "toggle", name = "Enabled", order = 1, get = get("enabled"), set = set("enabled") },
			general = generalTab(module),
			party = layoutTab(module, "party", TAB_ORDER.party),
			raid20 = layoutTab(module, "raid20", TAB_ORDER.raid20),
			raid40 = layoutTab(module, "raid40", TAB_ORDER.raid40),
			mainTank = layoutTab(module, "mainTank", TAB_ORDER.mainTank),
			auras = aurasTab(module),
		},
	}
end

ns.Debug:RegisterChecks("RaidFrames", function()
	local function countArgsOfType(args, kind)
		local count = 0
		for _, def in pairs(args) do
			if type(def) == "table" and def.type == kind then
				count = count + 1
			end
		end
		return count
	end

	return {
		{
			name = "options lists",
			run = function()
				local module = ns.addon:GetModule("RaidFrames", true)
				if not module or not module.db then
					return "INFO", "module unavailable"
				end
				local auras = module.db.profile.auras
				return "INFO", #auras.buffs, #auras.debuffs, #auras.blacklist
			end,
		},
		{
			name = "options tabs",
			run = function()
				local module = ns.addon:GetModule("RaidFrames", true)
				if not module then
					return "INFO", "module unavailable"
				end
				local ok, built = pcall(Options.Build, module)
				if not ok or type(built) ~= "table" or type(built.args) ~= "table" then
					return "FAIL", "build error"
				end
				local count = countArgsOfType(built.args, "group")
				if count == 6 then
					return "PASS", count
				end
				return "FAIL", count
			end,
		},
	}
end)
