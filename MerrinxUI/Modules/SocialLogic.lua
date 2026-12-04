local addonName, ns = ...

local SocialLogic = {}
ns.SocialLogic = SocialLogic

local L = SocialLogic

local function trim(text)
	if type(text) ~= "string" then
		return ""
	end
	return text:match("^%s*(.-)%s*$")
end

function L.Allowed(mode, isFriend, isGuild)
	if mode == "all" then
		return true
	end
	if mode == "friends" then
		return isFriend == true
	end
	if mode == "guild" then
		return isGuild == true
	end
	if mode == "friendsguild" then
		return isFriend == true or isGuild == true
	end
	return false
end

function L.KeywordMatch(msg, keyword)
	local trimmedKeyword = trim(keyword):lower()
	if trimmedKeyword == "" then
		return false
	end
	return trim(msg):lower() == trimmedKeyword
end

function L.CanInvite(inGroup, isLeader, isAssistant)
	if inGroup ~= true then
		return true
	end
	return isLeader == true or isAssistant == true
end

function L.ThanksEligible(e)
	if type(e) ~= "table" then
		return false
	end
	if type(e.duration) ~= "number" or e.duration < 120 then
		return false
	end
	if type(e.appliedAgo) ~= "number" or e.appliedAgo > 3 then
		return false
	end
	if e.casterIsPlayer ~= true or e.inGroup == true or e.isMe == true or e.inCombat == true then
		return false
	end
	if type(e.sinceLoading) ~= "number" or e.sinceLoading < 6 then
		return false
	end
	if type(e.now) ~= "number" or type(e.lastSent) ~= "number" or e.now - e.lastSent < 3 then
		return false
	end
	if e.lastByCaster ~= nil and (type(e.lastByCaster) ~= "number" or e.now - e.lastByCaster < 300) then
		return false
	end
	return true
end

function L.PushLog(log, entry, cap)
	cap = tonumber(cap) or 8
	table.insert(log, 1, entry)
	while #log > cap do
		table.remove(log)
	end
end
