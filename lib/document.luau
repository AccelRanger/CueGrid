-- AccelSystems CueGrid : the show as a flat list of keys, so clients only send what changed
--   m:<name>  show settings      o       track order (ids)
--   t:<id>    track name         u:<id>  track is muted
--   c:<id>    one clip           n:<id>  text of a comment clip

local HttpService = game:GetService("HttpService")
local Document = {}

-- show settings and the type each one must have
Document.META = { name = "string", bpm = "number", length = "number", song = "number", songAt = "number" }

-- values are wrapped in an array so plain strings and numbers are always valid JSON
function Document.encode(value)
	return HttpService:JSONEncode({ value })
end

function Document.decode(text)
	return HttpService:JSONDecode(text)[1]
end

-- 12 random characters, for tracks and clips
function Document.newId()
	return (HttpService:GenerateGUID(false):gsub("-", "")):sub(1, 12):lower()
end

-- same clip always gives the same text, whatever order its fields were set in
function Document.encodeClip(clip, trackId)
	local keys, parts = {}, {}
	-- id is already in the key (c:<id>) and text has its own key (n:<id>)
	for key in clip do
		if key ~= "id" and key ~= "text" then
			table.insert(keys, key)
		end
	end
	table.sort(keys)
	for _, key in keys do
		local value = clip[key]
		-- save the track's id, because its index changes when tracks are moved
		if key == "track" then
			value = trackId
		end
		-- encode as [value] and cut the brackets off, the same trick as Document.encode
		table.insert(
			parts,
			HttpService:JSONEncode(key .. "") .. ":" .. HttpService:JSONEncode({ value }):sub(2, -2)
		)
	end
	return "[{" .. table.concat(parts, ",") .. "}]"
end

-- show -> flat list of keys
function Document.flatten(show)
	local flat = {}
	for key in Document.META do
		flat["m:" .. key] = Document.encode(show[key])
	end
	local order = {}
	for i, track in show.tracks do
		order[i] = track.id
		flat["t:" .. track.id] = Document.encode(track.name)
		if track.muted then
			flat["u:" .. track.id] = Document.encode(true)
		end
	end
	flat.o = Document.encode(order)
	for _, clip in show.clips do
		local track = show.tracks[clip.track]
		if track then
			flat["c:" .. clip.id] = Document.encodeClip(clip, track.id)
			if clip.type == "note" then
				flat["n:" .. clip.id] = Document.encode(clip.text or "")
			end
		end
	end
	return flat
end

-- what has to change to turn "from" into "to". false = remove
function Document.diff(from, to)
	local patch, any = {}, false
	for key, value in to do
		if from[key] ~= value then
			patch[key] = value
			any = true
		end
	end
	for key in from do
		if to[key] == nil then
			patch[key] = false
			any = true
		end
	end
	return patch, any
end

-- gives every track and clip a new id
function Document.giveIds(show)
	for _, track in show.tracks do
		track.id = Document.newId()
	end
	for _, clip in show.clips do
		clip.id = Document.newId()
	end
	return show
end

-- an empty show. defaults comes from cfg
function Document.newShow(defaults)
	local show = {
		name = "untitled",
		bpm = defaults.bpm,
		length = defaults.length,
		song = 0,
		songAt = 0,
		tracks = {},
		clips = {},
	}
	for i = 1, defaults.tracks do
		show.tracks[i] = { name = "Track " .. i }
	end
	return Document.giveIds(show)
end

-- the opposite of flatten: every track, clip and time exactly where it was
function Document.toShow(flat)
	local show = { tracks = {}, clips = {} }
	for key, kind in Document.META do
		local value = Document.decode(flat["m:" .. key])
		assert(type(value) == kind, "bad " .. key)
		show[key] = value
	end
	-- tracks: remember the index of each id, so clips can find their track again
	local indexOf = {}
	for i, id in Document.decode(flat.o) do
		show.tracks[i] =
			{ name = Document.decode(flat["t:" .. id]), muted = flat["u:" .. id] and true or nil }
		indexOf[id] = i
	end
	local ids = {}
	for key in flat do
		if key:sub(1, 2) == "c:" then
			table.insert(ids, key)
		end
	end
	table.sort(ids)
	for _, key in ids do
		local clip = Document.decode(flat[key])
		clip.track = indexOf[clip.track]
		if clip.type == "note" then
			clip.text = Document.decode(flat["n:" .. key:sub(3)] or '[""]')
		end
		-- clips on a track that no longer exists are skipped
		if clip.track then
			assert(
				type(clip.t) == "number" and type(clip.d) == "number" and type(clip.type) == "string",
				"bad clip"
			)
			table.insert(show.clips, clip)
		end
	end
	assert(#show.tracks > 0, "no tracks")
	return show
end

-- show codes: compressed text that can be pasted into CueGrid in any game
local EncodingService = game:GetService("EncodingService")
local PREFIX = "CUEGRID1:"

-- show -> JSON -> compressed -> text
function Document.toCode(show)
	local data = buffer.fromstring(HttpService:JSONEncode(Document.flatten(show)))
	local packed = EncodingService:CompressBuffer(data, Enum.CompressionAlgorithm.Zstd, 9)
	return PREFIX .. buffer.tostring(EncodingService:Base64Encode(packed))
end

function Document.isCode(text)
	return text:sub(1, #PREFIX) == PREFIX
end

-- the same steps backwards. Spaces and line breaks from pasting are ignored
function Document.fromCode(text)
	local packed = EncodingService:Base64Decode(buffer.fromstring((text:sub(#PREFIX + 1):gsub("%s", ""))))
	-- check the size first, so a bad code can not fill up the memory
	assert(
		EncodingService:GetDecompressedBufferSize(packed, Enum.CompressionAlgorithm.Zstd) < 4000000,
		"too big"
	)
	local data = EncodingService:DecompressBuffer(packed, Enum.CompressionAlgorithm.Zstd)
	return Document.toShow(HttpService:JSONDecode(buffer.tostring(data)))
end

return Document
