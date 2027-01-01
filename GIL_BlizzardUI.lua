-----------------------
-- BLIZZARD UI HOOKS --
-----------------------

local addonName, addon 	= ...
local L = addon.L -- localization entries
local V = addon.V -- shared variables
local M = addon.M -- shared methods

--------------------
-- LFG TOOL HACKS --
--------------------

local lfgCache      = {}
local LFG_CACHE_TTL = 5

function M.GIL_GetPlaystyleString (playstyle, activityInfo)

	if activityInfo and playstyle ~= (0 or nil) and C_LFGList.GetLfgCategoryInfo(activityInfo.categoryID).showPlaystyleDropdown then
		local typeStr
		
		if activityInfo.isMythicPlusActivity then
			typeStr = "GROUP_FINDER_PVE_PLAYSTYLE"
		elseif activityInfo.isRatedPvpActivity then
			typeStr = "GROUP_FINDER_PVP_PLAYSTYLE"
		elseif activityInfo.isCurrentRaidActivity then
			typeStr = "GROUP_FINDER_PVE_RAID_PLAYSTYLE"
		elseif activityInfo.isMythicActivity then
			typeStr = "GROUP_FINDER_PVE_MYTHICZERO_PLAYSTYLE"
		end
    
		return typeStr and _G[typeStr .. tostring(playstyle)] or nil
	else
		return nil
	end
end

function M.GIL_LFG_Refresh()
	wipe(lfgCache)

	if V.lfgToolType == "browse" then
		local sb	= LFGBrowseFrame and LFGBrowseFrame:IsShown() and LFGBrowseFrame.ScrollBox
		local f		= LFGBrowseFrame

		if f and f:IsShown() then
			for _, fn in ipairs({ "UpdateResultList", "UpdateResults" }) do
				if type(f[fn]) == "function" then f[fn](f) break end
			end
		end

		if sb and sb.ForEachFrame then sb:ForEachFrame(function (row) M.GIL_LFG_Update(row, true) end) end

		return
	end

	if LFGListFrame and LFGListFrame.SearchPanel ~= nil and LFGListFrame.SearchPanel:IsShown()
		and type(LFGListSearchPanel_UpdateResults) == "function" then
		if type(LFGListSearchPanel_UpdateResultList) == "function" then
			LFGListSearchPanel_UpdateResultList(LFGListFrame.SearchPanel)
		end

		LFGListSearchPanel_UpdateResults(LFGListFrame.SearchPanel)
	end
end

