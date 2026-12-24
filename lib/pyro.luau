-- AccelSystems CueGrid : pyro player
-- The kit sends pyro commands to every client, but in some places its own client never switches the emitters on
-- (the kit's own buttons do nothing then). This listens to the same commands and plays them, so it works for
-- CueGrid, FKTC shows and the kit's buttons. If the kit does play its pyro, this stays out of the way.

local CollectionService = game:GetService("CollectionService")
local TAG = "CueGridPyro" -- used as the tag and as the attribute that holds the kind
-- all types of fireworks
local SHELLS = { ["big mine"] = true, ["small mine"] = true, comet = true, peony = true }
local BURST, STEP = 0.125, 0.12 -- seconds: how long a shot stays on, and the time between shots in a row

local Pyro = {}

-- what kind of pyro a model is, or nil when it is not pyro
local function kindOf(model, source)
	local folder = model.Parent
	-- still in its kit folder: the folder name says what it is
	if folder and folder.Parent and folder.Parent.Name == "pyrotechnics" and folder:IsA("Folder") then
		return folder.Name
	end
	-- somewhere else: guess it from the parts inside
	local emitters = 0
	for _, child in source:GetChildren() do
		if SHELLS[child.Name] and child:FindFirstChildWhichIsA("BasePart") then
			return "fireworks"
		end
		if
			child:IsA("Attachment")
			and child.Name == "1"
			and child:FindFirstChildWhichIsA("ParticleEmitter")
		then
			return "confetti"
		end
		if child:IsA("ParticleEmitter") then
			emitters += 1
		end
	end
	-- haze is a single emitter with particles that live very long
	local emitter = source:FindFirstChildWhichIsA("ParticleEmitter")
	return emitters == 1 and emitter.Lifetime.Max > 60 and "haze" or nil
end

-- server: mark the pyro models, so clients find them wherever the kit moves them
function Pyro.tag()
	for _, source in workspace:GetDescendants() do
		if
			source.Name == "source"
			and source:IsA("BasePart")
			and source.Parent:IsA("Model")
			and not source.Parent:HasTag(TAG)
		then
			local model = source.Parent
			local kind = source:FindFirstChildWhichIsA("ParticleEmitter", true) and kindOf(model, source)
			if kind then
				model:SetAttribute("CueGridPyro", kind)
				model:AddTag(TAG)
			end
		end
	end
end

-- client: listen for pyro commands and play them. mode is cfg.pyro: "auto", "always" or "off"
function Pyro.start(remotes, mode)
	if mode == "off" then
		return
	end
	-- kitPlays = the kit does its own pyro, checked = we gave it time to show that
	local kitPlays, checked = false, mode == "always"
	local using = {} -- [emitter or light] = how many bursts keep it on

	-- an emitter that turns on without us means the kit is playing it
	local function watch(model)
		for _, item in model:GetDescendants() do
			if item:IsA("ParticleEmitter") then
				item:GetPropertyChangedSignal("Enabled"):Connect(function()
					if item.Enabled and not using[item] and mode ~= "always" then
						kitPlays = true
					end
				end)
			end
		end
	end
	for _, model in CollectionService:GetTagged(TAG) do
		watch(model)
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(watch)

	-- the "source" part of every pyro model of this kind
	local function models(kind)
		local found = {}
		for _, model in CollectionService:GetTagged(TAG) do
			if
				model:GetAttribute("CueGridPyro") == kind
				and model:IsDescendantOf(workspace)
				and model:FindFirstChild("source")
			then
				table.insert(found, model.source)
			end
		end
		return found
	end

	-- bursts can overlap, so an item only turns off when the last one is done
	local function switch(items, on)
		for _, item in items do
			local count = (using[item] or 0) + (on and 1 or -1)
			using[item] = count > 0 and count or nil
			item.Enabled = count > 0
		end
	end

	-- emitters and lights directly inside container
	local function effectsIn(container)
		local items = {}
		for _, item in container:GetChildren() do
			if item:IsA("ParticleEmitter") or item:IsA("Light") then
				table.insert(items, item)
			end
		end
		return items
	end

	-- one short flash
	local function burst(container, time)
		local items = effectsIn(container)
		if #items == 0 then
			return
		end
		switch(items, true)
		task.delay(time or BURST, switch, items, false)
	end

	-- one shell of one launcher. Points can sit high up: that is where the shell opens, so it gets time to fly there
	local function shell(part, name)
		burst(part)
		for _, point in part:GetChildren() do
			if point:IsA("Attachment") then
				local wait = point.Position.Magnitude > 20 and point.Position.Magnitude / 115 or 0
				-- these shells fire their points one after another
				if name == "left right" or name == "in out" then
					wait += ((tonumber(point.Name) or 1) - 1) * STEP
				end
				if wait > 0 then
					task.delay(wait, burst, point)
				else
					burst(point)
				end
			end
		end
	end

	-- fires every launcher that has this shell. how.form is the pattern: all at once, random or in a row
	local function fireworks(what, how)
		local parts = {}
		for _, source in models("fireworks") do
			local holder = source:FindFirstChild(tostring(what.fixt))
			local part = holder and holder:FindFirstChild(tostring(what.shell))
			if part then
				table.insert(parts, { part = part, position = source.Position })
			end
		end
		-- also the launchers that came from their own kit folder
		for name in SHELLS do
			for _, source in models(name) do
				local holder = source:FindFirstChild(tostring(what.fixt))
				local part = holder and holder:FindFirstChild(tostring(what.shell))
				if part then
					table.insert(parts, { part = part, position = source.Position })
				end
			end
		end
		local count = #parts
		if count == 0 then
			return
		end
		-- sort the launchers along the direction they are spread out the most
		local low, high = parts[1].position, parts[1].position
		for _, p in parts do
			low, high = low:Min(p.position), high:Max(p.position)
		end
		local axis = (high.X - low.X) > (high.Z - low.Z) and "X" or "Z"
		table.sort(parts, function(a, b)
			return a.position[axis] < b.position[axis]
		end)
		if how.form == "rand" then
			Random.new():Shuffle(parts)
		end
		-- how long each launcher waits for its turn
		for i, p in parts do
			local wait = 0
			if how.form == "rand" then
				wait = (i - 1) * STEP
			elseif how.form == "left right" then
				-- dir -1 runs the other way
				wait = (how.dir == -1 and count - i or i - 1) * STEP
			elseif how.form == "in out" then
				-- the middle goes first, then outwards on both sides
				wait = (math.abs(i - (count + 1) / 2) - (count % 2 == 0 and 0.5 or 0)) * STEP
			end
			if wait > 0 then
				task.delay(wait, shell, p.part, what.shell)
			else
				shell(p.part, what.shell)
			end
		end
	end

	local steady = {} -- [source] = items that are held on
	-- keeps items on until hold is called again with on = false
	local function hold(source, items, on)
		if on and not steady[source] then
			steady[source] = items
			switch(items, true)
		elseif not on and steady[source] then
			switch(steady[source], false)
			steady[source] = nil
		end
	end

	-- everything that is not fireworks. how.form is "on", "off" or "shot"
	local function regular(what, how)
		for _, source in models(what.fixt) do
			-- confetti has two parts: 1 is the gun (one shot), 2 is the blower (stays on)
			if what.fixt == "confetti" then
				if how.form == "shot" then
					local gun = source:FindFirstChild("1")
					if gun then
						burst(gun, gun:GetAttribute("halt"))
					end
				else
					local blower = source:FindFirstChild("2")
					if blower then
						hold(source, effectsIn(blower), how.form == "on")
					end
				end
			else
				local items = {}
				for _, item in source:GetDescendants() do
					if item:IsA("ParticleEmitter") or item:IsA("Light") then
						table.insert(items, item)
					end
				end
				hold(source, items, how.form == "on")
			end
		end
	end

	remotes.direct.pyrotechnics.OnClientEvent:Connect(function(kind, what, how)
		if type(what) ~= "table" or type(how) ~= "table" then
			return
		end
		if not checked then
			-- first command: give the kit a moment to do it by itself
			task.wait(0.25)
			checked = true
		end
		if kitPlays then
			return
		end
		if kind == "fireworks" then
			fireworks(what, how)
		elseif kind == "regular" then
			regular(what, how)
		end
	end)

	-- pyroKill stops everything that is held on, or only the kinds in the list
	remotes.call.functions.OnClientEvent:Connect(function(name, list)
		if name ~= "pyroKill" then
			return
		end
		for source in table.clone(steady) do
			local kind = source.Parent and source.Parent:GetAttribute("CueGridPyro")
			if type(list) ~= "table" or table.find(list, kind) then
				hold(source, nil, false)
			end
		end
	end)
end

return Pyro
