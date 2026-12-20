local addonName, ns = ...

local L = ns.CooldownManagerLogic
local Auras = ns.CooldownManagerAuras

local Options = {
	newBarName = "",
	newBarKind = "cooldown",
	selectedEntry = {},
}
ns.CooldownManagerOptions = Options

local Registry = LibStub("AceConfigRegistry-3.0")
local APP_NAME = "MerrinxUI"
local OPTIONS_UI_NAME = "MerrinxUI-1.0"

local FIXED_TAB_KEYS = { "general", "cooldowns", "utility", "buffs", "customBuffs" }
local TAB_ORDER = {
	general = 1,
	cooldowns = 2,
	utility = 3,
	buffs = 4,
	customBuffs = 5,
	custom1 = 6,
	custom2 = 7,
	custom3 = 8,
	custom4 = 9,
	custom5 = 10,
}

local TAB_FALLBACKS = {
	general = "General",
	cooldowns = "Cooldowns",
	utility = "Utility",
	buffs = "Buffs",
	customBuffs = "Custom Buffs",
	custom1 = "Custom 1",
	custom2 = "Custom 2",
	custom3 = "Custom 3",
	custom4 = "Custom 4",
	custom5 = "Custom 5",
}

local function notifyChange()
	Registry:NotifyChange(APP_NAME)
end

local function barFor(module, key)
	return module:GetBar(key)
end

local function barName(module, key)
	local bar = barFor(module, key)
	if type(bar) == "table" and type(bar.name) == "string" and bar.name ~= "" then
		return bar.name
	end
	return TAB_FALLBACKS[key] or key
end

local function selectedEntryKey(module, key)
	local selected = Options.selectedEntry[key]
	if type(selected) ~= "string" then
		return nil
	end
	for _, entry in ipairs(module:Entries(key)) do
		if L.EntryKey(entry) == selected then
			return selected
		end
	end
	Options.selectedEntry[key] = nil
	return nil
end

local function selectedEntry(module, key)
	local selected = selectedEntryKey(module, key)
	if not selected then
		return nil
	end
	for _, entry in ipairs(module:Entries(key)) do
		if L.EntryKey(entry) == selected then
			return entry
		end
	end
	return nil
end

local function kindUsage(kind)
	if kind == "buff" then
		return "Spell ID or spell name. Example: buff:21562, 21562, Power Word: Fortitude"
	end
	if kind == "timer" then
		return "Spell ID or name with duration in seconds. Example: 12345 15, Power Word: Shield=30"
	end
	return "Spell, item or trinket slot. Example: spell:116, item:19019, slot:13"
end

local function entryListText(module, key)
	local list = module:Entries(key)
	if #list == 0 then
		return "No entries configured."
	end
	local rows = {}
	for i, entry in ipairs(list) do
		rows[i] = i .. ". " .. module:EntryLabel(entry)
	end
	return table.concat(rows, "\n")
end

local function unresolvedText(module, key)
	local unresolved = module:Unresolved(key)
	if #unresolved == 0 then
		return ""
	end
	return "Unresolved: " .. table.concat(unresolved, ", ")
end

local function formatMinutes(seconds)
	if type(seconds) ~= "number" or seconds <= 0 then
		return nil
	end
	return math.floor(seconds / 60 + 0.5)
end

local function enchantCurrentLabel(info)
	if info == false or info == nil then
		return "none"
	end
	if type(info) ~= "table" then
		return "none"
	end
	if info.secret == true then
		return "hidden in combat"
	end
	if type(info.enchantID) ~= "number" then
		return "none"
	end
	local text = "enchant " .. info.enchantID
	local minutes = formatMinutes(info.remainingSeconds)
	if minutes and minutes > 0 then
		text = text .. ", " .. minutes .. " min"
	end
	return text
end

