local addonName, ns = ...

local WindowsLogic = {}
ns.WindowsLogic = WindowsLogic

WindowsLogic.WINDOWS = {
	"CharacterFrame",
	"SpellBookFrame",
	"QuestLogFrame",
	"FriendsFrame",
	"GossipFrame",
	"QuestFrame",
	"MerchantFrame",
	"MailFrame",
	"OpenMailFrame",
	"BankFrame",
	"TradeFrame",
	"TaxiFrame",
	"PetStableFrame",
	"DressUpFrame",
	"ItemTextFrame",
	"TabardFrame",
	"GuildRegistrarFrame",
	"PetitionFrame",
	"LootFrame",
	"ClassTrainerFrame",
	"TradeSkillFrame",
	"CraftFrame",
	"PlayerTalentFrame",
	"TalentFrame",
	"InspectFrame",
	"AuctionFrame",
	"AuctionHouseFrame",
}

WindowsLogic.UNIT_FRAMES = {
	"PlayerFrame",
	"TargetFrame",
	"TargetFrameToT",
	"FocusFrame",
	"PartyMemberFrame1",
	"PartyMemberFrame2",
	"PartyMemberFrame3",
	"PartyMemberFrame4",
}

function WindowsLogic.ClampScale(v)
	v = tonumber(v) or 1
	if v < 0.5 then
		return 0.5
	end
	if v > 1.5 then
		return 1.5
	end
	return v
end

function WindowsLogic.DragScale(startScale, startY, curY, pxPerStep)
	local step = math.max(1, tonumber(pxPerStep) or 1)
	local base = tonumber(startScale) or 1
	local y0 = tonumber(startY) or 0
	local y1 = tonumber(curY) or y0
	return WindowsLogic.ClampScale(base + (y1 - y0) / step)
end

function WindowsLogic.AmmoText(n)
	if n == nil then
		return ""
	end
	n = math.max(0, math.floor(tonumber(n) or 0))
	if n >= 10000 then
		return tostring(math.floor(n / 1000)) .. "k"
	end
	return tostring(n)
end
