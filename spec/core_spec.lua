describe("Core", function()
	local ns, addon

	before_each(function()
		ns = {
			Theme = {},
			Media = {},
			Mover = {},
			Debug = {},
			OptionsWindow = {},
		}
		rawset(_G, "LibStub", function()
			return {
				NewAddon = function()
					return {}
				end,
			}
		end)
		assert(loadfile("MerrinxUI/Core.lua"))("MerrinxUI", ns)
		addon = ns.addon
	end)

	after_each(function()
		rawset(_G, "LibStub", nil)
	end)

	describe("GetPluginAPI", function()
		it("returns version 1 with the live host objects", function()
			local api = addon:GetPluginAPI(1)
			assert.are.equal(1, api.version)
			assert.are.equal(ns.Theme, api.Theme)
			assert.are.equal(ns.Media, api.Media)
			assert.are.equal(ns.Mover, api.Mover)
			assert.are.equal(ns.Debug, api.Debug)
			assert.are.equal(ns.OptionsWindow, api.OptionsWindow)
		end)

		it("returns nil for any other version", function()
			assert.is_nil(addon:GetPluginAPI(2))
		end)
	end)

	describe("RegisterSlash and SlashCommand", function()
		it("dispatches a registered verb with the trimmed, lowercased remainder", function()
			local received
			addon:RegisterSlash("zz", function(arg)
				received = arg
			end)
			addon:SlashCommand("ZZ  Foo Bar ")
			assert.are.equal("foo bar", received)
		end)

		it("errors when the verb is already registered", function()
			addon:RegisterSlash("zz", function() end)
			local ok = pcall(addon.RegisterSlash, addon, "zz", function() end)
			assert.is_false(ok)
		end)

		it("errors on a reserved verb", function()
			local ok = pcall(addon.RegisterSlash, addon, "debug", function() end)
			assert.is_false(ok)
		end)

		it("errors on an invalid verb", function()
			local ok = pcall(addon.RegisterSlash, addon, "Bad!", function() end)
			assert.is_false(ok)
		end)

		it("errors when the handler is not a function", function()
			local ok = pcall(addon.RegisterSlash, addon, "ok", 42)
			assert.is_false(ok)
		end)

		it("falls back to OpenOptions for an unregistered verb", function()
			local opened = false
			addon.OpenOptions = function()
				opened = true
			end
			addon:SlashCommand("hop")
			assert.is_true(opened)
		end)
	end)

	describe("OnEnable options", function()
		local fakeModules, fakeBlessings, registeredApp, registeredOpts, aceDBCalls

		local function fakeModule()
			return {
				calls = 0,
				GetOptions = function(self)
					self.calls = self.calls + 1
					return { type = "group", name = "Fake" }
				end,
			}
		end

		before_each(function()
			fakeModules = {}
			aceDBCalls = 0
			registeredApp, registeredOpts = nil, nil

			rawset(_G, "LibStub", function(lib)
				if lib == "AceConfig-3.0" then
					return {
						RegisterOptionsTable = function(_, app, opts)
							registeredApp = app
							registeredOpts = opts
						end,
					}
				elseif lib == "AceDBOptions-3.0" then
					return {
						GetOptionsTable = function()
							aceDBCalls = aceDBCalls + 1
							return { type = "group", args = {} }
						end,
					}
				end
				error("unexpected LibStub(" .. tostring(lib) .. ")")
			end)

			ns.Mover.IsUnlocked = function()
				return false
			end
			ns.Mover.SetUnlocked = function() end

			addon.db = {}
			addon.IterateModules = function()
				return pairs(fakeModules)
			end

			fakeBlessings = { tabCalls = 0 }
			fakeBlessings.GetTabOptions = function(self)
				self.tabCalls = self.tabCalls + 1
				return { type = "group", name = "Blessings" }
			end

			addon.GetModule = function(_, name)
				if name == "Blessings" then
					return fakeBlessings
				end
				return nil
			end
		end)

		it("pre-builds Blessings and registers a function without building the tree", function()
			fakeModules.Foo = fakeModule()
			fakeModules.Bar = {}

			addon:OnEnable()

			assert.are.equal("MerrinxUI", registeredApp)
			assert.are.equal("function", type(registeredOpts))
			assert.are.equal(0, fakeModules.Foo.calls)
			assert.are.equal(0, aceDBCalls)
			assert.are.equal(1, fakeBlessings.tabCalls)
		end)

		it("builds the tree on first GetOptionsTable call, matching the module snapshot", function()
			fakeModules.Foo = fakeModule()
			fakeModules.Bar = {}

			addon:OnEnable()
			local tree = registeredOpts("dialog", "MerrinxUI-1.0", "MerrinxUI")

			assert.are.equal("group", tree.type)
			assert.are.equal("MerrinxUI", tree.name)
			assert.are.equal("tree", tree.childGroups)
			assert.are.equal(1, tree.args.unlock.order)
			assert.are.equal(-1, tree.args.profiles.order)
			assert.is_table(tree.args.Foo)
			assert.is_nil(tree.args.Bar)
			assert.are.equal(1, fakeModules.Foo.calls)
			assert.are.equal(1, aceDBCalls)
		end)

		it("returns the same cached table on a second call without rebuilding", function()
			fakeModules.Foo = fakeModule()

			addon:OnEnable()
			local first = registeredOpts("dialog", "MerrinxUI-1.0", "MerrinxUI")
			local second = registeredOpts("dialog", "MerrinxUI-1.0", "MerrinxUI")

			assert.are.equal(first, second)
			assert.are.equal(1, fakeModules.Foo.calls)
			assert.are.equal(1, aceDBCalls)
		end)

		it("excludes a module added after OnEnable", function()
			fakeModules.Foo = fakeModule()

			addon:OnEnable()
			fakeModules.Baz = fakeModule()
			local tree = registeredOpts("dialog", "MerrinxUI-1.0", "MerrinxUI")

			assert.is_table(tree.args.Foo)
			assert.is_nil(tree.args.Baz)
		end)

		it("delegates the unlock toggle to ns.Mover", function()
			local unlocked = false
			ns.Mover.IsUnlocked = function()
				return unlocked
			end
			ns.Mover.SetUnlocked = function(_, value)
				unlocked = value
			end

			addon:OnEnable()
			local tree = registeredOpts("dialog", "MerrinxUI-1.0", "MerrinxUI")

			assert.is_false(tree.args.unlock.get())
			tree.args.unlock.set(nil, true)
			assert.is_true(unlocked)
		end)
	end)
end)