local function currentEnchantsText()
	local current = Auras.CurrentEnchants()
	local parts = {}
	for _, slot in ipairs(L.ENCHANT_SLOTS) do
		parts[#parts + 1] = slot.label .. ": " .. enchantCurrentLabel(current[slot.key])
	end
	return table.concat(parts, "; ")
end

local function enchantFilterText(filters)
	if #filters == 0 then
		return "none"
	end
	local labels = {}
	for i, filter in ipairs(filters) do
		local label = filter.label
		if type(label) == "string" and label ~= "" then
			labels[i] = filter.id .. " " .. label
		else
			labels[i] = tostring(filter.id)
		end
	end
	return table.concat(labels, ", ")
end

local function enchantSlotInfo(module, key, slot)
	local cfg = module:EnchantSlot(key, slot.key)
	local current = Auras.CurrentEnchants()[slot.key]
	return "Filters: " .. enchantFilterText(cfg.filters) .. "; current: " .. enchantCurrentLabel(current)
end

local function enchantsGroup(module, key)
	local args = {}
	local order = 1
	for _, slot in ipairs(L.ENCHANT_SLOTS) do
		local slotKey = slot.key
		args[slotKey] = {
			type = "toggle",
			name = slot.label,
			order = order,
			get = function()
				return module:EnchantSlot(key, slotKey).enabled == true
			end,
			set = function(_, value)
				module:SetEnchantEnabled(key, slotKey, value)
				notifyChange()
			end,
		}
		order = order + 1
		args[slotKey .. "Add"] = {
			type = "input",
			name = "Add filter",
			order = order,
			usage = "Enchant ID, optionally ID=Label",
			get = function()
				return ""
			end,
			set = function(_, value)
				if value == "" then
					return
				end
				local ok = module:AddEnchantFilter(key, slotKey, value)
				if ok then
					notifyChange()
				end
			end,
		}
		order = order + 1
		args[slotKey .. "Remove"] = {
			type = "select",
			name = "Remove filter",
			order = order,
			values = function()
				local values = {}
				for _, filter in ipairs(module:EnchantSlot(key, slotKey).filters) do
					local label = filter.label
					if type(label) == "string" and label ~= "" then
						values[filter.id] = filter.id .. " " .. label
					else
						values[filter.id] = tostring(filter.id)
					end
				end
				return values
			end,
			get = function()
				return nil
			end,
			set = function(_, value)
				if module:RemoveEnchantFilter(key, slotKey, value) then
					notifyChange()
				end
			end,
		}
		order = order + 1
		args[slotKey .. "Info"] = {
			type = "description",
			name = function()
				return enchantSlotInfo(module, key, slot)
			end,
			order = order,
		}
		order = order + 1
	end

	return {
		type = "group",
		name = "Weapon enchants",
		inline = true,
		order = 3,
		hidden = function()
			local bar = barFor(module, key)
			return not (bar and bar.kind == "buff" and Auras.SupportsEnchants())
		end,
		args = args,
	}
end

local function entriesGroup(module, key)
	return {
		type = "group",
		name = "Tracked",
		inline = true,
		order = 2,
		args = {
			add = {
				type = "input",
				name = "Add",
				desc = function()
					local bar = barFor(module, key)
					return kindUsage(bar and bar.kind)
				end,
				get = function()
					return ""
				end,
				set = function(_, value)
					if value == "" then
						return
					end
					module:AddEntries(key, value)
				end,
				order = 1,
			},
			entry = {
				type = "select",
				name = "Entry",
				values = function()
					local values = {}
					for i, entry in ipairs(module:Entries(key)) do
						local entryKey = L.EntryKey(entry)
						if entryKey then
							values[entryKey] = i .. ". " .. module:EntryLabel(entry)
						end
					end
					return values
				end,
				get = function()
					return selectedEntryKey(module, key)
				end,
				set = function(_, value)
					Options.selectedEntry[key] = value
					notifyChange()
				end,
				order = 2,
			},
			moveUp = {
				type = "execute",
				name = "Move up",
				disabled = function()
					return selectedEntryKey(module, key) == nil
				end,
				func = function()
					local entryKey = selectedEntryKey(module, key)
					if entryKey and module:MoveEntry(key, entryKey, -1) then
						notifyChange()
					end
				end,
				order = 3,
			},
			moveDown = {
				type = "execute",
				name = "Move down",
				disabled = function()
					return selectedEntryKey(module, key) == nil
				end,
				func = function()
					local entryKey = selectedEntryKey(module, key)
					if entryKey and module:MoveEntry(key, entryKey, 1) then
						notifyChange()
					end
				end,
				order = 4,
			},
			remove = {
				type = "execute",
				name = "Remove",
				disabled = function()
					return selectedEntryKey(module, key) == nil
				end,
				func = function()
					local entryKey = selectedEntryKey(module, key)
					if entryKey and module:RemoveEntry(key, entryKey) then
						Options.selectedEntry[key] = nil
						notifyChange()
					end
				end,
				order = 5,
			},
			sound = {
				type = "select",
				name = "Sound",
				desc = "Plays when this buff newly appears or the timer starts; silent while auras are hidden",
				order = 6,
				values = function()
					return ns.Media:SoundValues()
				end,
				hidden = function()
					local entry = selectedEntry(module, key)
					return not (entry and (entry.type == "buff" or entry.type == "timer"))
				end,
				get = function()
					local entry = selectedEntry(module, key)
					return entry and entry.sound or ns.Media.NO_SOUND
				end,
				set = function(_, value)
					local entryKey = selectedEntryKey(module, key)
					if entryKey and module:SetEntrySound(key, entryKey, value) then
						ns.Media:PlaySound(value)
						notifyChange()
					end
				end,
			},
			warnMissing = {
				type = "toggle",
				name = "Indicate when missing",
				order = 6.5,
				desc = "Shows a red, glowing placeholder after the active buffs while you lack this buff; "
					.. "keeps its last state while auras are hidden in combat",
				hidden = function()
					local entry = selectedEntry(module, key)
					return not (entry and entry.type == "buff")
				end,
				get = function()
					local entry = selectedEntry(module, key)
					return entry and entry.warnMissing == true or false
				end,
				set = function(_, value)
					local entryKey = selectedEntryKey(module, key)
					if entryKey then
						module:SetEntryWarnMissing(key, entryKey, value)
					end
				end,
			},
			list = {
				type = "description",
				name = function()
					return entryListText(module, key)
				end,
				order = 7,
			},
			unresolved = {
				type = "description",
				name = function()
					return unresolvedText(module, key)
				end,
				hidden = function()
					return #module:Unresolved(key) == 0
				end,
				order = 8,
			},
		},
	}
end

local function layoutGroup(module, key)
	local function getField(field)
		local bar = barFor(module, key)
		if not bar then
			return nil
		end
		return bar[field]
	end

	local function setField(field, value)
		module:SetBarOption(key, field, value)
	end

	return {
		type = "group",
		name = "Layout",
		inline = true,
		order = 1,
		args = {
			enabled = {
				type = "toggle",
				name = "Enabled",
				order = 1,
				get = function()
					return getField("enabled") == true
				end,
				set = function(_, value)
					setField("enabled", value)
				end,
			},
			name = {
				type = "input",
				name = "Name",
				order = 2,
				hidden = function()
					return not L.IsCustomKey(key)
				end,
				get = function()
					return barName(module, key)
				end,
				set = function(_, value)
					if module:RenameBar(key, value) then
						notifyChange()
					end
				end,
			},
			visibility = {
				type = "select",
				name = "Visibility",
				order = 3,
				values = function()
					local bar = barFor(module, key)
					return L.VisibilityValues(bar and bar.kind)
				end,
				get = function()
					return getField("visibility")
				end,
				set = function(_, value)
					setField("visibility", value)
				end,
			},
			iconSize = {
				type = "range",
				name = "Icon size",
				order = 4,
				min = L.RANGES.iconSize.min,
				max = L.RANGES.iconSize.max,
				step = L.RANGES.iconSize.step,
				get = function()
					return getField("iconSize")
				end,
				set = function(_, value)
					setField("iconSize", value)
				end,
			},
			spacing = {
				type = "range",
				name = "Spacing",
				order = 5,
				min = L.RANGES.spacing.min,
				max = L.RANGES.spacing.max,
				step = L.RANGES.spacing.step,
				get = function()
					return getField("spacing")
				end,
				set = function(_, value)
					setField("spacing", value)
				end,
			},
			perRow = {
				type = "range",
				name = "Icons per row",
				order = 6,
				min = L.RANGES.perRow.min,
				max = L.RANGES.perRow.max,
				step = L.RANGES.perRow.step,
				get = function()
					return getField("perRow")
				end,
				set = function(_, value)
					setField("perRow", value)
				end,
			},
			orientation = {
				type = "select",
				name = "Orientation",
				order = 7,
				values = L.ORIENTATIONS,
				hidden = function()
					local bar = barFor(module, key)
					return bar and bar.kind == "buff" and not Auras.SupportsFlow()
				end,
				get = function()
					return getField("orientation")
				end,
				set = function(_, value)
					setField("orientation", value)
				end,
			},
			growX = {
				type = "select",
				name = "Horizontal growth",
				order = 8,
				values = L.GROW_X,
				hidden = function()
					local bar = barFor(module, key)
					return bar and bar.kind == "buff" and not Auras.SupportsFlow()
				end,
				get = function()
					return getField("growX")
				end,
				set = function(_, value)
					setField("growX", value)
				end,
			},
			growY = {
				type = "select",
				name = "Vertical growth",
				order = 9,
				values = L.GROW_Y,
				hidden = function()
					local bar = barFor(module, key)
					return bar and bar.kind == "buff" and not Auras.SupportsFlow()
				end,
				get = function()
					return getField("growY")
				end,
				set = function(_, value)
					setField("growY", value)
				end,
			},
			maxIcons = {
				type = "range",
				name = "Max icons",
				order = 10,
				min = L.RANGES.maxIcons.min,
				max = L.RANGES.maxIcons.max,
				step = L.RANGES.maxIcons.step,
				hidden = function()
					local bar = barFor(module, key)
					return not (bar and (bar.kind == "buff" or bar.kind == "timer"))
				end,
				get = function()
					return getField("maxIcons")
				end,
				set = function(_, value)
					setField("maxIcons", value)
				end,
			},
			showCountdown = {
				type = "toggle",
				name = "Show countdown",
				order = 11,
				get = function()
					return getField("showCountdown") == true
				end,
				set = function(_, value)
					setField("showCountdown", value)
				end,
			},
			showGCD = {
				type = "toggle",
				name = "Show global cooldown",
				order = 12,
				hidden = function()
					local bar = barFor(module, key)
					return bar and bar.kind ~= "cooldown"
				end,
				get = function()
					return getField("showGCD") == true
				end,
				set = function(_, value)
					setField("showGCD", value)
				end,
			},
			desaturate = {
				type = "toggle",
				name = "Desaturate when unusable",
				order = 13,
				hidden = function()
					local bar = barFor(module, key)
					return bar and bar.kind ~= "cooldown"
				end,
				get = function()
					return getField("desaturate") == true
				end,
				set = function(_, value)
					setField("desaturate", value)
				end,
			},
			rangeTint = {
				type = "toggle",
				name = "Red when out of range",
				desc = "Tints spell icons red when your mouseover unit, or else your target, is out of the spell's range.",
				order = 13.5,
				hidden = function()
					local bar = barFor(module, key)
					return bar and bar.kind ~= "cooldown"
				end,
				get = function()
					return getField("rangeTint") == true
				end,
				set = function(_, value)
					setField("rangeTint", value)
				end,
			},
			procGlow = {
				type = "toggle",
				name = "Show proc glow",
				order = 14,
				hidden = function()
					local bar = barFor(module, key)
					return bar and bar.kind ~= "cooldown"
				end,
				get = function()
					return getField("procGlow") == true
				end,
				set = function(_, value)
					setField("procGlow", value)
				end,
			},
			onlyMine = {
				type = "toggle",
				name = "Only my buffs",
				order = 15,
				hidden = function()
					local bar = barFor(module, key)
					return not (bar and bar.kind == "buff")
				end,
				get = function()
					return getField("onlyMine") == true
				end,
				set = function(_, value)
					setField("onlyMine", value)
				end,
			},
		},
	}
end

local function barTab(module, key)
	return {
		type = "group",
		name = function()
			return barName(module, key)
		end,
		order = TAB_ORDER[key],
		hidden = function()
			return L.IsCustomKey(key) and barFor(module, key) == nil
		end,
		args = {
			layout = layoutGroup(module, key),
			entries = entriesGroup(module, key),
			enchants = enchantsGroup(module, key),
			removeBar = {
				type = "execute",
				name = "Remove bar",
				order = 4,
				hidden = function()
					return not L.IsCustomKey(key)
				end,
				confirm = true,
				func = function()
					module:RemoveBar(key)
					Options.selectedEntry[key] = nil
					notifyChange()
				end,
			},
		},
	}
end

function Options.Build(module)
	return {
		type = "group",
		name = "Cooldown Manager",
		childGroups = "tab",
		args = {
			enabled = {
				type = "toggle",
				name = "Enabled",
				order = 1,
				get = function()
					return module.db.profile.enabled == true
				end,
				set = function(_, value)
					module:SetEnabled(value)
				end,
			},
			general = {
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
						get = function()
							return module.db.profile.font
						end,
						set = function(_, value)
							module:SetGeneral("font", value)
						end,
					},
					fontSize = {
						type = "range",
						name = "Font size",
						order = 2,
						min = L.RANGES.fontSize.min,
						max = L.RANGES.fontSize.max,
						step = L.RANGES.fontSize.step,
						get = function()
							return module.db.profile.fontSize
						end,
						set = function(_, value)
							module:SetGeneral("fontSize", value)
						end,
					},
					tooltips = {
						type = "toggle",
						name = "Tooltips",
						order = 3,
						get = function()
							return module.db.profile.tooltips == true
						end,
						set = function(_, value)
							module:SetGeneral("tooltips", value)
						end,
					},
					hideBlizzard = {
						type = "toggle",
						name = "Hide Blizzard's Cooldown Manager",
						order = 4,
						get = function()
							return module.db.profile.hideBlizzard == true
						end,
						set = function(_, value)
							module:SetGeneral("hideBlizzard", value)
						end,
					},
					newBarHeader = {
						type = "header",
						name = "Create custom bar",
						order = 10,
					},
					newBarName = {
						type = "input",
						name = "Name",
						order = 11,
						get = function()
							return Options.newBarName
						end,
						set = function(_, value)
							Options.newBarName = value
						end,
					},
					newBarKind = {
						type = "select",
						name = "Kind",
						order = 12,
						values = L.KINDS,
						get = function()
							return Options.newBarKind
						end,
						set = function(_, value)
							Options.newBarKind = value
						end,
					},
					addBar = {
						type = "execute",
						name = "Add bar",
						order = 13,
						disabled = function()
							return L.NextCustomKey(module.db.profile.bars) == nil
						end,
						func = function()
							local key = module:AddBar(Options.newBarKind, Options.newBarName)
							if key then
								Options.newBarName = ""
								notifyChange()
							end
						end,
					},
					reseed = {
						type = "execute",
						name = "Reseed from known spells",
						order = 14,
						confirm = true,
						func = function()
							module:Reseed()
						end,
					},
					enchantsInfo = {
						type = "description",
						name = function()
							return currentEnchantsText()
						end,
						order = 15,
					},
					blizzardInfo = {
						type = "description",
						name = "The Hide Blizzard option controls cooldownViewerEnabled for this account.",
						order = 16,
					},
				},
			},
			cooldowns = barTab(module, "cooldowns"),
			utility = barTab(module, "utility"),
			buffs = barTab(module, "buffs"),
			customBuffs = barTab(module, "customBuffs"),
			custom1 = barTab(module, "custom1"),
			custom2 = barTab(module, "custom2"),
			custom3 = barTab(module, "custom3"),
			custom4 = barTab(module, "custom4"),
			custom5 = barTab(module, "custom5"),
		},
	}
