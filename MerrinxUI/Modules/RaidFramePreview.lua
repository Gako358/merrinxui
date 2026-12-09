local addonName, ns = ...

local L = ns.RaidFrameLogic

local Preview = {}
ns.RaidFramePreview = Preview

local pools = {}
local activeKey

local function hidePool(layoutKey)
	local list = pools[layoutKey]
	if not list then
		return
	end
	for _, f in ipairs(list) do
		f:Hide()
	end
end

local function showGroup(layoutKey, count)
	local rf = ns.addon:GetModule("RaidFrames")
	local anchor = rf:Anchor(layoutKey)
	local cfg = rf.db.profile.layouts[layoutKey]
	local positions = L.GridPositions(layoutKey, cfg, count)
	local samples = L.SampleUnits(layoutKey, count)

	pools[layoutKey] = pools[layoutKey] or {}
	local list = pools[layoutKey]

	for i = 1, count do
		local f = list[i]
		if not f then
			f = CreateFrame("Frame", nil, anchor)
			ns.RaidFrameButtons.Init(f, true)
			ns.RaidFrameAuras.AttachPreview(f)
			list[i] = f
		end
		f:SetParent(anchor)
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", anchor, "TOPLEFT", positions[i].x, positions[i].y)
		f:SetSize(cfg.width, cfg.height)
		ns.RaidFrameButtons.ApplyStyle(f, layoutKey)
		ns.RaidFrameButtons.ShowSample(f, samples[i])
		if rf.db.profile.auras.dispelHighlight then
			ns.RaidFrameButtons.SetDispelColor(f, L.DispelColor(samples[i].dispel, rf.db.profile.auras.dispelColors))
		else
			ns.RaidFrameButtons.SetDispelColor(f, nil)
		end
		ns.RaidFrameAuras.ShowSample(f, layoutKey, L.SampleAuras(i))
		f:Show()
	end

	for i = count + 1, #list do
		list[i]:Hide()
	end
end

function Preview.Show(key)
	if not L.MAX_UNITS[key] then
		return
	end

	activeKey = key
	showGroup(key, L.MAX_UNITS[key])

	if key == "raid20" or key == "raid40" then
		showGroup("mainTank", 3)
	else
		hidePool("mainTank")
	end
end

function Preview.Hide()
	activeKey = nil
	for layoutKey in pairs(pools) do
		hidePool(layoutKey)
	end
end

function Preview.Active()
	return activeKey
end

function Preview.Refresh()
	if activeKey then
		Preview.Show(activeKey)
	end
end

ns.Debug:RegisterChecks("RaidFrames", function()
	return {
		{
			name = "preview frames",
			run = function()
				local m = ns.addon:GetModule("RaidFrames", true)
				if not (m and m:IsEnabled()) then
					return "SKIP", "module disabled"
				end

				local key = Preview.Active()
				local shown = 0
				for _, f in ipairs(pools[key] or {}) do
					if f:IsVisible() and f:GetWidth() > 0 and f:GetHeight() > 0 then
						shown = shown + 1
					end
				end

				if key and shown == L.MAX_UNITS[key] then
					return "PASS", key, shown
				end
				return "INFO", key, shown
			end,
		},
	}
end)
