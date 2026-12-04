describe("InterfaceLogic", function()
	local ns

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/InterfaceLogic.lua"))("MerrinxUI", ns)
	end)

	it("stores and restores remembered values once", function()
		local s = {}
		ns.InterfaceLogic.Remember(s, "x", "1")
		ns.InterfaceLogic.Remember(s, "x", "2")
		assert.are.equal("1", ns.InterfaceLogic.Restore(s, "x"))
		assert.is_nil(ns.InterfaceLogic.Restore(s, "x"))
	end)

	it("keeps matching error strings", function()
		assert.is_true(ns.InterfaceLogic.KeepError("Inventory is full.", { ["Inventory is full."] = true }))
	end)

	it("matches appearance lines against both constants", function()
		assert.is_true(ns.InterfaceLogic.IsAppearanceLine("A", "A", "B"))
		assert.is_true(ns.InterfaceLogic.IsAppearanceLine("B", "A", "B"))
		assert.is_false(ns.InterfaceLogic.IsAppearanceLine("C", "A", "B"))
	end)

	it("classifies node kinds from cursor id or texture name", function()
		assert.are.equal("herb", ns.InterfaceLogic.NodeKind(101, { [101] = "herb" }))
		assert.are.equal("ore", ns.InterfaceLogic.NodeKind("Interface\\Cursor\\Mine", {}))
		assert.is_nil(ns.InterfaceLogic.NodeKind("Interface\\Icons\\INV_Misc_QuestionMark", {}))
	end)

	it("defines tooltip anchors", function()
		assert.are.same({ "off", "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }, ns.InterfaceLogic.TIP_ANCHORS)
	end)

	it("defines node cvar defaults", function()
		assert.are.same({
			SoftTargetInteract = 3,
			SoftTargetIconGameObject = 1,
			SoftTargetNameplateInteract = 1,
			SoftTargetInteractRange = 15,
			SoftTargetInteractArc = 2,
			SoftTargetInteractOnlyInRange = 0,
		}, ns.InterfaceLogic.NODE_CVARS)
	end)
end)