end

ns.Debug:RegisterChecks("CooldownManager", function()
	return {
		{
			name = "options node",
			run = function()
				local options = Registry:GetOptionsTable(APP_NAME, "dialog", OPTIONS_UI_NAME)
				local node = type(options) == "table" and options.args and options.args.CooldownManager
				if type(node) ~= "table" or node.childGroups ~= "tab" or type(node.args) ~= "table" then
					return "FAIL", "invalid root"
				end
				for _, key in ipairs(FIXED_TAB_KEYS) do
					if type(node.args[key]) ~= "table" then
						return "FAIL", "missing " .. key
					end
				end
				local module = ns.addon:GetModule("CooldownManager", true)
				if not module then
					return "SKIP", "module unavailable"
				end
				for _, key in ipairs(L.CUSTOM_KEYS) do
					local tab = node.args[key]
					if type(tab) ~= "table" then
						return "FAIL", "missing " .. key
					end
					local hidden = tab.hidden
					if type(hidden) == "function" then
						local ok, value = pcall(hidden, {})
						if not ok then
							return "FAIL", "hidden error " .. key
						end
						hidden = value
					end
					hidden = hidden == true
					local expected = module:GetBar(key) == nil
					if hidden ~= expected then
						return "FAIL", key, hidden, expected
					end
				end
				return "PASS"
			end,
		},
	}
end)
