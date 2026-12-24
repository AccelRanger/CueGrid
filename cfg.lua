-- AccelSystems CueGrid : settings

return {
	-- who can use the panel. The game owner always can.
	-- enabled = false lets every player use it.
	-- Everyone else sees the panel live but can not touch it.
	Whitelist = {
		enabled = false,
		userIds = { 1391710450 },
		usernames = { "AccelRanger", "streetlanterns" },
		-- everyone in this group with this rank or higher
		group = { id = 0, minRank = 255 },
	},

	-- name of the data store. Changing it starts with an empty show list
	DatastoreKey = "AccelSystems_CueGrid",

	-- the show you are working on is saved by itself this often, and comes back when a server starts
	autosaveSeconds = 30,

	-- how many canvas pixels wide the panel is. The panel part can be any size,
	-- the GUI always scales to fit it. Lower number = bigger buttons.
	canvasWidth = 1680,

	-- start with the OPEN screen showing
	startClosed = true,

	-- "auto": play pyro ourselves when the kit does not. "always" or "off" if you want to decide.
	pyro = "auto",

	-- a new show starts with this: beats per minute, length in seconds, number of tracks
	defaults = { bpm = 128, length = 120, tracks = 8 },
}
