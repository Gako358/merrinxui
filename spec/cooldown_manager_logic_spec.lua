describe("CooldownManagerLogic", function()
	local ns
	local L

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/CooldownManagerLogic.lua"))("MerrinxUI", ns)
		L = ns.CooldownManagerLogic
	end)

	describe("layout", function()
		it("matches icon offsets, sizes, anchor and flow config examples", function()
			local b = {
				iconSize = 36,
				spacing = 2,
				perRow = 4,
				orientation = "HORIZONTAL",
				growX = "RIGHT",
				growY = "DOWN",
				maxIcons = 8,
			}

			assert.are.same({ 0, 0 }, { L.IconOffset(1, b) })
			assert.are.same({ 38, 0 }, { L.IconOffset(2, b) })
			assert.are.same({ 114, 0 }, { L.IconOffset(4, b) })
			assert.are.same({ 0, -38 }, { L.IconOffset(5, b) })
			assert.are.same({ 38, -38 }, { L.IconOffset(6, b) })

			b.growX = "LEFT"
			assert.are.same({ -38, 0 }, { L.IconOffset(2, b) })
			b.growX = "RIGHT"
			b.growY = "UP"
			assert.are.same({ 0, 38 }, { L.IconOffset(5, b) })

			b.orientation = "VERTICAL"
			b.perRow = 3
			b.growY = "DOWN"
			assert.are.same({ 0, -38 }, { L.IconOffset(2, b) })
			assert.are.same({ 38, 0 }, { L.IconOffset(4, b) })

			b.orientation = "HORIZONTAL"
			b.perRow = 4
			assert.are.same({ 150, 74 }, { L.BarSize(5, b) })
			assert.are.same({ 112, 36 }, { L.BarSize(3, b) })
			assert.are.same({ 36, 36 }, { L.BarSize(0, b) })
			assert.are.same({ 150, 36 }, { L.BarSize(4, b) })

			b.orientation = "VERTICAL"
			b.perRow = 3
			assert.are.same({ 74, 112 }, { L.BarSize(4, b) })

			assert.are.equal("TOPLEFT", L.AnchorPoint("RIGHT", "DOWN"))
			assert.are.equal("TOPRIGHT", L.AnchorPoint("LEFT", "DOWN"))
			assert.are.equal("BOTTOMLEFT", L.AnchorPoint("RIGHT", "UP"))
			assert.are.equal("BOTTOMRIGHT", L.AnchorPoint("LEFT", "UP"))

			local flow = L.FlowConfig({
				iconSize = 36,
				spacing = 2,
				perRow = 4,
				orientation = "HORIZONTAL",
				growX = "RIGHT",
				growY = "DOWN",
				maxIcons = 8,
			})
			assert.are.equal(150, flow.lineSize)
			assert.are.equal("TOPLEFT", flow.anchorPoint)
		end)
	end)

	describe("entries and keys", function()
		it("builds keys and deduplicates entries", function()
			assert.are.equal("spell:fire blast", L.EntryKey({ type = "spell", id = 2136, name = "Fire Blast" }))
			assert.are.equal("spell:#2136", L.EntryKey({ type = "spell", id = 2136 }))
			assert.are.equal("spell:fire blast", L.EntryKey({ type = "spell", name = "  Fire Blast " }))
			assert.are.equal("item:13446", L.EntryKey({ type = "item", id = 13446 }))
			assert.are.equal("slot:13", L.EntryKey({ type = "slot", slot = 13 }))
			assert.are.equal(
				"buff:arcane intellect",
				L.EntryKey({ type = "buff", id = 1459, name = "Arcane Intellect" })
			)
			assert.are.equal("timer:#12345", L.EntryKey({ type = "timer", id = 12345, duration = 15 }))
			assert.are.equal(
				"timer:power word: shield",
				L.EntryKey({ type = "timer", name = "Power Word: Shield", duration = 30 })
			)
			assert.is_nil(L.EntryKey({ type = "spell" }))

			local list = {}
			assert.are.equal(1, L.AddEntry(list, { type = "spell", name = "Fire Blast" }))
			assert.are.same(
				{ nil, "duplicate" },
				{ L.AddEntry(list, { type = "spell", id = 2136, name = "fire blast" }) }
			)
			assert.are.same({ nil, "invalid" }, { L.AddEntry(list, { type = "slot", slot = 16 }) })
			assert.are.same({ false, "wrong kind" }, { L.ValidEntry({ type = "item", id = 5 }, "buff") })
			assert.are.same(
				{ false, "wrong kind" },
				{ L.ValidEntry({ type = "timer", id = 7, duration = 10 }, "buff") }
			)
			assert.are.same(
				{ false, "invalid" },
				{ L.ValidEntry({ type = "timer", id = 1, duration = 0 / 0 }, "timer") }
			)
		end)

		it("keeps sound on buff and timer entries, drops it elsewhere", function()
			local list = {}
			assert.are.equal(1, L.AddEntry(list, { type = "buff", id = 1, name = "X", sound = "Ding", junk = 1 }))
			assert.are.same({ type = "buff", id = 1, name = "X", sound = "Ding" }, list[1])

			local list2 = {}
			L.AddEntry(list2, { type = "buff", id = 2, name = "Y", sound = "None" })
			assert.is_nil(list2[1].sound)

			local list3 = {}
			L.AddEntry(list3, { type = "buff", id = 3, name = "Z", sound = "" })
			assert.is_nil(list3[1].sound)

			local list4 = {}
			L.AddEntry(list4, { type = "spell", id = 4, name = "W", sound = "Ding" })
			assert.is_nil(list4[1].sound)

			local list5 = {}
			assert.are.equal(
				1,
				L.AddEntry(list5, { type = "timer", id = 5, name = "V", duration = 20, sound = "Ding" })
			)
			assert.are.same({ type = "timer", id = 5, name = "V", duration = 20, sound = "Ding" }, list5[1])
		end)

		it("keeps warnMissing on buff entries only when explicitly true", function()
			local list = {}
			L.AddEntry(list, { type = "buff", id = 1, name = "A", warnMissing = true })
			assert.is_true(list[1].warnMissing)

			local list2 = {}
			L.AddEntry(list2, { type = "buff", id = 2, name = "B", warnMissing = "yes" })
			assert.is_nil(list2[1].warnMissing)

			local list3 = {}
			L.AddEntry(list3, { type = "spell", id = 3, name = "C", warnMissing = true })
			assert.is_nil(list3[1].warnMissing)
		end)

		it("moves and removes entries as documented", function()
			local list = {
				{ type = "spell", name = "a" },
				{ type = "spell", name = "b" },
				{ type = "spell", name = "c" },
			}
			assert.are.equal(1, L.MoveEntry(list, "spell:b", -1))
			assert.are.same({ "spell:b", "spell:a", "spell:c" }, {
				L.EntryKey(list[1]),
				L.EntryKey(list[2]),
				L.EntryKey(list[3]),
			})
			assert.are.equal(1, L.MoveEntry(list, "spell:b", -1))
			assert.are.equal(3, L.MoveEntry(list, "spell:c", 5))
			assert.is_nil(L.MoveEntry(list, "spell:x", 1))
			assert.is_false(L.RemoveEntry(list, "spell:x"))
		end)
	end)

	describe("token parsing", function()
		it("parses cooldown tokens", function()
			assert.are.same({ type = "spell", id = 2136 }, L.ParseToken("2136", "cooldown"))
			assert.are.same({ type = "spell", name = "Fire Blast" }, L.ParseToken(" Fire Blast ", "cooldown"))
			assert.are.same({ type = "spell", id = 2136 }, L.ParseToken("spell:2136", "cooldown"))
			assert.are.same({ type = "item", id = 13446 }, L.ParseToken("item:13446", "cooldown"))
			assert.are.same({ type = "item", id = 13446 }, L.ParseToken("I:13446", "cooldown"))
			assert.are.same(
				{ type = "item", name = "Major Healing Potion" },
				L.ParseToken("ITEM: Major Healing Potion", "cooldown")
			)
			assert.are.same({ type = "slot", slot = 13 }, L.ParseToken("trinket1", "cooldown"))
			assert.are.same({ type = "slot", slot = 13 }, L.ParseToken("Trinket 1", "cooldown"))
			assert.are.same({ type = "slot", slot = 13 }, L.ParseToken("slot:13", "cooldown"))
			assert.are.same({ type = "slot", slot = 14 }, L.ParseToken("trinket2", "cooldown"))
			assert.are.same({ nil, "slot must be 13 or 14" }, { L.ParseToken("slot:16", "cooldown") })
			assert.are.same({ nil, "empty" }, { L.ParseToken("", "cooldown") })
			assert.are.same({ nil, "invalid ID" }, { L.ParseToken("0", "cooldown") })
			assert.are.same(
				{ nil, "cooldown bars track spells, items and trinkets" },
				{ L.ParseToken("buff:1459", "cooldown") }
			)
		end)

		it("parses buff tokens and list parsing errors", function()
			assert.are.same({ type = "buff", id = 1459 }, L.ParseToken("1459", "buff"))
			assert.are.same({ type = "buff", id = 1459 }, L.ParseToken("buff:1459", "buff"))
			assert.are.same({ type = "buff", id = 1459 }, L.ParseToken("spell:1459", "buff"))
			assert.are.same(
				{ type = "buff", name = "Power Word: Fortitude" },
				L.ParseToken("Power Word: Fortitude", "buff")
			)
			assert.are.same({ nil, "buff bars track spell IDs or names" }, { L.ParseToken("item:5", "buff") })
			assert.are.same({ nil, "buff bars track spell IDs or names" }, { L.ParseToken("trinket1", "buff") })

			local entries, errors = L.ParseTokens("2136, ,item:0, Frost Nova", "cooldown")
			assert.are.same({ { type = "spell", id = 2136 }, { type = "spell", name = "Frost Nova" } }, entries)
			assert.are.same({ { token = "item:0", message = "invalid ID" } }, errors)
		end)

		it("parses timer tokens", function()
			assert.are.same({ type = "timer", id = 12345, duration = 15 }, L.ParseToken("12345 15", "timer"))
			assert.are.same(
				{ type = "timer", name = "Power Word: Shield", duration = 30 },
				L.ParseToken("Power Word: Shield=30", "timer")
			)
			assert.are.equal(12.5, L.ParseToken("Renew 12.5", "timer").duration)
			assert.are.same({ type = "timer", id = 12345, duration = 15 }, L.ParseToken("spell:12345 15", "timer"))
			assert.are.same(
				{ nil, "timer needs a duration, e.g. 12345 15 or Name=15" },
				{ L.ParseToken("12345", "timer") }
			)
			assert.are.same({ nil, "duration must be 1-3600 seconds" }, { L.ParseToken("12345 0", "timer") })
			assert.are.same({ nil, "duration must be 1-3600 seconds" }, { L.ParseToken("12345 4000", "timer") })
			assert.are.same({ nil, "invalid ID" }, { L.ParseToken("0 15", "timer") })

			local entries = L.ParseTokens("12345 15, Renew=10", "timer")
			assert.are.same({
				{ type = "timer", id = 12345, duration = 15 },
				{ type = "timer", name = "Renew", duration = 10 },
			}, entries)
		end)
	end)

	describe("visibility", function()
		it("matches visibility decisions and driver strings", function()
			assert.is_true(L.ShouldShow({ enabled = true, visibility = "always" }, false, false))
			assert.is_false(L.ShouldShow({ enabled = true, visibility = "combat" }, false, false))
			assert.is_true(L.ShouldShow({ enabled = true, visibility = "combat" }, true, false))
			assert.is_false(L.ShouldShow({ enabled = true, visibility = "noCombat" }, true, false))
			assert.is_false(L.ShouldShow({ enabled = false, visibility = "always" }, false, true))
			assert.is_true(L.ShouldShow({ enabled = true, visibility = "combat" }, false, true))

			assert.are.equal("hide", L.VisibilityDriver({ enabled = false, visibility = "always" }, false))
			assert.are.equal("show", L.VisibilityDriver({ enabled = true, visibility = "always" }, true))
			assert.are.equal("show", L.VisibilityDriver({ enabled = true, visibility = "always" }, false))
			assert.are.equal(
				"[combat] show; hide",
				L.VisibilityDriver({ enabled = true, visibility = "combat" }, false)
			)
			assert.are.equal(
				"[combat] hide; show",
				L.VisibilityDriver({ enabled = true, visibility = "noCombat" }, false)
			)

			assert.are.equal("HELPFUL|PLAYER", L.BuffFilter({ onlyMine = true }))
			assert.are.equal("HELPFUL", L.BuffFilter({ onlyMine = false }))

			assert.is_true(L.ShouldShow({ enabled = true, visibility = "onCooldown" }, false, false))
			assert.is_true(L.ShouldShow({ enabled = true, visibility = "onCooldown" }, true, false))
			assert.are.equal("show", L.VisibilityDriver({ enabled = true, visibility = "onCooldown" }, false))
		end)

		it("exposes onCooldown only for cooldown-kind bars", function()
			local cooldownValues = L.VisibilityValues("cooldown")
			assert.are.equal("On cooldown", cooldownValues.onCooldown)
			assert.are.equal("Always", cooldownValues.always)
			assert.are.equal("In combat", cooldownValues.combat)
			assert.are.equal("Out of combat", cooldownValues.noCombat)

			for _, kind in ipairs({ "buff", "timer" }) do
				local values = L.VisibilityValues(kind)
				assert.is_nil(values.onCooldown)
				assert.are.equal("Always", values.always)
			end

			local noneValues = L.VisibilityValues(nil)
			assert.is_nil(noneValues.onCooldown)
			assert.are.equal("Always", noneValues.always)
		end)

		it("hides on-cooldown bars only when ready, locked and of cooldown kind", function()
			assert.is_true(L.HidesWhenReady({ kind = "cooldown", visibility = "onCooldown" }, false))
			assert.is_false(L.HidesWhenReady({ kind = "cooldown", visibility = "onCooldown" }, true))
			assert.is_false(L.HidesWhenReady({ kind = "cooldown", visibility = "always" }, false))
			assert.is_false(L.HidesWhenReady({ kind = "buff", visibility = "onCooldown" }, false))
			assert.is_false(L.HidesWhenReady(nil, false))
		end)

		it("maps cooldown/item states to icon alpha", function()
			assert.are.equal(0, L.ItemCooldownAlpha("ready"))
			assert.are.equal(0, L.ItemCooldownAlpha("gcd"))
			assert.are.equal(1, L.ItemCooldownAlpha("cooling"))
			assert.are.equal(1, L.ItemCooldownAlpha("unknown"))
		end)
	end)

	describe("rangeTint", function()
		it("is whitelisted and defaults true on every bar shape", function()
			assert.is_true(L.BAR_FIELDS.rangeTint)
			assert.is_true(L.SanitizeBar("cooldowns", {}).rangeTint)
			assert.is_true(L.DefaultBar("cooldown", "X", 1).rangeTint)
		end)

		it("preserves an explicit false and resets a non-boolean to true", function()
			assert.is_false(L.SanitizeBar("cooldowns", { rangeTint = false }).rangeTint)
			assert.is_true(L.SanitizeBar("cooldowns", { rangeTint = "x" }).rangeTint)
		end)
	end)

	describe("RangeState", function()
		local secret = setmetatable({}, {
			__lt = function()
				error("compared a secret value")
			end,
			__le = function()
				error("compared a secret value")
			end,
			__eq = function()
				error("compared a secret value")
			end,
			__add = function()
				error("did arithmetic on a secret value")
			end,
			__concat = function()
				error("concatenated a secret value")
			end,
		})
		local isSecret = function(v)
			return v == secret
		end

		it("prefers mouseover whenever it is not nil, and matches the state table", function()
			assert.are.same({ "none", nil }, { L.RangeState(nil, nil) })
			assert.are.same({ "out", false }, { L.RangeState(nil, false) })
			assert.are.same({ "in", true }, { L.RangeState(nil, true) })
			assert.are.same({ "in", true }, { L.RangeState(true, false) })
			assert.are.same({ "out", false }, { L.RangeState(false, true) })
		end)

		it("returns the secret state without comparing, adding or concatenating the value", function()
			local state, value = L.RangeState(secret, false, isSecret)
			assert.are.equal("secret", state)
			assert.is_true(rawequal(value, secret))

			state, value = L.RangeState(nil, secret, isSecret)
			assert.are.equal("secret", state)
			assert.is_true(rawequal(value, secret))
		end)
	end)

	describe("enchants", function()
		it("handles slot shown/labels and filter parsing", function()
			local S = {}
			local isSecret = function(v)
				return v == S
			end

			assert.is_false(L.EnchantSlotShown({ enabled = false, filters = {} }, { enchantID = 2628 }))
			assert.is_true(L.EnchantSlotShown({ enabled = true, filters = {} }, nil))
			assert.is_true(L.EnchantSlotShown({ enabled = true, filters = {} }, { enchantID = 7 }))

			local F = { enabled = true, filters = { { id = 2628, label = "Wizard Oil" } } }
			assert.is_true(L.EnchantSlotShown(F, { enchantID = 2628 }))
			assert.is_false(L.EnchantSlotShown(F, { enchantID = 7 }))
			assert.is_false(L.EnchantSlotShown(F, nil))
			assert.is_nil(L.EnchantSlotShown(F, { enchantID = S }, isSecret))

			assert.are.equal("Wizard Oil", L.EnchantLabel(F, 2628))
			assert.are.equal("", L.EnchantLabel(F, 7))
			assert.are.equal("", L.EnchantLabel(F, nil))
			assert.are.equal("", L.EnchantLabel(F, S, isSecret))

			assert.are.same({ id = 2628, label = "" }, L.ParseEnchantFilter("2628"))
			assert.are.equal("Brilliant Wizard Oil", L.ParseEnchantFilter("2628=Brilliant Wizard Oil").label)
			assert.are.equal("Oil", L.ParseEnchantFilter("2628 : Oil").label)
			assert.are.same({ nil, "enchant ID must be a number" }, { L.ParseEnchantFilter("abc") })
			assert.are.same({ nil, "enchant ID must be a number" }, { L.ParseEnchantFilter("0") })

			assert.are.same({ nil, "duplicate" }, { L.AddEnchantFilter(F.filters, { id = 2628, label = "x" }) })
		end)

		it("creates class enchant defaults", function()
			local profile = {}
			local state = L.EnsureClass(profile, "MAGE")
			local buffs = L.EnchantConfig(state, "buffs")
			assert.is_true(buffs.mainHand.enabled)
			assert.is_false(buffs.ranged.enabled)

			local custom = L.EnchantConfig(state, "custom1")
			assert.is_false(custom.mainHand.enabled)

			assert.are.same({}, state.dismissedProcs)
		end)
	end)

	describe("rank families", function()
		it("collects ids and builds families", function()
			local nameOf = function(id)
				if id == 1459 or id == 1460 or id == 10157 then
					return "Arcane Intellect"
				elseif id == 23028 then
					return "Arcane Brilliance"
				end
				return nil
			end

			local ids = L.CollectIds({
				MAGE = {
					spellsByLevel = { [1] = { { id = 1459 } }, [14] = { { id = 1460, requiredIds = { 1459 } } } },
				},
			}, { MAGE = { { lines = { { 10157 }, { 23028 } } } } }, { MAGE = { 999, 1460 } })
			assert.are.same({ 999, 1459, 1460, 10157, 23028 }, ids)

			local idsWithExtra = L.CollectIds({
				MAGE = {
					spellsByLevel = { [1] = { { id = 1459 } }, [14] = { { id = 1460, requiredIds = { 1459 } } } },
				},
			}, { MAGE = { { lines = { { 10157 }, { 23028 } } } } }, { MAGE = { 999, 1460 } }, { 1248808 })
			assert.are.same({ 999, 1459, 1460, 10157, 23028, 1248808 }, idsWithExtra)

			local fam = L.BuildFamilies(ids, nameOf)
			assert.are.same({ 1459, 1460, 10157 }, fam.byName["arcane intellect"])
			assert.are.same({ 23028 }, fam.byName["arcane brilliance"])
			assert.are.equal("arcane intellect", fam.nameById[1460])
			assert.is_nil(fam.nameById[999])
			assert.are.equal(2, fam.count)

			local set, unresolved, count = L.BuffSpellIds({
				{ type = "buff", id = 1460, name = "Arcane Intellect" },
				{ type = "buff", name = "Arcane Brilliance" },
				{ type = "buff", name = "Mystery" },
				{ type = "buff", id = 17538, name = "Elixir of the Mongoose" },
			}, fam)
			assert.is_true(set[1459])
			assert.is_true(set[1460])
			assert.is_true(set[10157])
			assert.is_true(set[23028])
			assert.is_true(set[17538])
			assert.are.same({ "buff:mystery" }, unresolved)
			assert.are.equal(5, count)
		end)
	end)

	describe("missing buffs", function()
		local families = L.BuildFamilies({ 19740, 19834 }, function()
			return "Blessing of Might"
		end)

		it("resolves an entry to its family spell ids", function()
			assert.are.same({ 19740, 19834 }, L.EntrySpellIds({ type = "buff", name = "Blessing of Might" }, families))
			assert.are.same({ 999 }, L.EntrySpellIds({ type = "buff", id = 999 }, families))
			assert.are.same({}, L.EntrySpellIds({ type = "spell", id = 1 }, families))
		end)

		it("collects entries missing from the player's auras", function()
			local e1 = { type = "buff", name = "Blessing of Might", warnMissing = true }
			local e2 = { type = "buff", id = 42, warnMissing = false }
			local e3 = { type = "buff", name = "Unresolved Mystery", warnMissing = true }
			local entries = { e1, e2, e3 }

			local calls = {}
			local missing = L.MissingEntries(entries, families, function(ids)
				table.insert(calls, ids)
				return false
			end)
			assert.are.same({ { entry = e1, spellID = 19740 } }, missing)
			assert.are.same({ { 19740, 19834 } }, calls)

			assert.are.same(
				{},
				L.MissingEntries(entries, families, function()
					return true
				end)
			)

			assert.is_nil(L.MissingEntries(entries, families, function()
				return nil
			end))
		end)
	end)

	describe("seeding, states and bars", function()
		it("splits seed entries and handles seeded state", function()
			local nameOf = function(id)
				if id == 2136 then
					return "Fire Blast"
				elseif id == 12472 then
					return "Cold Snap"
				end
				return nil
			end
			local base = function(id)
				if id == 2136 then
					return 8000
				elseif id == 12472 then
					return 600000
				end
				return nil
			end

			local cooldowns, utility = L.SeedEntries({ 2136, 12472, 99999 }, nameOf, base)
			assert.are.same({ { type = "spell", id = 2136, name = "Fire Blast" } }, cooldowns)
			assert.are.same({ { type = "spell", id = 12472, name = "Cold Snap" } }, utility)

			local nilBaseCd, nilBaseUtil = L.SeedEntries({ 1459 }, function()
				return "Arcane Intellect"
			end, base)
			assert.are.same({ { type = "spell", id = 1459, name = "Arcane Intellect" } }, nilBaseCd)
			assert.are.same({}, nilBaseUtil)

			local state = { lists = {}, enchants = {} }
			assert.are.equal(4, L.Seed(state, { 2136, 12472 }, nameOf, base))
			assert.are.equal(0, L.Seed(state, { 2136, 12472 }, nameOf, base))
			assert.is_true(L.RemoveEntry(state.lists.cooldowns, "spell:fire blast"))
			assert.are.equal(1, L.Seed(state, { 2136, 12472 }, nameOf, base, true))
		end)

		it("evaluates cooldown/item states and counts", function()
			local S = {}
			local isSecret = function(v)
				return v == S
			end

			assert.are.equal("unknown", L.CooldownState(nil))
			assert.are.equal("ready", L.CooldownState({ isActive = false }))
			assert.are.equal("gcd", L.CooldownState({ isActive = true, isOnGCD = true }))
			assert.are.equal("cooling", L.CooldownState({ isActive = true, isOnGCD = false }))
			assert.are.equal("unknown", L.CooldownState({ isActive = S }, isSecret))

			assert.are.equal("ready", L.ItemCooldownState(0, 0, true))
			assert.are.equal("cooling", L.ItemCooldownState(100, 120, true))
			assert.are.equal("gcd", L.ItemCooldownState(100, 1, true))
			assert.are.equal("cooling", L.ItemCooldownState(100, 120, false))
			assert.are.equal("unknown", L.ItemCooldownState(S, 120, true, isSecret))
			assert.are.equal("unknown", L.ItemCooldownState(nil, nil, nil))

			assert.are.equal("", L.CountText(nil))
			assert.are.equal("0", L.CountText(0))
			assert.are.equal("", L.CountText(1))
			assert.are.equal("5", L.CountText(5))
			assert.are.equal("", L.CountText(S, isSecret))
		end)

		it("handles bar keys, add/remove and sanitizing", function()
			assert.are.equal("custom1", L.NextCustomKey({ cooldowns = {}, utility = {}, buffs = {} }))
			assert.are.equal("custom2", L.NextCustomKey({ custom1 = {}, custom3 = {} }))
			assert.is_nil(L.NextCustomKey({ custom1 = {}, custom2 = {}, custom3 = {}, custom4 = {}, custom5 = {} }))

			assert.are.same(
				{ "cooldowns", "utility", "buffs", "custom1", "custom3" },
				L.BarKeys({ buffs = {}, custom3 = {}, cooldowns = {}, custom1 = {}, utility = {} })
			)
			assert.are.same(
				{ "cooldowns", "utility", "buffs", "customBuffs", "custom1" },
				L.BarKeys({
					buffs = {},
					cooldowns = {},
					utility = {},
					customBuffs = {},
					custom1 = {},
				})
			)

			local p = {
				bars = { cooldowns = {}, utility = {}, buffs = {} },
				classes = { MAGE = { lists = {}, enchants = {} } },
			}
			assert.are.equal("custom1", L.AddBar(p, "buff", "  "))
			assert.are.equal("Bar 1", p.bars.custom1.name)
			assert.are.same({ false, "fixed" }, { L.RemoveBar(p, "cooldowns") })
			assert.is_true(L.RemoveBar(p, "custom1"))
			assert.is_nil(p.classes.MAGE.lists.custom1)

			assert.are.same({ nil, "kind" }, { L.AddBar(p, "timer") })

			local fixed = L.SanitizeBar("cooldowns", {
				kind = "buff",
				iconSize = 500,
				spacing = -3,
				perRow = 0,
				visibility = "x",
				orientation = "DIAGONAL",
			})
			assert.are.equal("cooldown", fixed.kind)
			assert.are.equal(64, fixed.iconSize)
			assert.are.equal(0, fixed.spacing)
			assert.are.equal(1, fixed.perRow)
			assert.are.equal("always", fixed.visibility)
			assert.are.equal("HORIZONTAL", fixed.orientation)
			assert.are.equal(true, fixed.enabled)

			assert.is_nil(L.SanitizeBar("custom2", { kind = "nope" }))
			assert.are.equal(37, L.SanitizeBar("custom2", { kind = "cooldown", iconSize = 36.6 }).iconSize)
		end)

		it("coerces onCooldown to always on buff/timer-kind bars and keeps it on cooldown-kind bars", function()
			assert.are.equal("always", L.SanitizeBar("buffs", { visibility = "onCooldown" }).visibility)
			assert.are.equal("always", L.SanitizeBar("customBuffs", { visibility = "onCooldown" }).visibility)
			assert.are.equal(
				"always",
				L.SanitizeBar("custom1", { kind = "buff", visibility = "onCooldown" }).visibility
			)
			assert.are.equal("onCooldown", L.SanitizeBar("cooldowns", { visibility = "onCooldown" }).visibility)
			assert.are.equal(
				"onCooldown",
				L.SanitizeBar("custom2", { kind = "cooldown", visibility = "onCooldown" }).visibility
			)
		end)

		it("keeps relativePoint only when exactly CENTER", function()
			local fixedKey = "cooldowns"

			local kept =
				L.SanitizeBar(fixedKey, { position = { point = "TOPRIGHT", relativePoint = "CENTER", x = 1, y = 2 } })
			assert.are.same({ point = "TOPRIGHT", x = 1, y = 2, relativePoint = "CENTER" }, kept.position)

			local bogus =
				L.SanitizeBar(fixedKey, { position = { point = "TOPRIGHT", relativePoint = "BOGUS", x = 1, y = 2 } })
			assert.is_nil(bogus.position.relativePoint)

			local legacy = L.SanitizeBar(fixedKey, { position = { point = "CENTER", x = 0, y = -200 } })
			assert.are.same({ point = "CENTER", x = 0, y = -200 }, legacy.position)

			local originalPosition = L.DEFAULT_BARS[fixedKey].position
			L.DEFAULT_BARS[fixedKey].position = { point = "TOPRIGHT", relativePoint = "CENTER", x = 5, y = 6 }
			local copied = L.SanitizeBar(fixedKey, "not a table")
			L.DEFAULT_BARS[fixedKey].position = originalPosition
			assert.are.equal("CENTER", copied.position.relativePoint)
		end)

		it("sanitizes profiles without mutating DEFAULT_BARS and labels entries", function()
			local original = L.DEFAULT_BARS.cooldowns.iconSize
			local profile = {
				fontSize = 999,
				bars = L.DEFAULT_BARS,
				classes = {
					MAGE = {
						seeded = true,
						lists = {
							cooldowns = { { type = "spell", id = 2136 }, { type = "slot", slot = 16 } },
							gone = { { type = "spell", id = 1 } },
							buffs = {
								{ type = "buff", id = 7, name = "Watched", warnMissing = true },
							},
							customBuffs = {
								{ type = "timer", id = 5, name = "Renew", duration = 15, sound = "Ding" },
								{ type = "timer", id = 6, name = "NaN", duration = 0 / 0 },
							},
						},
						enchants = {
							buffs = {
								mainHand = {
									enabled = true,
									filters = { { id = 2628, label = "Oil" }, { id = 0, label = "bad" } },
								},
							},
						},
						dismissedProcs = { crusader = true, [1] = true, x = "y" },
					},
				},
			}
			L.SanitizeProfile(profile)
			assert.are.equal(original, L.DEFAULT_BARS.cooldowns.iconSize)
			assert.are.equal(24, profile.fontSize)
			assert.are.same({ { type = "spell", id = 2136 } }, profile.classes.MAGE.lists.cooldowns)
			assert.is_nil(profile.classes.MAGE.lists.gone)
			assert.are.same({ { id = 2628, label = "Oil" } }, profile.classes.MAGE.enchants.buffs.mainHand.filters)
			assert.are.equal("timer", profile.bars.customBuffs.kind)
			assert.are.same(
				{ { type = "timer", id = 5, name = "Renew", duration = 15, sound = "Ding" } },
				profile.classes.MAGE.lists.customBuffs
			)
			assert.are.same({ crusader = true }, profile.classes.MAGE.dismissedProcs)
			assert.is_true(profile.classes.MAGE.lists.buffs[1].warnMissing)

			assert.are.equal("Trinket 2: Earthstrike", L.EntryLabel({ type = "slot", slot = 14 }, "Earthstrike"))
			assert.are.equal("Item 5", L.EntryLabel({ type = "item", id = 5 }, nil))
			assert.are.equal("Spell 7", L.EntryLabel({ type = "spell", id = 7 }, nil))
			assert.are.equal("Renew (15s)", L.EntryLabel({ type = "timer", name = "Renew", duration = 15 }, nil))
			assert.are.equal("Spell 7 (12.5s)", L.EntryLabel({ type = "timer", id = 7, duration = 12.5 }, nil))
		end)
	end)

	describe("entry sounds", function()
		it("sets and clears sound on buff/timer entries only", function()
			local list = {
				{ type = "buff", id = 1, name = "Buffed" },
				{ type = "spell", id = 2, name = "Spelled" },
				{ type = "timer", id = 3, name = "Timed", duration = 10 },
			}

			assert.is_true(L.SetEntrySound(list, "buff:buffed", "Ding"))
			assert.are.equal("Ding", list[1].sound)
			assert.is_true(L.SetEntrySound(list, "buff:buffed", "None"))
			assert.is_nil(list[1].sound)

			assert.is_true(L.SetEntrySound(list, "timer:timed", "Chime"))
			assert.are.equal("Chime", list[3].sound)

			assert.is_false(L.SetEntrySound(list, "spell:spelled", "Ding"))
			assert.is_false(L.SetEntrySound(list, "buff:missing", "Ding"))
		end)

		it("sets and clears warnMissing on buff entries only", function()
			local list = {
				{ type = "buff", id = 1, name = "Buffed" },
				{ type = "spell", id = 2, name = "Spelled" },
				{ type = "timer", id = 3, name = "Timed", duration = 10 },
			}

			assert.is_true(L.SetEntryWarnMissing(list, "buff:buffed", true))
			assert.is_true(list[1].warnMissing)
			assert.is_true(L.SetEntryWarnMissing(list, "buff:buffed", false))
			assert.is_nil(list[1].warnMissing)

			assert.is_false(L.SetEntryWarnMissing(list, "spell:spelled", true))
			assert.is_false(L.SetEntryWarnMissing(list, "timer:timed", true))
			assert.is_false(L.SetEntryWarnMissing(list, "buff:missing", true))
		end)

		it("builds a sound map and resolves added auras", function()
			local families = L.BuildFamilies({ 16870, 16246, 12536 }, function(id)
				if id == 16870 or id == 16246 or id == 12536 then
					return "Clearcasting"
				end
				return nil
			end)

			local lists = {
				{
					entries = { { type = "buff", id = 16870, name = "Clearcasting", sound = "Ding" } },
					onlyMine = true,
				},
			}
			local map = L.SoundMap(lists, families)
			assert.are.equal("Ding", map.bySpell[16870].sound)
			assert.are.equal("Ding", map.bySpell[16246].sound)
			assert.are.equal("Ding", map.bySpell[12536].sound)

			local sounds = L.AddedSounds({
				{ spellId = 16246, fromPlayer = true },
				{ spellId = 16246, fromPlayer = true },
				{ spellId = 12536, fromPlayer = false },
			}, map)
			assert.are.same({ "Ding" }, sounds)

			local byNameMap = L.SoundMap(
				{
					{ entries = { { type = "buff", name = "Rejuvenation", sound = "Chime" } }, onlyMine = false },
				},
				L.BuildFamilies({}, function()
					return nil
				end)
			)
			assert.are.same({ "Chime" }, L.AddedSounds({ { spellId = 99999, name = "Rejuvenation" } }, byNameMap))
		end)
	end)
end)
