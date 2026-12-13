-- Round-trip times and dock wait are derived from NauticusClassicResurrected,
-- commit ddef085262519647e8a407fc217c9258c743dcc1, used under the MIT License:
--
-- MIT License
--
-- Copyright (c) 2020 psynct
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
-- documentation files (the "Software"), to deal in the Software without restriction, including without limitation
-- the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to
-- permit persons to whom the Software is furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in all copies or substantial portions of
-- the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO
-- THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF
-- CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS
-- IN THE SOFTWARE.

local addonName, ns = ...

ns.TransportData = {
	DOCK_WAIT = 60,
	ROUTES = {
		{
			id = 1,
			rtt = 356.288,
			stops = {
				{ name = "Orgrimmar", map = 1411, x = 50.8, y = 13.6 },
				{ name = "Undercity", map = 1420, x = 61.0, y = 59.0 },
			},
		},
		{
			id = 2,
			rtt = 303.467,
			stops = {
				{ name = "Orgrimmar", map = 1411, x = 51.0, y = 13.9 },
				{ name = "Grom'gol", map = 1434, x = 31.2, y = 30.5 },
			},
		},
		{
			id = 3,
			rtt = 335.298,
			stops = {
				{ name = "Undercity", map = 1420, x = 61.9, y = 58.9 },
				{ name = "Grom'gol", map = 1434, x = 31.5, y = 29.1 },
			},
		},
		{
			id = 4,
			rtt = 350.823,
			stops = {
				{ name = "Ratchet", map = 1413, x = 63.8, y = 38.8 },
				{ name = "Booty Bay", map = 1434, x = 25.7, y = 73.1 },
			},
		},
		{
			id = 5,
			rtt = 486.226,
			stops = {
				{ name = "Menethil Harbor", map = 1437, x = 4.5, y = 56.7 },
				{ name = "Southshore", map = 1424, x = 50.7, y = 70.4 },
				{ name = "Auberdine", map = 1439, x = 32.3, y = 44.1 },
			},
		},
		{
			id = 6,
			stops = {
				{ name = "Menethil Harbor", map = 1437, x = 4.7, y = 63.8 },
				{ name = "Theramore", map = 1445, x = 71.7, y = 56.7 },
			},
		},
		{
			id = 7,
			stops = {
				{ name = "Rut'theran Village", map = 1438, x = 54.8, y = 97.2 },
				{ name = "Auberdine", map = 1439, x = 33.3, y = 39.8 },
			},
		},
		{
			id = 8,
			stops = {
				{ name = "Feathermoon Stronghold", map = 1444, x = 31.0, y = 39.5 },
				{ name = "Forgotten Coast", map = 1444, x = 43.1, y = 42.8 },
			},
		},
		{
			id = 11,
			rtt = 246.5,
			stops = {
				{ name = "Stormwind Harbor", map = 1453, x = 21.8, y = 56.9 },
				{ name = "Auberdine", map = 1439, x = 30.5, y = 40.9 },
			},
		},
	},
}