local function LFGGroupHits (resultID)
	-- Ignored players found in an LFG search result (leader and members), cached briefly per result

	local now = GetTime()
	local c   = lfgCache[resultID]

	if c and now - c.t < LFG_CACHE_TTL then return c.hits, c.notes end

	local hits  = {}
	local notes = {}
	local info  = C_LFGList.GetSearchResultInfo(resultID)

	if info then
		local seen = {}

		local function check (rawName)
			if type(rawName) ~= "string" or rawName == "" then return end
			if issecretvalue and issecretvalue(rawName) then return end

			local name = M.Proper(M.addServer(rawName))

			if seen[name] then return end
			seen[name] = true

			local idx = M.hasGlobalIgnored(name)

			local nIdx = M.GIL_NoteFind and M.GIL_NoteFind(name)
			local nEnt = nIdx and GlobalIgnoreDB.playerNotes and GlobalIgnoreDB.playerNotes[nIdx]

			if nEnt then
				notes[#notes + 1] = { name = name, note = nEnt.note, kos = nEnt.kos, standing = nEnt.standing }
			end

			if idx > 0 then
				hits[#hits + 1] = { name = name, idx = idx }
			elseif M.hasGuildIgnored(name) then
				hits[#hits + 1] = { name = name, guild = M.GetPlayerGuild(name) }
			end
		end

		check(info.leaderName)

		if C_LFGList.GetSearchResultLeaderInfo then
			local ok, p = pcall(C_LFGList.GetSearchResultLeaderInfo, resultID)

			if ok then check(type(p) == "table" and p.name or p) end
		end

		if C_LFGList.GetSearchResultPlayerInfo then
			for i = 1, info.numMembers or 40 do
				local ok, p = pcall(C_LFGList.GetSearchResultPlayerInfo, resultID, i)

				if not ok or p == nil then break end

				check(type(p) == "table" and p.name or p)
			end
		end
	end

	lfgCache[resultID] = { t = now, hits = hits, notes = notes }

	return hits, notes
end

local function LFGFaction()
	if V.wowIsRetail == true then return nil end

	local f = UnitFactionGroup("player")

	return (f and f ~= "") and f or nil
end

local function LFGLeaderMenu (resultID)

	local info   = resultID and C_LFGList.GetSearchResultInfo(resultID)
	local leader = info and info.leaderName

	if type(leader) ~= "string" or leader == "" or (issecretvalue and issecretvalue(leader)) then return end

	local target = M.Proper(M.addServer(leader))

	M.GIL_ContextMenu(UIParent,
		function (owner, root)
			root:CreateTitle(format(L["RCM_7"], target))
			root:CreateDivider()
			root:CreateButton((M.hasGlobalIgnored(target) > 0) and L["RCM_4"] or L["RCM_6"],
				function ()
					C_FriendList.AddOrDelIgnore(M.addServer(target))
					M.GILUpdateUI(true)
				end)
			root:CreateButton(M.GIL_NoteFind(target) and L["NOTE_14"] or L["NOTE_1"],
				function () M.GIL_NoteAddName(M.addServer(target), nil, LFGFaction()) end)
			root:CreateButton(L["NOTE_48"],
				function () M.GIL_NoteAddSpammer(M.addServer(target), LFGFaction()) end)
			root:CreateDivider()
			root:CreateButton(L["RCM_5"], function () end)
		end
	)
end

local LFGUpdateButton

function M.GIL_LFG_RowClick (self, button)
	if button == "LeftButton" and self.resultID then
		V.lfgClicked = self.resultID
	end

	LFGUpdateButton()
end

local function LFGParts()
	return LFGBrowseFrame, LFGBrowseFrame and LFGBrowseFrame.SendMessageButton
end

local function LFGSelected()
	local f   = LFGParts()
	local sel = (f and f.selectedResult) or V.lfgClicked

	if sel and C_LFGList.HasSearchResultInfo(sel) then return sel end
end

-- Follow the Send Message button, Blizzard enables it only while a group is selected
LFGUpdateButton = function ()
	local b = V.lfgButton

	if not b then return end

	local _, anchor = LFGParts()

	if anchor then
		b:SetEnabled(anchor:IsEnabled() and true or false)
	else
		b:SetEnabled(LFGSelected() ~= nil)
	end
end

local function LFGCreateButton()
	-- Addd GIL button to UI for clients that can't support right click menu without potential taint
	
	if V.lfgButton or V.lfgToolType ~= "browse" then return end

	local frame, anchor = LFGParts()

	if not frame then return end

	local b = CreateFrame("Button", "GILLFGButton", frame, "UIPanelButtonTemplate")
	
	local bWidth = 94
	if V.wowIsForever == true then bWidth = 110 end
	b:SetSize(bWidth, anchor and anchor:GetHeight() or 22)
	b:SetText(L["LFG_6"])

	if anchor then
		b:SetPoint("LEFT", anchor, "RIGHT", 8, 0)
	else
		b:SetPoint("BOTTOM", frame, "BOTTOM", 0, 12)
	end

	b:SetScript("OnClick", function ()
		local sel = LFGSelected()

		if sel then LFGLeaderMenu(sel) end
	end)

	V.lfgButton = b

	if anchor then
		anchor:HookScript("OnEnable", LFGUpdateButton)
		anchor:HookScript("OnDisable", LFGUpdateButton)
	end

	LFGUpdateButton()
end

-- Is the group leader ignored (global or guild ignore)?
local function LFGLeaderIgnored (info)
	local leader = info and info.leaderName

	if type(leader) ~= "string" or leader == "" or (issecretvalue and issecretvalue(leader)) then return false end

	leader = M.Proper(M.addServer(leader))

	return M.hasGlobalIgnored(leader) > 0 or (M.hasGuildIgnored(leader) and true or false)
end

function M.GIL_LFG_Update (self, refresh)
	-- Refresh is true when called from our own redraw

	LFGCreateButton()
	LFGUpdateButton()

	if not self.GILClick then
		self.GILClick = true
		self:HookScript("OnClick", M.GIL_LFG_RowClick)
	end

	if not self.resultID or not C_LFGList.HasSearchResultInfo(self.resultID) then return end

	local hits, notes = LFGGroupHits(self.resultID)

	-- Blizzard resets the name color on every update, so only the ignored leaders need coloring
	
	if self.Name and LFGLeaderIgnored(C_LFGList.GetSearchResultInfo(self.resultID)) then
		if not self.GILRed then
			self.GILRed  = true
			self.GILOrig = { self.Name:GetTextColor() }
		end

		self.Name:SetTextColor(RED_FONT_COLOR.r, RED_FONT_COLOR.g, RED_FONT_COLOR.b)
	elseif self.Name and self.GILRed then
		self.GILRed = nil

		if refresh and self.GILOrig then self.Name:SetTextColor(unpack(self.GILOrig)) end
	end

	if (#hits > 0 or #notes > 0) and self.Name then
		local fs = self.GILWarn

		if not fs then
			fs = self:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
			fs:SetText(L["LFG_1"])
			fs:SetWordWrap(false)
			self.GILWarn = fs
		end

		local c = ChatTypeInfo and ChatTypeInfo["SYSTEM"]

		fs:SetTextColor(c and c.r or 1, c and c.g or 1, c and c.b or 0)

		-- May need some version specific adjustments here
		
		fs:ClearAllPoints()
		fs:SetWidth(0)
		fs:SetJustifyH("RIGHT")
		--fs:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -12, 6)
		fs:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -12, 0)
		fs:Show()
		
	elseif self.GILWarn then
		self.GILWarn:Hide()
	end
end

local TIP_MAX      = 8    -- Max entries in our tooltip before "+X more"
local TIP_NOTE_MAX = 160  -- Max characters of a note when dispalying in tooltip
local TIP_BLUE     = { 0.41, 0.8, 0.94 }
local TIP_GREEN    = { 0.25, 1, 0.25 }

local gilTip

local function GetGILTip (parent)
	if not gilTip then
		gilTip = CreateFrame("GameTooltip", "GILLFGTooltip", UIParent, "GameTooltipTemplate")
		gilTip:SetFrameStrata("TOOLTIP")
	end

	if not parent.GILHooked then
		parent.GILHooked = true
		parent:HookScript("OnHide", function () gilTip:Hide() end)
	end

	return gilTip
end

local TIP_WRAP_WIDTH = 300
local TIP_INDENT      = "   "
local measure

local function WrapNote (tip, text)
	-- Create our own note wrapping so we can carry over the indent and look pretty
	
	if not measure then
		measure = tip:CreateFontString(nil, "ARTWORK", "GameTooltipText")
		measure:Hide()
	end

	local function Width (str)
		measure:SetText(TIP_INDENT .. str)
		return measure:GetStringWidth()
	end

	local lines, line = {}, ""

	local function Push (word)
		local try = (line == "") and word or (line .. " " .. word)

		if line == "" or Width(try) <= TIP_WRAP_WIDTH then
			line = try
		else
			lines[#lines + 1] = line
			line = word
		end
	end

	for word in string.gmatch(text, "%S+") do
		if Width(word) > TIP_WRAP_WIDTH then
			-- A single long word (or text with no spaces): break it between characters
			for ch in string.gmatch(word, "[%z\1-\127\194-\244][\128-\191]*") do
				if line ~= "" and Width(line .. ch) > TIP_WRAP_WIDTH then
					lines[#lines + 1] = line
					line = ch
				else
					line = line .. ch
				end
			end
		else
			Push(word)
		end
	end

	if line ~= "" then lines[#lines + 1] = line end

	return lines
end

local function TipNote (tip, text, color)
	color = color or TIP_BLUE
	text  = tostring(text or "")

	if text == "" then return end

	if #text > TIP_NOTE_MAX then text = string.sub(text, 1, TIP_NOTE_MAX) .. "..." end

	for _, line in ipairs(WrapNote(tip, text)) do
		tip:AddLine(TIP_INDENT .. line, color[1], color[2], color[3])
	end
end

local function TipHeader (tip, text)
	tip:AddLine(text, 1, 0.82, 0)

	local fs = _G[tip:GetName() .. "TextLeft" .. tip:NumLines()]

	if fs and GameTooltipHeaderText then fs:SetFontObject(GameTooltipHeaderText) end
end

local function TipMore (tip, count)
	if count > TIP_MAX then
		tip:AddLine("+" .. (count - TIP_MAX) .. " more", 0.6, 0.6, 0.6)
	end
end

function M.GIL_LFG_Tooltip (tooltip, resultID)
	if type(resultID) ~= "number" then resultID = tooltip.resultID end

	local tip = GetGILTip(tooltip)

	if not resultID or not C_LFGList.HasSearchResultInfo(resultID) then
		tip:Hide()
		return
	end

	local hits, notes = LFGGroupHits(resultID)

	if #hits == 0 and #notes == 0 then
		tip:Hide()
		return
	end

	tip:SetOwner(tooltip, "ANCHOR_NONE")
	tip:ClearLines()

	if #hits > 0 then
		TipHeader(tip, L["LFG_2"])
		tip:AddLine(" ")

		for i = 1, math.min(#hits, TIP_MAX) do
			local h = hits[i]

			if i > 1 then tip:AddLine(" ") end

			tip:AddLine(M.removeServer(h.name, true) or h.name, 1, 1, 1)

			if h.guild then
				TipNote(tip, format(L["LFG_4"], h.guild), TIP_GREEN)
			else
				TipNote(tip, h.note or (h.idx and GlobalIgnoreDB.notes[h.idx]))
			end
		end

		TipMore(tip, #hits)
	end

	if #notes > 0 then
		if #hits > 0 then tip:AddLine(" ") end

		TipHeader(tip, L["LFG_3"])
		tip:AddLine(" ")

		for i = 1, math.min(#notes, TIP_MAX) do
			local n    = notes[i]
			local name = M.removeServer(n.name, true) or n.name

			if n.kos then name = name .. " |cffff2020(" .. L["NOTE_22"] .. ")" end

			local st = M.GIL_NoteStandingText and M.GIL_NoteStandingText(n.standing)

			if st then name = name .. " " .. st end

			if i > 1 then tip:AddLine(" ") end

			tip:AddLine(name, 1, 1, 1)
			TipNote(tip, n.note)
		end

		TipMore(tip, #notes)
	end

	tip:SetMinimumWidth(220)
	tip:Show()
	tip:ClearAllPoints()

	local right = tooltip:GetRight() or 0

	if right + tip:GetWidth() + 4 > UIParent:GetRight() then
		tip:SetPoint("TOPRIGHT", tooltip, "TOPLEFT", -2, 0)
	else
		tip:SetPoint("TOPLEFT", tooltip, "TOPRIGHT", 2, 0)
	end
end

-- Group titles andj descriptions are protected so we can't read them (grrr)
-- Remove groups created by ignored players or LFG-excluded notres from the list before it is drawn

local function LFGLeaderSpammer (info)

	local notes  = GlobalIgnoreDB.playerNotes
	local leader = info and info.leaderName

	if not notes or #notes == 0 then return false end
	if type(leader) ~= "string" or leader == "" or (issecretvalue and issecretvalue(leader)) then return false end

	local idx = M.GIL_NoteFind(M.Proper(M.addServer(leader)))

	return idx ~= nil and notes[idx] ~= nil and notes[idx].hideLFG == true
end

local function LFGShouldHide (resultID, hideIgnored)
	local info = C_LFGList.GetSearchResultInfo(resultID)

	return (hideIgnored and LFGLeaderIgnored(info)) or LFGLeaderSpammer(info)
end

function M.GIL_LFG_Filter (results)
	-- Runs after Blizzard sorts the results, removing entries here removes from list

	if type(results) ~= "table" then return end

	local hideIgnored = GlobalIgnoreDB.lfgHideIgnored == true
	local notes       = GlobalIgnoreDB.playerNotes

	if not hideIgnored and (not notes or #notes == 0) then return end

	local total = #results
	local kept  = 0

	for i = 1, total do
		local id = results[i]

		if not LFGShouldHide(id, hideIgnored) then
			kept = kept + 1
			results[kept] = id
		end
	end

	for i = total, kept + 1, -1 do
		results[i] = nil
	end
end

function M.GIL_LFG_ApplicantMenu(owner, root, contextData)
	if not owner or not owner.resultID then return end
	
	local info = C_LFGList.GetSearchResultInfo(owner.resultID);
	
	if not info.leaderName or info.leaderName == "" then return end
	
	local target = M.Proper(M.addServer(info.leaderName))
	local text   = ""
	
	if (M.hasGlobalIgnored(target) > 0) then
		text = L["RCM_4"]				
	else
		text = L["RCM_6"]
	end	
	
	local leaderText = format(L["RCM_7"], target)
	
	root:CreateDivider()
	root:CreateTitle(leaderText)
	root:CreateButton(text,
		function(owner, root, contextData)
			C_FriendList.AddOrDelIgnore(M.addServer(info.leaderName))
			M.GILUpdateUI(true)
		end)
	root:CreateButton(M.GIL_NoteFind(target) and L["NOTE_14"] or L["NOTE_1"],
		function () M.GIL_NoteAddName(target, nil, LFGFaction()) end)
	root:CreateButton(L["NOTE_48"],
		function () M.GIL_NoteAddSpammer(target, LFGFaction()) end)
end

---------------------
-- UNIT MENU HACKS --
---------------------

function M.GIL_IsGamepadActive()
	-- Need to get the UI enabled status but I can't figure out where
	-- Tried C_GamePad.IsEnabled but it doesnt match the UI setting so always return false for now at the risk of
	-- taint due to Blizzard gamepad UI bugs.  We err on the side that most people don't play with a gamepad

	return false
end

local function GetMenuName (contextData)
	local name, server = contextData.name, contextData.server

	if type(name) ~= "string" or name == "" then return nil end
	if issecretvalue and (issecretvalue(name) or issecretvalue(server)) then return nil end

	if type(server) == "string" and server ~= "" and not string.find(name, "-", 1, true) then
		name = name .. "-" .. server
	end

	return name
end

function M.GIL_UnitMenuPlayer (owner, root, contextData)
	if M.GIL_IsGamepadActive() then return end
	if not contextData then return end

	local unit   = contextData.unit
	local lineID = contextData.lineID
	local target

	if unit then
		if not UnitExists(unit) or not UnitIsPlayer(unit) then return end

		target = M.GetUnitFullName(unit)
	else
		target = GetMenuName(contextData)
	end

	if not target then return end

	target = M.Proper(M.addServer(target), true)

	local text = ""

	if (M.hasGlobalIgnored(M.addServer(target)) > 0) then
		text = L["RCM_4"]
	else
		text = L["RCM_6"]
	end

	if not InCombatLockdown() then
		root:CreateDivider()
		root:CreateTitle("Global Ignore Menu")
	end
	root:CreateButton(text,
		function(owner, root, contextData)
			C_FriendList.AddOrDelIgnore(M.addServer(target))
			M.GILUpdateUI(true)
		end)
	root:CreateButton((M.GIL_NoteFind(target) and L["NOTE_14"]) or L["NOTE_1"],
		function(owner, root, contextData)
			if not M.GIL_NoteAddUnit(unit) then
				M.GIL_NoteAddName(M.addServer(target))
			end
		end)

	if lineID then
		root:CreateButton(L["BUT_17"],
			function(owner, root, contextData)
				local text = C_ChatInfo.GetChatLineText(lineID)

				if type(text) == "string" and not (issecretvalue and issecretvalue(text)) then
					local f = M.GIL_ShowDialog({
						key        = "chatcopy",
						text       = L["BUT_18"],
						editBox    = true,
						editText   = (string.gsub(text, "|", "||")), -- show escape codes literally
						maxLetters = 0,
						button1    = OKAY,
					})

					if f and f.edit then
						f.edit:SetFocus()
						f.edit:HighlightText()
					end
				end
			end)

		root:CreateButton(L["BUT_19"],
			function(owner, root, contextData)
				local text = C_ChatInfo.GetChatLineText(lineID)

				if type(text) == "string" and not (issecretvalue and issecretvalue(text)) then
					-- Drop the "[Name]:" prefix so only the message is tested
					text = string.match(text, "|Hplayer:[^|]*|h%[[^%]]*%]|h:?%s*(.*)$") or text

					if not M.GIL_SetFilterTest(text) then
						M.ShowMsg(L["BUT_20"])
					end
				end
			end)
	end

	if unit and M.GIL_GuildMenuUnit then
		M.GIL_GuildMenuUnit(root, unit)
	end
end

-----------------------
-- ADDON COMPARTMENT --
-----------------------

function GIL_CompartmentFunction()
	M.GIL_GUI()
end

--------------
-- UI HOOKS --
--------------

function M.GIL_HookFunctions()
	-- /script Menu.PrintOpenMenuTags()
	
	local hasMenu = Menu ~= nil and Menu.ModifyMenu ~= nil
	
	if GlobalIgnoreDB.useLFGHacks == true then
		local update, leave, sort, tip, tipFunc

		if V.lfgToolType == "browse" then
			update, leave, sort = "LFGBrowseSearchEntry_Update", "LFGBrowseSearchEntry_OnLeave", "LFGBrowseUtil_SortSearchResults"
			tip     = "LFGBrowseSearchEntryTooltip_UpdateAndShow"
			tipFunc = M.GIL_LFG_Tooltip -- (tooltip, resultID)
		else
			update, leave, sort = "LFGListSearchEntry_Update", "LFGListSearchEntry_OnLeave", "LFGListUtil_SortSearchResults"
			tip     = "LFGListSearchEntry_OnEnter"
			tipFunc = function (entry) M.GIL_LFG_Tooltip(GameTooltip, entry.resultID) end
		end

		local function HookLFG()
			if update and type(_G[update]) == "function" then hooksecurefunc(update, M.GIL_LFG_Update) end
			if sort   and type(_G[sort])   == "function" then hooksecurefunc(sort,   M.GIL_LFG_Filter) end
			if tip    and type(_G[tip])    == "function" then hooksecurefunc(tip,    tipFunc) end

			if leave and type(_G[leave]) == "function" then
				hooksecurefunc(leave, function () if GILLFGTooltip then GILLFGTooltip:Hide() end end)
			end
		end

		if V.lfgToolType == "browse" and not _G[update] then
			-- The game loads this tool on demand, after a login that can be later than our startup
			EventUtil.ContinueOnAddOnLoaded("Blizzard_GroupFinder_VanillaStyle", HookLFG)
		else
			HookLFG()
		end
	end

	if GlobalIgnoreDB.useLFGHacks == true and V.lfgToolType == "list" then
		if hasMenu then
			Menu.ModifyMenu("MENU_LFG_FRAME_SEARCH_ENTRY", M.GIL_LFG_ApplicantMenu)
		end
	end
	
	if GlobalIgnoreDB.useUnitHacks == true and hasMenu and not M.GIL_IsGamepadActive() then
		Menu.ModifyMenu("MENU_UNIT_ENEMY_PLAYER", M.GIL_UnitMenuPlayer)
		Menu.ModifyMenu("MENU_UNIT_PLAYER", M.GIL_UnitMenuPlayer)
		Menu.ModifyMenu("MENU_UNIT_PARTY", M.GIL_UnitMenuPlayer)
		Menu.ModifyMenu("MENU_UNIT_RAID_PLAYER", M.GIL_UnitMenuPlayer)
		Menu.ModifyMenu("MENU_UNIT_FRIEND", M.GIL_UnitMenuPlayer)
	end
end
