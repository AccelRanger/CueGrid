-- AccelSystems CueGrid : flux kit library
-- Reads preferences > presets and turns clips into the same remote calls FKTC records and plays.

local HttpService = game:GetService("HttpService")
local Document = require(script.Parent:WaitForChild("document"))

local Library = {}

-- Fields you will see on every clip:
--   type   what kind of clip it is, see Library.kinds
--   t, d   start time and length, in seconds
--   track  which track it is on (index in show.tracks)
--   fixt   the fixture it controls, "wash" for example
--   group  which part of the fixture group, "all 1" is the default

-- clip colour on the timeline, by clip type
Library.colors = {
	dim = Color3.fromRGB(242, 201, 76),
	bump = Color3.fromRGB(255, 226, 138),
	effect = Color3.fromRGB(110, 155, 255),
	macro = Color3.fromRGB(190, 130, 255),
	color = Color3.fromRGB(255, 255, 255),
	motor = Color3.fromRGB(76, 208, 150),
	position = Color3.fromRGB(76, 208, 190),
	fader = Color3.fromRGB(158, 170, 190),
	pyro = Color3.fromRGB(255, 132, 84),
	note = Color3.fromRGB(236, 226, 190),
	raw = Color3.fromRGB(135, 142, 155),
}

-- clip type as shown to the user
Library.kinds = {
	dim = "Intensity",
	bump = "Bump",
	effect = "Effect",
	macro = "Macro",
	color = "Colour",
	motor = "Movement",
	position = "Position",
	fader = "Speed fader",
	pyro = "Pyrotechnics",
	raw = "Recorded event",
	note = "Comment",
}

-- fixtures in the order they are listed. Any others in the presets go after these
local ORDER = {
	"profile", "wash", "magic blade", "magic panel", "jdc1", "q7", "laser",
	"follow spotlight", "line", "par", "blinder", "atomic", "display",
}
-- pyro that is switched on and off, or fired once. Fireworks are in Library.shots
local PYRO = { "haze", "confetti", "sparks", "bubbles" }

-- the fireworks buttons of the kit, in order: { shell, firing pattern }
Library.shots = {
	["big mine"] = { { "shot", "shot" }, { "shot", "rand" }, { "shot", "left right" }, { "dual", "rand" } },
	["small mine"] = {
		{ "shot", "shot" },
		{ "shot", "rand" },
		{ "shot", "left right" },
		{ "shot", "in out" },
		{ "dual", "shot" },
		{ "dual", "rand" },
		{ "dual", "left right" },
		{ "dual", "in out" },
	},
	comet = {
		{ "shot", "shot" },
		{ "shot", "rand" },
		{ "shot", "left right" },
		{ "shot", "in out" },
		{ "all", "shot" },
		{ "all", "rand" },
		{ "left right", "shot" },
		{ "left right", "rand" },
		{ "left right", "left right" },
		{ "in out", "shot" },
		{ "in out", "rand" },
		{ "in out", "left right" },
	},
	peony = { { "shot", "shot" }, { "shot", "rand" }, { "dual", "rand" }, { "shot", "in out" } },
}
Library.colorModes = { "all", "pair", "half", "align", "pixel", "lh" }
Library.faderMax = {} -- [fixture][fader], filled from the presets

-- clips you can stretch. Held ones stay on, colours and movement use the length too
function Library.isStretch(clip)
	return Library.isHeld(clip)
		or clip.type == "color"
		or clip.type == "note"
		or (clip.type == "motor" and clip.dir ~= "reset")
end

-- clips that stay on for their whole length (the rest fire once)
function Library.isHeld(clip)
	return clip.type == "effect" or clip.type == "dim" or (clip.type == "pyro" and clip.shot == nil)
end

