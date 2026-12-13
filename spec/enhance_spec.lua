describe("Enhance", function()
	local ns, addon, Enhance
	local requested, modules

	before_each(function()
		requested = {}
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
							return { type = "group", name = name, args = {} }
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

	it("requests exactly the TABS names in order", function()
		Enhance:GetOptions()
		assert.are.same({
			"Performance",
			"BuffReminders",
			"CastBars",
			"CooldownVoice",
			"Flights",
			"GearAdvisor",
			"Interface",
			"IRS",
			"Library",
			"Loot",
			"LowRank",
			"Merchant",
			"MouseCircle",
			"PetTraining",
			"Professions",
			"Quests",
			"RangeText",
			"Social",
			"SpellHistory",
			"Warnings",
			"Windows",
			"XPBar",
			"LayerHop",
		}, requested)
	end)

	it("orders the 22 present modules by TABS order with LayerHop absent", function()
		local options = Enhance:GetOptions()
		local args = options.args
		local names = {}
		for name in pairs(args) do
			names[#names + 1] = name
		end
		assert.are.equal(22, #names)
		assert.is_nil(args.LayerHop)
		assert.are.equal(1, args.Performance.order)
		assert.are.equal(2, args.BuffReminders.order)
		assert.are.equal(3, args.CastBars.order)
		assert.are.equal(4, args.CooldownVoice.order)
		assert.are.equal(5, args.Flights.order)
		assert.are.equal(6, args.GearAdvisor.order)
		assert.are.equal(7, args.Interface.order)
		assert.are.equal(8, args.IRS.order)
		assert.are.equal(9, args.Library.order)
		assert.are.equal(10, args.Loot.order)
		assert.are.equal(11, args.LowRank.order)
		assert.are.equal(12, args.Merchant.order)
		assert.are.equal(13, args.MouseCircle.order)
		assert.are.equal(14, args.PetTraining.order)
		assert.are.equal(15, args.Professions.order)
		assert.are.equal(16, args.Quests.order)
		assert.are.equal(17, args.RangeText.order)
		assert.are.equal(18, args.Social.order)
		assert.are.equal(19, args.SpellHistory.order)
		assert.are.equal(20, args.Warnings.order)
		assert.are.equal(21, args.Windows.order)
		assert.are.equal(22, args.XPBar.order)
	end)

	it("orders LayerHop 23rd when present", function()
		modules.LayerHop = true
		local options = Enhance:GetOptions()
		assert.are.equal(23, options.args.LayerHop.order)
	end)
end)
