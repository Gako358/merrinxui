describe("WindowsLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/WindowsLogic.lua"))("MerrinxUI", ns)
		L = ns.WindowsLogic
	end)

	it("AmmoText formats ammo counts", function()
		assert.are.equal("950", L.AmmoText(950))
		assert.are.equal("1500", L.AmmoText(1500))
		assert.are.equal("12k", L.AmmoText(12345))
		assert.are.equal("", L.AmmoText(nil))
	end)

	it("ClampScale keeps values in range", function()
		assert.are.equal(1.5, L.ClampScale(2))
		assert.are.equal(0.5, L.ClampScale(0.1))
		assert.are.equal(1.2, L.ClampScale(1.2))
	end)

	it("DragScale changes scale from vertical movement", function()
		assert.are.equal(1.1, L.DragScale(1, 100, 140, 400))
		assert.are.equal(0.5, L.DragScale(1, 100, -500, 400))
		assert.are.equal(1.5, L.DragScale(1, 100, 900, 400))
	end)

	it("WINDOWS contains expected movable frame names", function()
		assert.are.equal(27, #L.WINDOWS)
		assert.are.equal("CharacterFrame", L.WINDOWS[1])
		assert.are.equal("AuctionHouseFrame", L.WINDOWS[#L.WINDOWS])
	end)

	it("UNIT_FRAMES matches Blizzard unit frame list", function()
		assert.are.same({
			"PlayerFrame",
			"TargetFrame",
			"TargetFrameToT",
			"FocusFrame",
			"PartyMemberFrame1",
			"PartyMemberFrame2",
			"PartyMemberFrame3",
			"PartyMemberFrame4",
		}, L.UNIT_FRAMES)
	end)
end)