-- looks for <kit> > components > remotes. Returns the kit and its remotes folder
function Library.findKit()
	for _, v in workspace:GetDescendants() do
		if
			v.Name == "remotes"
			and v:IsA("Folder")
			and v.Parent
			and v.Parent.Name == "components"
			and v:FindFirstChild("direct")
			and v:FindFirstChild("call")
		then
			local kit = v.Parent.Parent
			if kit and kit:FindFirstChild("preferences") then
				return kit, v
			end
		end
	end
	return nil
end

-- name without the number at the end: "chase 2" -> "chase"
local function pretty(name)
	local short = name:gsub(" %d+$", "")
	return short
end

-- the number at the end of a name. Names without one get 999, so they sort last
local function trailingNumber(name)
	return tonumber(name:match("(%d+)$")) or 999
end

-- names of a set ({ [name] = true }), sorted by their number and then by name
local function sortedNames(set)
	local names = {}
	for name in set do
		table.insert(names, name)
	end
	table.sort(names, function(a, b)
		local x, y = trailingNumber(a), trailingNumber(b)
		if x ~= y then
			return x < y
		end
		return a < b
	end)
	return names
end

-- user made effects / macros live in the kit panel, not in the presets module
local function addFromPanel(kit, fixture, pool, set)
	local guis = kit:FindFirstChild("guis")
	if not guis then
		return
	end
	-- walk down to the list of buttons. node turns nil as soon as something is missing
	for _, panel in guis:GetChildren() do
		local node = panel:FindFirstChild("gui")
		for _, key in { "board", "main", fixture, "pools", "editables", pool, "scroll" } do
			node = node and node:FindFirstChild(key)
		end
		if node then
			for _, child in node:GetChildren() do
				if child:IsA("GuiObject") and child:FindFirstChild("fill") then
					set[child.Name] = true
				end
			end
		end
	end
end

