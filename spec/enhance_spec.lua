describe("Enhance", function()
	local ns, addon, Enhance
	local requested, modules, displayNames, hiddenTabs

	before_each(function()
		requested = {}
		displayNames = {}
		hiddenTabs = {}
		modules = {
			Performance = true,
			BuffReminders = true,
			CastBars = true,
			CooldownVoice = true,
			Flights = true,
			GearAdvisor = true,
			Interface = true,
			IRS = true,
			Library = true,
			Loot = true,
			LowRank = true,
			Merchant = true,
			MouseCircle = true,
			PetTraining = true,
			Professions = true,
			Quests = true,
			RangeText = true,
			Social = true,
			SpellHistory = true,
			Transports = true,
			Warnings = true,
			Windows = true,
			XPBar = true,
		}

		ns = {}
		addon = {
			NewModule = function(self, name)
				local module = {}
				self[name] = module
				return module
			end,
			GetModule = function(self, name)
				requested[#requested + 1] = name
				if modules[name] then
					return {
						GetTabOptions = function()
							return {
								type = "group",
								name = displayNames[name] or name,
								args = {},
								hidden = hiddenTabs[name],
							}
						end,
					}
				end
				return nil
			end,
		}
		ns.addon = addon

		assert(loadfile("MerrinxUI/Modules/Enhance.lua"))("MerrinxUI", ns)
		Enhance = addon.Enhance
	end)

	it("returns the Enhance group shape", function()
		local options = Enhance:GetOptions()
		assert.are.equal("Enhance QoL", options.name)
		assert.are.equal("tab", options.childGroups)
		assert.are.equal("group", options.type)
	end)

	it("requests exactly the TABS names", function()
		Enhance:GetOptions()
		assert.are.same({
			"AuctionMail",
			"Blessings",
			"BuffReminders",
			"CastBars",
			"CooldownVoice",
			"Flights",
			"GearAdvisor",
			"HealerMana",
			"InfoBar",
			"Interface",
			"IRS",
			"LayerHop",
			"Library",
			"Loot",
			"LowRank",
			"Merchant",
			"MouseCircle",
			"Performance",
			"PetTraining",
			"Professions",
			"Quests",
			"RangeText",
			"Social",
			"SpellHistory",
			"Transports",
			"Warnings",
			"Windows",
			"XPBar",
		}, requested)
	end)

	it("orders the 23 present modules alphabetically with LayerHop absent", function()
		local options = Enhance:GetOptions()
		local args = options.args
		local names = {}
		for name in pairs(args) do
			names[#names + 1] = name
		end
		assert.are.equal(23, #names)
		assert.is_nil(args.LayerHop)
		assert.are.equal(1, args.BuffReminders.order)
		assert.are.equal(2, args.CastBars.order)
		assert.are.equal(3, args.CooldownVoice.order)
		assert.are.equal(4, args.Flights.order)
		assert.are.equal(5, args.GearAdvisor.order)
		assert.are.equal(6, args.Interface.order)
		assert.are.equal(7, args.IRS.order)
		assert.are.equal(8, args.Library.order)
		assert.are.equal(9, args.Loot.order)
		assert.are.equal(10, args.LowRank.order)
		assert.are.equal(11, args.Merchant.order)
		assert.are.equal(12, args.MouseCircle.order)
		assert.are.equal(13, args.Performance.order)
		assert.are.equal(14, args.PetTraining.order)
		assert.are.equal(15, args.Professions.order)
		assert.are.equal(16, args.Quests.order)
		assert.are.equal(17, args.RangeText.order)
		assert.are.equal(18, args.Social.order)
		assert.are.equal(19, args.SpellHistory.order)
		assert.are.equal(20, args.Transports.order)
		assert.are.equal(21, args.Warnings.order)
		assert.are.equal(22, args.Windows.order)
		assert.are.equal(23, args.XPBar.order)
	end)

	it("slots HealerMana alphabetically between GearAdvisor and Interface when present", function()
		modules.HealerMana = true
		displayNames.HealerMana = "Healer Mana"
		local options = Enhance:GetOptions()
		assert.are.equal(5, options.args.GearAdvisor.order)
		assert.are.equal(6, options.args.HealerMana.order)
		assert.are.equal(7, options.args.Interface.order)
		assert.are.equal(8, options.args.IRS.order)
		assert.are.equal(24, options.args.XPBar.order)
	end)

	it("slots LayerHop alphabetically when present", function()
		modules.LayerHop = true
		local options = Enhance:GetOptions()
		assert.are.equal(8, options.args.LayerHop.order)
		assert.are.equal(9, options.args.Library.order)
		assert.are.equal(24, options.args.XPBar.order)
	end)

	it("sorts by the displayed tab name", function()
		displayNames.LowRank = "Spell Ranks"
		local options = Enhance:GetOptions()
		assert.are.equal(10, options.args.Merchant.order)
		assert.are.equal(17, options.args.Social.order)
		assert.are.equal(18, options.args.LowRank.order)
		assert.are.equal(19, options.args.SpellHistory.order)
	end)

	it("orders Blessings and InfoBar when both are present", function()
		modules.Blessings = true
		modules.InfoBar = true
		local options = Enhance:GetOptions()
		assert.are.equal(1, options.args.Blessings.order)
		assert.are.equal(2, options.args.BuffReminders.order)
		assert.are.equal(6, options.args.GearAdvisor.order)
		assert.are.equal(7, options.args.InfoBar.order)
		assert.are.equal(8, options.args.Interface.order)
		assert.are.equal(9, options.args.IRS.order)
		assert.are.equal(10, options.args.Library.order)
		assert.are.equal(25, options.args.XPBar.order)
	end)

	it("keeps a hidden Blessings tab but still orders it", function()
		modules.Blessings = true
		hiddenTabs.Blessings = true
		local options = Enhance:GetOptions()
		assert.is_true(options.args.Blessings.hidden)
		assert.are.equal(1, options.args.Blessings.order)
	end)
end)
