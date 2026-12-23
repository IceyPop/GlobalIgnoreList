------------------------------
-- GLOBAL IGNORE PUBLIC API --
------------------------------

-- The purpose of this is to provide other add-on authors the ability to pull read-only information about people on ignore
-- or player notes and the various attributes such as notes, kill-on-sight status, and so on.

-- DOCUMENTATION:

-- Note: When passing a name behavior depends on version of WoW due to Forever not really having servers.

-- For Forever: The full name is passed and the API assumes "current player's region" when checking Global Ignore
-- For all other versions: Name-server should be passed, and if server is not passed the player's current server
--   is assumed.

-- Initialization and version sanity check:
--
--   local API = _G.GlobalIgnoreAPI
--   if API and API.version >= 1 then ... end

-- FUNCTIONS:

--   function API.IsIgnored(name)
--     Returns ignored (boolean), note (string or nil), source ("player", "guild" or "server"), guildName (when guild ignored only)
--     "note" is the reason saved with a player ignore. Guild and server ignores have no notes.
--
--   function API.GetPlayerNote(name [, out])
--     Returns nil when the player has no player note, otherwise a table (out, if passed, is filled in and returned so
--     lists that redraw often do not have to create a table per call):
--       note     string   the note text
--       standing string   "avoid", "poor", "neutral", "good" or "friend" (nil = none)
--       kos      boolean  Kill-on-Sight status flag
--       hideLFG  boolean  hide LFG groups created by this player flag
--       faction  string   "Alliance", "Horde", "Neutral" or "Unknown"
--       date     string   the day the note was created <ex: 20 Dec 2026 or date("%d %b %Y")>
--
-- DYNAMIC CHANGE NOTIFICATION EVENT:

--   EventRegistry:RegisterCallback("GlobalIgnoreAPI.Changed", func, owner)
--     fires after the ignore list or the player notes have changed.

local addonName, addon = ...
local M = addon.M

local API = { version = 1 }

_G.GlobalIgnoreAPI = API

local function Resolve (name)
	if type(name) ~= "string" or name == "" then return nil end
	if issecretvalue and issecretvalue(name) then return nil end
	if not GlobalIgnoreDB then return nil end

	return M.Proper(M.addServer(name))
end

function API.IsIgnored (name)
	local key = Resolve(name)

	if not key then return false end

	local idx = M.hasGlobalIgnored(key)

	if idx > 0 then
		local note = GlobalIgnoreDB.notes and GlobalIgnoreDB.notes[idx]

		if type(note) ~= "string" or note == "" then note = nil end

		return true, note, "player"
	end

	if M.hasGuildIgnored and M.hasGuildIgnored(key) then
		return true, nil, "guild", M.GetPlayerGuild and M.GetPlayerGuild(key) or nil
	end

	local server = M.getServer(key)

	for i = 1, #GlobalIgnoreDB.ignoreList do
		if GlobalIgnoreDB.typeList[i] == "server" and GlobalIgnoreDB.ignoreList[i] == server then
			return true, nil, "server"
		end
	end

	return false
end

function API.GetPlayerNote (name, out)
	local key = Resolve(name)

	if not key or not M.GIL_NoteFind then return nil end

	local idx   = M.GIL_NoteFind(key)
	local notes = GlobalIgnoreDB.playerNotes
	local entry = idx and notes and notes[idx]

	if not entry then return nil end

	out = out or {}

	out.note     = entry.note or ""
	out.standing = entry.standing
	out.kos      = entry.kos == true
	out.hideLFG  = entry.hideLFG == true
	out.faction  = entry.faction or "Unknown"
	out.date     = entry.date

	return out
end

if type(M.GIL_LFG_Refresh) == "function" and EventRegistry and EventRegistry.TriggerEvent then
	hooksecurefunc(M, "GIL_LFG_Refresh", function ()
		EventRegistry:TriggerEvent("GlobalIgnoreAPI.Changed")
	end)
end
