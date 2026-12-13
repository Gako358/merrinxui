local addonName, ns = ...

local Options = {}
ns.FlightOptions = Options

function Options.Build(module)
	local function get(key)
		return function()
			return module.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			module.db.profile[key] = value
			module:Refresh()
		end
	end
	local function colorGet(key)
		return function()
			local c = module.db.profile[key]
			return c.r, c.g, c.b, 1
		end
	end
	local function colorSet(key)
		return function(_, r, g, b)
			local c = module.db.profile[key]
			c.r, c.g, c.b = r, g, b
			module:Refresh()
		end
	end

	return {
		type = "group",
		name = "Flights",
		args = {
			enabled = {
				type = "toggle",
				order = 1,
				name = "Enabled",
				desc = "Tracks and learns flight times",
				get = get("enabled"),
				set = set("enabled"),
			},
			bar = {
				type = "toggle",
				order = 2,
				name = "Countdown bar",
				desc = "Shows time remaining while on a taxi",
				get = get("bar"),
				set = set("bar"),
			},
			tooltip = {
				type = "toggle",
				order = 3,
				name = "Tooltip times",
				desc = "Shows estimated flight time on flight-map nodes",
				get = get("tooltip"),
				set = set("tooltip"),
			},
			tooltipDetail = {
				type = "toggle",
				order = 4,
				name = "Tooltip details",
				desc = 'Adds hop count and "not flown yet" to flight-map tooltips',
				get = get("tooltipDetail"),
				set = set("tooltipDetail"),
				disabled = function()
					return not module.db.profile.tooltip
				end,
			},
			chat = {
				type = "toggle",
				order = 5,
				name = "Landing message",
				desc = "Prints the flight time and whether it was recorded when you land",
				get = get("chat"),
				set = set("chat"),
			},
			arrival = {
				type = "toggle",
				order = 6,
				name = "Arrival clock",
				desc = "Shows the arrival time using the game clock settings",
				get = get("arrival"),
				set = set("arrival"),
			},
			arrivalPosition = {
				type = "select",
				order = 7,
				name = "Arrival clock position",
				values = { above = "Header", inline = "Inside bar", below = "Below bar" },
				get = get("arrivalPosition"),
				set = set("arrivalPosition"),
				disabled = function()
					return not module.db.profile.arrival
				end,
			},
			tenths = {
				type = "toggle",
				order = 8,
				name = "Tenths of a second",
				get = get("tenths"),
				set = set("tenths"),
			},
			barHeader = {
				type = "header",
				order = 10,
				name = "Bar",
			},
			width = {
				type = "range",
				order = 11,
				name = "Width",
				min = 80,
				max = 400,
				step = 1,
				get = get("width"),
				set = set("width"),
			},
			height = {
				type = "range",
				order = 12,
				name = "Bar height",
				min = 6,
				max = 40,
				step = 1,
				get = get("height"),
				set = set("height"),
			},
			padding = {
				type = "range",
				order = 13,
				name = "Padding",
				min = 0,
				max = 8,
				step = 1,
				get = get("padding"),
				set = set("padding"),
			},
			icon = {
				type = "toggle",
				order = 14,
				name = "Mount icon",
				desc = "Shows a gryphon or wyvern icon beside the bar",
				get = get("icon"),
				set = set("icon"),
			},
			texture = {
				type = "select",
				order = 15,
				name = "Bar texture",
				dialogControl = "LSM30_Statusbar",
				values = function()
					return ns.Media:Values("statusbar", module.db.profile.texture)
				end,
				get = get("texture"),
				set = set("texture"),
			},
			font = {
				type = "select",
				order = 16,
				name = "Font",
				dialogControl = "LSM30_Font",
				values = function()
					return ns.Media:Values("font", module.db.profile.font)
				end,
				get = get("font"),
				set = set("font"),
			},
			fontSize = {
				type = "range",
				order = 17,
				name = "Font size",
				min = 8,
				max = 24,
				step = 1,
				get = get("fontSize"),
				set = set("fontSize"),
			},
			barColor = {
				type = "color",
				order = 18,
				name = "Bar colour",
				hasAlpha = false,
				get = colorGet("barColor"),
				set = colorSet("barColor"),
			},
			backgroundColor = {
				type = "color",
				order = 19,
				name = "Background colour",
				hasAlpha = false,
				get = colorGet("backgroundColor"),
				set = colorSet("backgroundColor"),
			},
			textColor = {
				type = "color",
				order = 20,
				name = "Text colour",
				hasAlpha = false,
				get = colorGet("textColor"),
				set = colorSet("textColor"),
			},
		},
	}
end

ns.Debug:RegisterChecks("Flights", function()
	return {
		{
			name = "options",
			run = function()
				local module = ns.addon:GetModule("Flights", true)
				if not module then
					return "INFO", "module unavailable"
				end
				local ok, result = pcall(Options.Build, module)
				if not ok then
					return "FAIL", result
				end
				local count = 0
				for _ in pairs(result.args) do
					count = count + 1
				end
				return (count == 19) and "PASS" or "FAIL", count
			end,
		},
	}
end)