-- everything you can drag onto the timeline: a list of fixtures, each with sections of ready made clips
function Library.build(kit)
	local presets = require(kit.preferences.presets)
	local faders, macros, effects = presets[1], presets[2], presets[3]
	local folder = kit:FindFirstChild("fixtures")
	local placed = folder and folder:FindFirstChild("main")
	local fixtures = {}

	-- known fixtures first, then anything else the presets mention
	local order = table.clone(ORDER)
	for _, group in { faders, macros, effects } do
		for name in group do
			if not table.find(order, name) then
				table.insert(order, name)
			end
		end
	end

	for _, name in order do
		local effectSet, macroSet, attributes = {}, {}, {}
		-- presets are nested tables: search all of them for the "module|attribute" pairs this fixture uses
		local function scan(t)
			if t.attribute and t.fixture == name then
				attributes[t.module .. "|" .. t.attribute] = true
			end
			for _, v in t do
				if type(v) == "table" then
					scan(v)
				end
			end
		end
		for key, value in effects[name] or {} do
			effectSet[key] = true
			scan(value)
		end
		for key, value in macros[name] or {} do
			macroSet[key] = true
			scan(value)
		end
		addFromPanel(kit, name, "effects", effectSet)
		addFromPanel(kit, name, "macros", macroSet)

		-- has = attributes the fixture supports, dims = the ones that control brightness
		local has, dims = {}, {}
		for key in attributes do
			local module, attribute = key:match("^(%d+)|(.+)$")
			has[attribute] = true
			if attribute:find("intensity") then
				table.insert(dims, { module = tonumber(module), attribute = attribute })
			end
		end
		table.sort(dims, function(a, b)
			if a.module ~= b.module then
				return a.module < b.module
			end
			return a.attribute < b.attribute
		end)

		local sections = {}
		-- starts a new section and returns a function that adds clips to it
		local function section(title)
			local s = { title = title, items = {} }
			table.insert(sections, s)
			return function(item)
				item.fixt = name
				item.d = item.d or 1
				table.insert(s.items, item)
			end
		end

		-- only number the clips when the fixture has more than one dimmer
		local add = section("Intensity")
		for i, dim in dims do
			local text = dim.attribute == "intensity" and (#dims > 1 and "on " .. i or "on")
				or dim.attribute:gsub(" intensity", "")
			add({
				type = "dim",
				d = 2,
				label = text,
				module = dim.module,
				attribute = dim.attribute,
				level = 100,
				mode = "snap",
				group = "all 1",
			})
			add({
				type = "bump",
				label = "bump " .. (#dims > 1 and i or ""),
				module = dim.module,
				attribute = dim.attribute,
				level = 100,
				group = "all 1",
			})
		end

		add = section("Effects")
		for _, key in sortedNames(effectSet) do
			add({ type = "effect", label = pretty(key), preset = key, d = 2 })
		end
		add = section("Macros")
		for _, key in sortedNames(macroSet) do
			add({ type = "macro", label = pretty(key), preset = key })
		end

		if has.red then
			add = section("Colour")
			for _, code in {
				"FFFFFF", "FFC78A", "FF2A1A", "FF7A00", "FFD400", "5BFF3C",
				"00FFA2", "00E5FF", "1E6BFF", "5A28FF", "C026FF", "FF3CA0",
			} do
				add({ type = "color", d = 2, label = "colour", hex = code, mode = "snap", group = "all 1" })
			end
		end

		if has.pan or has.tilt then
			add = section("Movement")
			for _, motor in { "pan", "tilt" } do
				if has[motor] then
					add({
						type = "motor",
						d = 2,
						label = motor .. " +30",
						motor = motor,
						dir = "+",
						degrees = 30,
						group = "all 1",
					})
					add({
						type = "motor",
						d = 2,
						label = motor .. " -30",
						motor = motor,
						dir = "-",
						degrees = 30,
						group = "all 1",
					})
					add({
						type = "motor",
						label = motor .. " reset",
						motor = motor,
						dir = "reset",
						group = "all 1",
					})
				end
			end
		end

		-- positions you saved in the kit
		local positionSet = {}
		addFromPanel(kit, name, "positions", positionSet)
		add = section("Positions")
		for _, key in sortedNames(positionSet) do
			add({ type = "position", label = pretty(key), name = key })
		end

		local speeds = faders[name] and faders[name].presets
		if speeds then
			add = section("Speed faders")
			Library.faderMax[name] = speeds
			for _, key in sortedNames(speeds) do
				add({
					type = "fader",
					label = key .. " speed",
					fader = key,
					value = math.min(60, speeds[key]),
					group = "all 1",
				})
			end
		end

		table.insert(fixtures, {
			name = name,
			placed = placed ~= nil and placed:FindFirstChild(name) ~= nil,
			sections = sections,
		})
	end

	-- pyrotechnics: the kit moves the models away when it loads, but it greys out the buttons of missing ones
	local panel = kit:FindFirstChild("guis") and kit.guis:GetChildren()[1]
	local pyro = panel and panel:FindFirstChild("gui")
	for _, key in { "board", "main", "pyrotechnics" } do
		pyro = pyro and pyro:FindFirstChild(key)
	end
	-- true when the button is there and its text is not greyed out
	local function patched(button)
		local b = pyro and pyro:FindFirstChild(button, true)
		return b ~= nil and b:IsA("TextButton") and b.TextColor3.G > 0.8
	end
	local regular, shots = { title = "Hold and shot", items = {} }, { title = "Fireworks", items = {} }
	local any = false
	for _, name in PYRO do
		if patched(name .. " o/x") then
			any = true
			table.insert(regular.items, { type = "pyro", fixt = name, label = name, d = 2 })
			if name == "confetti" then
				table.insert(regular.items, {
					type = "pyro",
					fixt = name,
					label = name .. " shot",
					shot = "regular",
					d = 1,
				})
			end
		end
	end
	for _, name in { "big mine", "small mine", "comet", "peony" } do
		for i, shot in Library.shots[name] do
			if patched(name .. " " .. i) then
				any = true
				table.insert(shots.items, {
					type = "pyro",
					fixt = name,
					label = name .. " " .. i,
					shot = "fireworks",
					shell = shot[1],
					form = shot[2],
					d = 1,
				})
			end
		end
	end
	table.insert(fixtures, { name = "pyro", placed = any, sections = { regular, shots } })

	-- fixtures that are in the place go first
	local sorted = {}
	for _, f in fixtures do
		if f.placed then
			table.insert(sorted, f)
		end
	end
	for _, f in fixtures do
		if not f.placed then
			table.insert(sorted, f)
		end
	end
	return sorted
end

----------------------------------------------------------------------------------------------------
-- clip -> flux kit events (same table format as FKTC showfiles)

-- moves one attribute to the level "to". "from" and "speed" are optional
local function status(clip, mode, from, to, speed)
	return {
		eventType = "status",
		Function = mode,
		Arguments = {
			{
				fixture = clip.fixt,
				module = clip.module,
				attribute = clip.attribute,
				range = "full",
				group = clip.group or "all 1",
				points = { from, to },
				speed = speed,
			},
		},
	}
end

-- returns the event at the start and, for held clips, the event at the end
function Library.events(clip)
	local kind = clip.type
	if kind == "effect" then
		return { eventType = "effects", Function = { { clip.fixt, clip.preset } }, Arguments = "on" }, {
			eventType = "effects",
			Function = { { clip.fixt, clip.preset } },
			Arguments = "off",
		}
	elseif kind == "dim" then
		-- noOff: the next clip takes over directly, so there is nothing to switch off
		return status(clip, clip.mode or "snap", nil, clip.level or 100),
			not clip.noOff and status(clip, clip.offMode or clip.mode or "snap", nil, 0) or nil
	elseif kind == "bump" then
		-- jump to the level and fade straight back to 0
		return status(clip, "fade", clip.level or 100, 0, 99)
	elseif kind == "macro" then
		return {
			eventType = "functions",
			Function = "macro",
			Arguments = clip.fixt,
			ExternalArgument = clip.preset,
		}
	elseif kind == "color" then
		local a = Color3.fromHex(clip.hex)
		-- colour B. Mode "all" has only one colour, so B is the same as A
		local b = clip.hex2 and (clip.pattern or "all") ~= "all" and Color3.fromHex(clip.hex2) or a
		if clip.pattern == "lh" then
			-- low / high colour, used by the kit's colour effects
			return {
				eventType = "server",
				Function = "dirColor",
				Arguments = clip.fixt,
				ExternalArgument = "lh",
				ColorCompressed = table.concat({ a.R, a.G, a.B, b.R, b.G, b.B }, ","),
			}
		end
		return {
			eventType = "functions",
			Function = "colors",
			Arguments = clip.fixt,
			ExternalArgument = clip.group or "all 1",
			FunctionsExpand = { clip.pattern or "all", clip.mode or "snap" },
			ColorCompressed = table.concat({ a.R, a.G, a.B, b.R, b.G, b.B }, ","),
		}
	elseif kind == "motor" then
		local reset = clip.dir == "reset"
		return {
			eventType = "functions",
			Function = "motors",
			Arguments = { group = clip.group or "all 1", motor = clip.motor, fixt = clip.fixt },
			ExternalArgument = { dir = clip.dir, degrees = not reset and (clip.degrees or 30) or nil },
		}
	elseif kind == "position" then
		return {
			eventType = "functions",
			Function = "position",
			Arguments = clip.fixt,
			ExternalArgument = clip.name,
		}
	elseif kind == "fader" then
		return {
			eventType = "faders",
			Function = {
				fixt = clip.fixt,
				kind = clip.bank or "presets",
				fader = clip.fader,
				group = clip.group or "all 1",
			},
			Arguments = clip.value,
		}
	elseif kind == "pyro" then
		if clip.shot == "fireworks" then
			-- clips can also store just the button number instead of shell and form, so look those up
			local old = clip.number and Library.shots[clip.fixt] and Library.shots[clip.fixt][clip.number]
			return {
				eventType = "pyrotechnics",
				Function = "fireworks",
				Arguments = { fixt = clip.fixt, shell = clip.shell or old and old[1] or "shot" },
				ExternalArgument = { form = clip.form or old and old[2] or "shot", dir = clip.sweep or 1 },
			}
		elseif clip.shot then
			return {
				eventType = "pyrotechnics",
				Function = "regular",
				Arguments = { fixt = clip.fixt },
				ExternalArgument = { form = "shot" },
				state = "off",
			}
		end
		return {
			eventType = "pyrotechnics",
			Function = "regular",
			Arguments = { fixt = clip.fixt },
			ExternalArgument = { form = "on" },
			state = "on",
		}, {
			eventType = "pyrotechnics",
			Function = "regular",
			Arguments = { fixt = clip.fixt },
			ExternalArgument = { form = "off" },
			state = "off",
		}
	elseif kind == "raw" then
		-- an imported event CueGrid has no clip type for: send it unchanged
		return clip.event
	end
	return nil
end

-- "r,g,b,r,g,b" -> list of Color3
local function decompress(text)
	local n, colors = {}, {}
	for value in tostring(text):gmatch("[^,]+") do
		table.insert(n, tonumber(value) or 0)
	end
	for i = 1, #n - 2, 3 do
		table.insert(colors, Color3.new(n[i], n[i + 1], n[i + 2]))
	end
	return colors
end

-- sends one event to flux kit through the matching remote
function Library.fire(remotes, e)
	if e.eventType == "functions" then
		if e.FunctionsExpand ~= nil then
			remotes.call.functions:FireServer(
				e.Function,
				e.Arguments,
				e.ExternalArgument,
				e.FunctionsExpand,
				decompress(e.ColorCompressed)
			)
		else
			remotes.call.functions:FireServer(e.Function, e.Arguments, e.ExternalArgument)
		end
	elseif e.eventType == "pyrotechnics" then
		-- the kit sends no fourth value for fireworks
		if e.state then
			remotes.direct.pyrotechnics:FireServer(e.Function, e.Arguments, e.ExternalArgument, e.state)
		else
			remotes.direct.pyrotechnics:FireServer(e.Function, e.Arguments, e.ExternalArgument)
		end
	elseif e.eventType == "server" then
		local c = decompress(e.ColorCompressed)
		-- l = low colour, h = high colour. The kit wants 0-100 instead of 0-1
		remotes.call.server:FireServer("server", e.Function, e.Arguments, e.ExternalArgument, {
			["l red"] = c[1].R * 100,
			["l green"] = c[1].G * 100,
			["l blue"] = c[1].B * 100,
			["h red"] = c[2].R * 100,
			["h green"] = c[2].G * 100,
			["h blue"] = c[2].B * 100,
		})
	elseif e.eventType == "status" or e.eventType == "effects" or e.eventType == "faders" then
		remotes.direct[e.eventType]:FireServer(e.Function, e.Arguments)
	end
end

-- what the fixture showed before a colour clip that has to go back. nil when another colour takes over first
function Library.colorBefore(show, clip)
	local before
	for _, other in show.clips do
		local track = show.tracks[other.track]
		if
			other ~= clip
			and other.type == "color"
			and other.pattern ~= "lh"
			and other.fixt == clip.fixt
			and other.group == clip.group
			and track
			and not track.muted
		then
			if other.t > clip.t and other.t <= clip.t + clip.d then
				return nil
			end
			if other.t <= clip.t and (not before or other.t > before.t) then
				before = other
			end
		end
	end
	-- no earlier colour: go back to white
	local event =
		Library.events(before or { type = "color", fixt = clip.fixt, group = clip.group, hex = "FFFFFF" })
	event.FunctionsExpand[2] = clip.mode or "snap"
	return event
end

-- everything in the show as one sorted list. Each item has:
--   t      when it fires              event  what to send
--   clip   the clip it came from      isOff  true for the event at the end of a clip
--   off    on start events: the event that ends the clip, if it has one
--   order, i  only used for sorting
function Library.flatten(show)
	local list = {}
	for index, clip in show.clips do
		local track = show.tracks[clip.track]
		if track and not track.muted then
			local on, off = Library.events(clip)
			-- stay ends up as the "off" field of the start event
			local stay = off
			if clip.type == "color" and clip.after == "back" and clip.pattern ~= "lh" then
				off = Library.colorBefore(show, clip)
				stay = off
			elseif clip.type == "motor" and clip.dir ~= "reset" then
				if clip.after == "back" then
					-- go back by doing the same move in the other direction
					local back = table.clone(clip)
					back.dir = clip.dir == "+" and "-" or "+"
					off = Library.events(back)
					stay = not clip.spread and off or nil
				end
				if clip.spread then
					-- a long clip is a slow move: many small steps instead of one jump
					local steps = math.clamp(math.floor(clip.d / 0.2), 1, 200)
					local part = table.clone(clip)
					part.degrees = (clip.degrees or 30) / steps
					local step = Library.events(part)
					for i = 0, steps - 1 do
						table.insert(list, {
							t = clip.t + clip.d * i / steps,
							order = 1,
							i = index,
							event = step,
							clip = clip,
						})
					end
					-- the steps replace the single start event
					on = nil
				end
			end
			if on then
				table.insert(list, { t = clip.t, order = 1, i = index, event = on, clip = clip, off = stay })
			end
			if off then
				table.insert(list, {
					t = clip.t + clip.d,
					order = 0,
					i = index,
					event = off,
					clip = clip,
					isOff = true,
				})
			end
		end
	end
	-- at the same moment ends go before starts, so a clip can not switch off the one right after it
	table.sort(list, function(a, b)
		if a.t ~= b.t then
			return a.t < b.t
		end
		if a.order ~= b.order then
			return a.order < b.order
		end
		return a.i < b.i
	end)
	return list
end

----------------------------------------------------------------------------------------------------
-- FKTC showfiles

-- text of an event list that only changes when the events really change
local function canonical(value)
	if type(value) == "number" then
		return ("%.4f"):format(value)
	end
	if type(value) ~= "table" then
		return tostring(value)
	end
	local parts = {}
	for k, v in value do
		if k ~= "CueGrid" then
			table.insert(parts, tostring(k) .. "=" .. canonical(v))
		end
	end
	table.sort(parts)
	return "{" .. table.concat(parts, ",") .. "}"
end

-- the show as FKTC events. FKTC stores the wait since the previous event, not the time itself
local function buildEvents(show)
	local out, last = {}, 0
	for _, item in Library.flatten(show) do
		local e = table.clone(item.event)
		e.state = nil
		e.Delay = item.t - last
		last = item.t
		table.insert(out, e)
	end
	return out
end

-- FKTC plays the events and ignores the extra field, CueGrid uses it to rebuild the exact timeline
function Library.toFKTC(show)
	local out = buildEvents(show)
	if out[1] then
		out[1].CueGrid = HttpService:JSONEncode(Document.flatten(show))
	end
	return out
end

-- returns the show, and true when it is an exact copy
function Library.import(events)
	local layout = type(events[1]) == "table" and events[1].CueGrid
	if type(layout) == "string" then
		local ok, show = pcall(function()
			return Document.toShow(HttpService:JSONDecode(layout))
		end)
		-- if somebody edited the events in FKTC the old layout is wrong, so the events win
		if ok and canonical(buildEvents(show)) == canonical(events) then
			return show, true
		end
	end
	return Library.fromFKTC(events), false
end

-- Color3 -> "RRGGBB"
local function toHex(c)
	return Color3.new(math.clamp(c.R, 0, 1), math.clamp(c.G, 0, 1), math.clamp(c.B, 0, 1)):ToHex():upper()
end

-- rebuilds clips from a plain FKTC recording. Tracks are made up from the fixture and the kind of clip
function Library.fromFKTC(events)
	local show = { tracks = {}, clips = {}, bpm = 128, length = 10, song = 0, songAt = 0 }
	-- trackOf[name] = track index, open[key] = clip that is on and still waiting for its end
	local trackOf, open = {}, {}
	local t, first = 0, nil

	-- puts a clip on the track with this name, and makes the track if it is new
	local function add(name, clip, at)
		if not trackOf[name] then
			table.insert(show.tracks, { name = name })
			trackOf[name] = #show.tracks
		end
		clip.track, clip.t, clip.d = trackOf[name], at, clip.d or 0.5
		table.insert(show.clips, clip)
		return clip
	end
	-- ends an open clip and returns it. nil when nothing was open
	local function close(key, at)
		local clip = open[key]
		if clip then
			clip.d = math.max(0.02, at - clip.t)
			open[key] = nil
		end
		return clip
	end

	for _, e in events do
		local delay = tonumber(e.Delay) or 0
		-- the show starts at the first event, so the wait before it does not count
		if first == nil then
			first = true
		else
			t += delay
		end
		local kind, fn, args, ext = e.eventType, e.Function, e.Arguments, e.ExternalArgument
		-- stays false when nothing below understands the event
		local used = false

		if kind == "effects" and type(fn) == "table" then
			for _, pair in fn do
				local key = "fx|" .. tostring(pair[1]) .. "|" .. tostring(pair[2])
				if args == "on" then
					if not open[key] then
						open[key] = add(pair[1] .. " effects", {
							type = "effect",
							fixt = pair[1],
							preset = pair[2],
							label = pretty(pair[2]),
						}, t)
					end
				else
					close(key, t)
				end
			end
			used = true
		elseif kind == "status" and type(args) == "table" and #args == 1 and type(args[1]) == "table" then
			local a = args[1]
			local from, to = a.points and a.points[1], a.points and a.points[2]
			-- a plain level change. Anything else (like a bump) is kept as a raw event
			if type(from) ~= "number" and type(to) == "number" and a.range == "full" and a.speed == nil then
				local key = table.concat({ "dim", a.fixture, a.module, a.attribute, a.group or "" }, "|")
				local before = close(key, t)
				if to > 0 then
					-- straight from one level to the next, without going to 0 in between
					if before then
						before.noOff = true
					end
					open[key] = add(a.fixture .. " " .. (a.group or ""), {
						type = "dim",
						fixt = a.fixture,
						module = a.module,
						attribute = a.attribute,
						group = a.group,
						level = to,
						mode = fn,
						label = a.attribute,
					}, t)
				elseif before then
					before.offMode = fn
				else
					add(a.fixture .. " " .. (a.group or ""), {
						type = "raw",
						fixt = a.fixture,
						label = "off",
						event = e,
					}, t)
				end
				used = true
			end
		elseif kind == "pyrotechnics" and type(args) == "table" and type(ext) == "table" then
			local key = "pyro|" .. tostring(args.fixt)
			if fn == "fireworks" then
				add("fireworks", {
					type = "pyro",
					shot = "fireworks",
					fixt = args.fixt,
					shell = args.shell,
					form = ext.form,
					sweep = ext.dir ~= 1 and ext.dir or nil,
					label = ("%s %s %s"):format(
						tostring(args.fixt),
						tostring(args.shell),
						tostring(ext.form)
					),
				}, t)
				used = true
			elseif fn == "regular" and ext.form == "shot" then
				add("pyro", {
					type = "pyro",
					shot = "regular",
					fixt = args.fixt,
					label = tostring(args.fixt) .. " shot",
				}, t)
				used = true
			elseif fn == "regular" and ext.form == "on" then
				if not open[key] then
					open[key] =
						add("pyro", { type = "pyro", fixt = args.fixt, label = tostring(args.fixt) }, t)
				end
				used = true
			elseif fn == "regular" and ext.form == "off" then
				close(key, t)
				used = true
			end
		elseif kind == "faders" and type(fn) == "table" then
			add(tostring(fn.fixt) .. " speed", {
				type = "fader",
				fixt = fn.fixt,
				fader = fn.fader,
				bank = fn.kind,
				group = fn.group,
				value = args,
				label = tostring(fn.fader) .. " speed",
			}, t)
			used = true
		elseif kind == "functions" then
			if fn == "colors" and type(e.FunctionsExpand) == "table" then
				local c = decompress(e.ColorCompressed)
				if #c >= 1 then
					local a, b = toHex(c[1]), toHex(c[2] or c[1])
					add(args .. " colour", {
						type = "color",
						fixt = args,
						group = ext,
						pattern = e.FunctionsExpand[1],
						mode = e.FunctionsExpand[2],
						hex = a,
						hex2 = b ~= a and b or nil,
						label = "colour",
					}, t)
					used = true
				end
			elseif fn == "macro" then
				add(args .. " macros", {
					type = "macro",
					fixt = args,
					preset = ext,
					label = pretty(tostring(ext)),
				}, t)
				used = true
			elseif fn == "position" then
				add(args .. " movement", {
					type = "position",
					fixt = args,
					name = ext,
					label = tostring(ext),
				}, t)
				used = true
			elseif fn == "motors" and type(args) == "table" and type(ext) == "table" then
				add(args.fixt .. " movement", {
					type = "motor",
					fixt = args.fixt,
					motor = args.motor,
					group = args.group,
					dir = ext.dir,
					degrees = ext.degrees,
					label = args.motor .. " " .. tostring(ext.dir) .. tostring(ext.degrees or ""),
				}, t)
				used = true
			elseif type(args) == "number" then
				-- a number here is the song's asset ID. Only the first song is used
				if show.song == 0 then
					show.song, show.songAt = args, t
				end
				used = true
			end
		end

		-- keep unknown events, so nothing from the recording is lost
		if not used then
			add("events", { type = "raw", label = tostring(kind), event = e }, t)
		end
	end

	-- clips that never got an end stop 1 second after the last event
	for key in open do
		close(key, t + 1)
	end
	show.length = math.ceil(t + 4)
	return show
end

-- all showfiles that can be imported, as { [name] = events }
function Library.jsonShows()
	local found = {}
	-- StringValues in ReplicatedStorage that hold a JSON showfile
	for _, v in game:GetService("ReplicatedStorage"):GetChildren() do
		if v:IsA("StringValue") and v.Value:sub(1, 2) == "[{" then
			local ok, data = pcall(HttpService.JSONDecode, HttpService, v.Value)
			if ok then
				found[v.Name] = data
			end
		end
	end
	-- the "shows" folder: StringValues with JSON, or ModuleScripts that return one showfile or an FKTC shows table
	local folder = script.Parent.Parent:FindFirstChild("shows")
	for _, v in folder and folder:GetChildren() or {} do
		local ok, data
		if v:IsA("StringValue") then
			ok, data = pcall(HttpService.JSONDecode, HttpService, v.Value)
		elseif v:IsA("ModuleScript") then
			ok, data = pcall(require, v)
		end
		if ok and type(data) == "table" then
			if type(data.shows) == "table" then
				for name, events in data.shows do
					found[name] = events
				end
			else
				found[v.Name] = data
			end
		elseif ok == false then
			warn("CueGrid: could not read shows > " .. v.Name)
		end
	end
	return found
end

return Library
