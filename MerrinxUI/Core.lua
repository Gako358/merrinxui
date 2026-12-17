local addonName, ns = ...

local MerrinxUI = LibStub("AceAddon-3.0"):NewAddon(addonName, "AceConsole-3.0", "AceEvent-3.0")
ns.addon = MerrinxUI

local slashVerbs = {}
local RESERVED = {
	unlock = true,
	lock = true,
	debug = true,
	test = true,
	log = true,
	kos = true,
	copy = true,
}

function MerrinxUI:GetPluginAPI(version)
	if version ~= 1 then
		return nil
	end
	return {
		version = 1,
		Theme = ns.Theme,
		Media = ns.Media,
		Mover = ns.Mover,
		Debug = ns.Debug,
		OptionsWindow = ns.OptionsWindow,
	}
end

function MerrinxUI:RegisterSlash(verb, handler)
	if type(verb) ~= "string" or not verb:match("^%l[%l%d]*$") then
		error("RegisterSlash: invalid verb '" .. tostring(verb) .. "'", 2)
	end
	if type(handler) ~= "function" then
		error("RegisterSlash: handler must be a function", 2)
	end
	if RESERVED[verb] then
		error("RegisterSlash: verb '" .. verb .. "' is reserved", 2)
	end
	if slashVerbs[verb] then
		error("RegisterSlash: verb '" .. verb .. "' is already registered", 2)
	end
	slashVerbs[verb] = handler
end

function MerrinxUI:OnInitialize()
	self.db = LibStub("AceDB-3.0"):New("MerrinxUIDB", { profile = {}, global = {} }, true)
	self.db.RegisterCallback(self, "OnProfileChanged", "RefreshModules")
	self.db.RegisterCallback(self, "OnProfileCopied", "RefreshModules")
	self.db.RegisterCallback(self, "OnProfileReset", "RefreshModules")

	self:RegisterChatCommand("mui", "SlashCommand")
	self:RegisterChatCommand("merrinxui", "SlashCommand")
end

local function buildOptionsTree(self, modules)
	local root = {
		type = "group",
		name = "MerrinxUI",
		childGroups = "tree",
		args = {
			unlock = {
				type = "toggle",
				name = "Unlock frames",
				order = 1,
				get = function()
					return ns.Mover:IsUnlocked()
				end,
				set = function(_, value)
					ns.Mover:SetUnlocked(value)
				end,
			},
			profiles = LibStub("AceDBOptions-3.0"):GetOptionsTable(self.db),
		},
	}
	root.args.profiles.order = -1

	for name, module in pairs(modules) do
		root.args[name] = module:GetOptions()
	end

	return root
end

function MerrinxUI:OnEnable()
	local modules = {}
	for name, module in self:IterateModules() do
		if module.GetOptions then
			modules[name] = module
		end
	end

	local blessings = self:GetModule("Blessings", true)
	if blessings then
		blessings:GetTabOptions()
	end

	local cache
	LibStub("AceConfig-3.0"):RegisterOptionsTable("MerrinxUI", function()
		if cache then
			return cache
		end
		local root = buildOptionsTree(self, modules)
		cache = root
		return cache
	end)
end

function MerrinxUI:RefreshModules()
	for _, module in self:IterateModules() do
		if module.Refresh then
			module:Refresh()
		end
	end
end

function MerrinxUI:OpenOptions()
	ns.OptionsWindow:Open()
end

function MerrinxUI:SlashCommand(input)
	local command = (input or ""):match("^%s*(.-)%s*$"):lower()
	if command == "unlock" then
		ns.Mover:SetUnlocked(true)
	elseif command == "lock" then
		ns.Mover:SetUnlocked(false)
	else
		local verb, arg = command:match("^(%S*)%s*(.-)$")
		if verb == "debug" or verb == "test" or verb == "log" then
			ns.Debug:Slash(verb, arg)
		elseif verb == "kos" then
			self:GetModule("EnemySpotter"):Slash(arg)
		elseif verb == "copy" then
			self:GetModule("Chat"):ShowCopy()
		elseif slashVerbs[verb] then
			slashVerbs[verb](arg)
		else
			self:OpenOptions()
		end
	end
end
