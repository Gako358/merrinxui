local addonName, ns = ...

local InterfaceLogic = {}
ns.InterfaceLogic = InterfaceLogic

InterfaceLogic.KEPT_ERRORS = {
	"ERR_INV_FULL",
	"ERR_BAG_FULL",
	"ERR_LOOT_NO_SPACE",
	"ERR_QUEST_LOG_FULL",
	"ERR_ITEM_MAX_COUNT",
	"ERR_NOT_ENOUGH_MONEY",
}

function InterfaceLogic.KeepError(message, keptStrings)
	return type(message) == "string" and type(keptStrings) == "table" and keptStrings[message] == true
end

function InterfaceLogic.IsAppearanceLine(text, a, b)
	return type(text) == "string" and (text == a or text == b)
end

function InterfaceLogic.Remember(saved, name, current)
	if type(saved) ~= "table" or type(name) ~= "string" then
		return
	end
	if saved[name] == nil then
		saved[name] = current
	end
end

function InterfaceLogic.Restore(saved, name)
	if type(saved) ~= "table" or type(name) ~= "string" then
		return nil
	end
	local value = saved[name]
	saved[name] = nil
	return value
end

InterfaceLogic.TIP_ANCHORS = { "off", "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }

InterfaceLogic.NODE_CVARS = {
	SoftTargetInteract = 3,
	SoftTargetIconGameObject = 1,
	SoftTargetNameplateInteract = 1,
	SoftTargetInteractRange = 15,
	SoftTargetInteractArc = 2,
	SoftTargetInteractOnlyInRange = 0,
}

function InterfaceLogic.NodeKind(textureFile, cursorIDs)
	if type(cursorIDs) == "table" and type(textureFile) == "number" and cursorIDs[textureFile] then
		return cursorIDs[textureFile]
	end
	if type(textureFile) ~= "string" then
		return nil
	end
	local name = textureFile:lower()
	if name:find("gatherherbs", 1, true) or name:find("gather", 1, true) then
		return "herb"
	end
	if name:find("mine", 1, true) then
		return "ore"
	end
	return nil
end
