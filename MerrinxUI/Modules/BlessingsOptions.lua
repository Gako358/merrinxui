local addonName, ns = ...

local L = ns.BlessingsLogic

local Options = {}
ns.BlessingsOptions = Options

local function titleCase(token)
	if type(token) ~= "string" or token == "" then
		return tostring(token)
	end
	return token:sub(1, 1) .. token:sub(2):lower()
end

local function blessingLabel(bid)
	local blessing = L.BLESSINGS[bid]
	if not blessing then
		return tostring(bid)
	end
	local name = blessing.single[1] and C_Spell.GetSpellName(blessing.single[1])
	if type(name) ~= "string" or issecretvalue(name) then
		name = nil
	end
	return name or titleCase(blessing.key)
end

local function knownValues(module)
	local values = { ["0"] = "None" }
	for _, bid in ipairs(module:KnownBlessings()) do
		values[tostring(bid)] = blessingLabel(bid)
	end
	return values
end

local function overrideValues(module)
	local values = { default = "Default", ["0"] = "Never" }
	for _, bid in ipairs(module:KnownBlessings()) do
		values[tostring(bid)] = blessingLabel(bid)
	end
	return values
end

local function classesGroup(module)
	local args = {}
	for i, class in ipairs(L.CLASSES) do
		args[class] = {
			type = "select",
			order = i,
			name = titleCase(class),
			values = function()
				return knownValues(module)
			end,
			get = function()
				return tostring(module.db.char.assignments[class] or 0)
			end,
			set = function(_, value)
				module:SetAssignment(class, tonumber(value))
			end,
		}
	end
	return {
		type = "group",
		inline = true,
		order = 7,
		name = "Class assignments",
		hidden = module.isDruid,
		args = args,
	}
end

local function paladinOverridesArgs(module)
	local args = {}
	for i, member in ipairs(module:Roster()) do
		args[member.key] = {
			type = "select",
			order = i,
			name = member.name,
			values = function()
				return overrideValues(module)
			end,
			get = function()
				local value = module.db.char.overrides[member.key]
				if value == nil then
					return "default"
				end
				return tostring(value)
			end,
			set = function(_, value)
				if value == "default" then
					module:SetOverride(member.key, nil)
				else
					module:SetOverride(member.key, tonumber(value))
				end
			end,
		}
	end
	return args
end

local function druidOverridesArgs(module)
	local args = {}
	for i, member in ipairs(module:Roster()) do
		args[member.key .. "_mark"] = {
			type = "select",
			order = i * 2 - 1,
			name = member.name,
			values = { default = "Default", never = "Never" },
			get = function()
				return module.db.char.druidNever[member.key] and "never" or "default"
			end,
			set = function(_, value)
				module:SetMarkNever(member.key, value == "never")
			end,
		}
		args[member.key .. "_thorns"] = {
			type = "toggle",
			order = i * 2,
			name = "Thorns",
			get = function()
				return module.db.char.thorns[member.key] == true
			end,
			set = function(_, value)
				module:SetThorns(member.key, value)
			end,
		}
	end
	return args
end

local function overridesArgs(module)
	if module.isDruid then
		return druidOverridesArgs(module)
	end
	return paladinOverridesArgs(module)
end

local function overridesGroup(module)
	return {
		type = "group",
		inline = true,
		order = 8,
		name = "Player overrides",
		args = overridesArgs(module),
	}
end

local function peersText(module)
	local peers = module:Peers()
	local keys = {}
	for key in pairs(peers) do
		keys[#keys + 1] = key
	end
	table.sort(keys)

	local lines = { "Other paladins:" }
	if #keys == 0 then
		lines[#lines + 1] = "None detected."
	else
		for _, key in ipairs(keys) do
			local assignments = peers[key].assignments or {}
			local parts = {}
			for _, class in ipairs(L.CLASSES) do
				local bid = assignments[class]
				if bid and bid > 0 then
					parts[#parts + 1] = titleCase(class) .. "=" .. blessingLabel(bid)
				end
			end
			lines[#lines + 1] = key .. (#parts > 0 and (": " .. table.concat(parts, ", ")) or "")
		end
	end

	local conflicts = ns.BlessingsSyncLogic.Conflicts(module.db.char.assignments, peers)
	if #conflicts > 0 then
		lines[#lines + 1] = ""
		lines[#lines + 1] = "Conflicts:"
		for _, conflict in ipairs(conflicts) do
			lines[#lines + 1] = titleCase(conflict.class)
				.. " "
				.. blessingLabel(conflict.bid)
				.. " also assigned to "
				.. conflict.peer
		end
	end
	return table.concat(lines, "\n")
end

function Options.Build(module)
	local profile = module.db.profile

	local function get(key)
		return function()
			return profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			profile[key] = value
			module:Refresh()
		end
	end

	local options = {
		type = "group",
		name = "Blessings",
		hidden = not module.supported,
		args = {
			enabled = {
				type = "toggle",
				order = 1,
				name = "Enabled",
				get = get("enabled"),
				set = set("enabled"),
			},
			useGreater = {
				type = "toggle",
				order = 2,
				name = module.isDruid and "Use Gift of the Wild" or "Use Greater Blessings",
				get = get("useGreater"),
				set = set("useGreater"),
			},
			rebuffMinutes = {
				type = "range",
				order = 3,
				name = "Rebuff threshold",
				min = 1,
				max = 30,
				step = 1,
				get = get("rebuffMinutes"),
				set = set("rebuffMinutes"),
			},
			sync = {
				type = "toggle",
				order = 4,
				name = "Sync",
				hidden = module.isDruid,
				get = get("sync"),
				set = set("sync"),
			},
			acceptLeader = {
				type = "toggle",
				order = 5,
				name = "Accept leader assignments",
				hidden = module.isDruid,
				get = get("acceptLeader"),
				set = set("acceptLeader"),
			},
			binding = {
				type = "description",
				order = 6,
				name = function()
					return "Key binding: " .. (GetBindingKey(L.BINDING) or "Not bound")
				end,
			},
			classes = classesGroup(module),
			overrides = overridesGroup(module),
			peers = {
				type = "description",
				order = 9,
				hidden = module.isDruid,
				name = function()
					return peersText(module)
				end,
			},
		},
	}

	module.options = options
	return options
end

function Options.Refresh(module)
	if type(module.options) ~= "table" then
		return
	end
	module.options.args.overrides.args = overridesArgs(module)
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
end

ns.Debug:RegisterChecks("BlessingsOptions", function()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				local function check(name, fn)
					if type(fn) ~= "function" then
						missing[#missing + 1] = name
					end
				end
				check("GetBindingKey", GetBindingKey)
				check("C_Spell.GetSpellName", C_Spell and C_Spell.GetSpellName)
				if #missing > 0 then
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
	}
end)
