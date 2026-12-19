--[[Author:		DieenDieen
	License:	All Rights Reserved
	3.3.5a (WotLK, interface 30300) compatibility rewrite.

	How tracking works:
	  * A mail is only recorded when SendMail() is actually called (by the
	    Blizzard Send button or by another addon such as Postal). Opening the
	    mailbox, reading, taking or returning mail never creates an entry.
	  * The snapshot is taken right after SendMail() is called, while the
	    recipient, money, COD and attachments are still known.
	  * It is written to history only on MAIL_SEND_SUCCESS, and dropped on
	    MAIL_FAILED or when the mailbox closes.
]]

local folder = ... or "MailOutbox"

local packedtitle = "MailOutbox"
local title       = "Mail Outbox"
local version     = (GetAddOnMetadata and GetAddOnMetadata(folder, "Version")) or ""

local core = LibStub("AceAddon-3.0"):NewAddon(packedtitle, "AceConsole-3.0", "AceHook-3.0", "AceEvent-3.0")
MO = core -- kept for backwards compatibility with anything that referenced MO

local AceGUI           = LibStub("AceGUI-3.0")
local MOScrollingTable = LibStub("ScrollingTable")

local ATTACHMENTS_MAX = ATTACHMENTS_MAX_SEND or 12
local ROW_HEIGHT      = 16

-- Mails handed to SendMail() and waiting for MAIL_SEND_SUCCESS / MAIL_FAILED.
local pending = {}

---------------------------------------------------------------------------
-- Options
---------------------------------------------------------------------------

local defaults = {
	version = 1,
	COD     = { Zero = false, Graphics = true },
	Gold    = { Zero = false, Graphics = true },
	History = { Enabled = true },
}

-- Fill in any missing option without overwriting what the user has set.
local function ApplyDefaults(target, source)
	for k, v in pairs(source) do
		if type(v) == "table" then
			if type(target[k]) ~= "table" then target[k] = {} end
			ApplyDefaults(target[k], v)
		elseif target[k] == nil then
			target[k] = v
		end
	end
end

local function GetOpts(category)
	return (mooptions and mooptions[category]) or defaults[category]
end

local moconfig = {
	name    = packedtitle,
	handler = core,
	type    = "group",
	get     = "GetOption",
	set     = "SetOption",
	args = {
		COD = {
			type = "group", name = "COD settings", order = 1,
			args = {
				Zero     = { type = "toggle", name = "Zero COD gold visible", desc = "Show a zero COD amount in the outgoing mail report", order = 1 },
				Graphics = { type = "toggle", name = "Use graphics",          desc = "Use coin icons for outgoing COD gold",          order = 2 },
			},
		},
		Gold = {
			type = "group", name = "Gold settings", order = 2,
			args = {
				Zero     = { type = "toggle", name = "Zero gold visible", desc = "Show a zero gold amount in the outgoing mail report", order = 1 },
				Graphics = { type = "toggle", name = "Use graphics",      desc = "Use coin icons for outgoing gold",                  order = 2 },
			},
		},
		History = {
			type = "group", name = "History settings", order = 3,
			args = {
				Enabled = { type = "toggle", name = "Tracking enabled", desc = "Store a history of outgoing mails", order = 1 },
				Clear = {
					type = "execute", name = "Clear history", order = 2,
					desc = "Delete every stored outgoing mail",
					confirm = true, confirmText = "Delete the whole Mail Outbox history?",
					func = function() core:ClearHistory() end,
				},
			},
		},
	},
}

function core:GetOption(info)
	local opts = mooptions
	for i = 1, #info - 1 do
		opts = opts and opts[info[i]]
	end
	return opts and opts[info[#info]]
end

function core:SetOption(info, value)
	local opts = mooptions
	for i = 1, #info - 1 do
		if type(opts[info[i]]) ~= "table" then opts[info[i]] = {} end
		opts = opts[info[i]]
	end
	opts[info[#info]] = value
end

---------------------------------------------------------------------------
-- Formatting
---------------------------------------------------------------------------

local function FormatMoney(amount, category)
	amount = amount or 0
	local opts = GetOpts(category)
	if amount <= 0 and not opts.Zero then return "" end
	if opts.Graphics and GetCoinTextureString then
		return GetCoinTextureString(amount)
	end
	-- 1.5g style, without trailing float noise
	local g = amount / 10000
	if g == math.floor(g) then return string.format("%dg", g) end
	return (string.format("%.4f", g):gsub("0+$", "")) .. "g"
end

local function GetItemListString(mail)
	local parts = {}
	for i, item in ipairs(mail.Items or {}) do
		parts[#parts + 1] = (item.Link or item.Name or "?") .. "x" .. (item.Count or 1)
	end
	return table.concat(parts, " ")
end

---------------------------------------------------------------------------
-- Capturing outgoing mail
---------------------------------------------------------------------------

local function SnapshotAttachments()
	local items, byKey = {}, {}
	for index = 1, ATTACHMENTS_MAX do
		-- 3.3.5: name, texture, count, quality
		local name, _, count = GetSendMailItem(index)
		if name then
			local link = GetSendMailItemLink and GetSendMailItemLink(index)
			-- Group by link so items with different enchants/gems/suffixes stay separate
			local key = link or name
			local existing = byKey[key]
			if existing then
				existing.Count = existing.Count + (count or 1)
			else
				local item = { Name = name, Count = count or 1, Link = link or name }
				byKey[key] = item
				items[#items + 1] = item
			end
		end
	end
	return items
end

-- Post-hook of SendMail(recipient, subject, body). Using hooksecurefunc keeps
-- the Blizzard mail path untainted. When this runs, SendMail has just been
-- called and the money/COD/attachments are still set on the send frame.
local function OnSendMail(recipient, subject, body)
	pending[#pending + 1] = {
		Timestamp = date("%Y/%m/%d %H:%M:%S"),
		From      = UnitName("player"),
		Recipient = recipient or "",
		Subject   = subject or "",
		Body      = body or "",
		Cost      = GetSendMailPrice and GetSendMailPrice() or 0,
		Money     = GetSendMailMoney and GetSendMailMoney() or 0,
		COD       = GetSendMailCOD and GetSendMailCOD() or 0,
		Items     = SnapshotAttachments(),
		Valid     = true,
		Version   = 1,
	}
end

local function ReportMail(mail)
	local n = #mail.Items
	local countable = (n == 0) and "no items" or (n == 1 and "1 item" or (n .. " items"))

	local parts = { "to:" .. mail.Recipient, countable }
	local money = FormatMoney(mail.Money, "Gold")
	if money ~= "" then parts[#parts + 1] = money end
	local cod = FormatMoney(mail.COD, "COD")
	if cod ~= "" then parts[#parts + 1] = "COD " .. cod end

	DEFAULT_CHAT_FRAME:AddMessage(mail.Timestamp .. ": (" .. table.concat(parts, ", ") .. ") '" .. mail.Subject .. "'")
	if n > 0 then
		DEFAULT_CHAT_FRAME:AddMessage(GetItemListString(mail))
	end
end

function core:MAIL_SEND_SUCCESS()
	-- Nothing was sent through SendMail(): ignore. This is what used to
	-- create empty entries just from opening the mailbox.
	local mail = table.remove(pending, 1)
	if not mail then return end

	ReportMail(mail)
	if mooptions.History.Enabled then
		MailOutboxHistory[#MailOutboxHistory + 1] = mail
	end
end

function core:MAIL_FAILED()
	-- MAIL_FAILED also fires for failed take/return actions; only drop a
	-- pending send if there is one.
	table.remove(pending, 1)
end

function core:MAIL_CLOSED()
	-- Anything unconfirmed when the mailbox closes was not sent.
	wipe(pending)
end

---------------------------------------------------------------------------
-- History window
---------------------------------------------------------------------------

local historyFrame, historyST, historySearch

local historyCols = {
	{ name = "Date/time", width = 130, defaultsort = "dsc" },
	{ name = "From",      width = 90,  defaultsort = "dsc" },
	{ name = "Recipient", width = 90,  defaultsort = "dsc" },
	{ name = "Subject",   width = 160, defaultsort = "dsc" },
	{ name = "Money",     width = 100, defaultsort = "dsc" },
	{ name = "COD",       width = 100, defaultsort = "dsc" },
	{ name = "#items",    width = 45,  defaultsort = "dsc" },
	{ name = "List",      width = 220, defaultsort = "dsc" },
}

-- Current search text (lowercased, trimmed). Empty means show everything.
local historyFilter = ""

-- Plain (non-pattern) case-insensitive check of one mail against needle.
local function MailMatches(mail, needle)
	local function has(s)
		return s and s ~= "" and string.find(string.lower(tostring(s)), needle, 1, true) ~= nil
	end
	if has(mail.Timestamp) or has(mail.From) or has(mail.Recipient)
		or has(mail.Subject) or has(mail.Body) then
		return true
	end
	for _, item in ipairs(mail.Items or {}) do
		if has(item.Name) or has(item.Link) then return true end
	end
	return false
end

local function BuildHistoryData(needle)
	-- Newest first. Timestamps are "YYYY/MM/DD HH:MM:SS", so they sort
	-- correctly as text; mails sent in the same second keep send order
	-- (later index = newer).
	local order = {}
	for i, mail in ipairs(MailOutboxHistory) do
		if mail.Valid and (needle == "" or MailMatches(mail, needle)) then
			order[#order + 1] = i
		end
	end
	table.sort(order, function(a, b)
		local ta = MailOutboxHistory[a].Timestamp or ""
		local tb = MailOutboxHistory[b].Timestamp or ""
		if ta ~= tb then return ta > tb end
		return a > b
	end)

	local data = {}
	for _, i in ipairs(order) do
		local mail = MailOutboxHistory[i]
		do
			data[#data + 1] = { mail = mail, cols = {
				{ value = mail.Timestamp or "" },
				{ value = mail.From or "" },
				{ value = mail.Recipient or "" },
				{ value = mail.Subject or "" },
				{ value = FormatMoney(mail.Money, "Gold") },
				{ value = FormatMoney(mail.COD, "COD") },
				{ value = #(mail.Items or {}) },
				{ value = GetItemListString(mail) },
			} }
		end
	end
	return data
end

local COL_ITEMCOUNT, COL_LIST = 7, 8

-- Tooltip listing every attachment of the hovered mail (the List column is
-- often too narrow to show them all).
local function ShowItemsTooltip(cellFrame, mail)
	local items = mail.Items or {}
	if #items == 0 then return end

	GameTooltip:SetOwner(cellFrame, "ANCHOR_RIGHT")
	GameTooltip:AddLine("To " .. (mail.Recipient or "?"), 1, 0.82, 0)
	if mail.Subject and mail.Subject ~= "" then
		GameTooltip:AddLine(mail.Subject, 1, 1, 1, true)
	end
	for _, item in ipairs(items) do
		local text = item.Link or item.Name or "?"
		-- Prefix the item icon when the client has the item cached
		local icon = item.Link and select(10, GetItemInfo(item.Link))
		if icon then text = "|T" .. icon .. ":16|t " .. text end
		GameTooltip:AddDoubleLine(text, "x" .. (item.Count or 1), 1, 1, 1, 1, 1, 1)
	end
	GameTooltip:Show()
end

local historyEvents = {
	-- Returning nothing lets lib-st's default row highlight run as well.
	OnEnter = function(rowFrame, cellFrame, data, cols, row, realrow, column)
		if realrow and (column == COL_LIST or column == COL_ITEMCOUNT) then
			local rowdata = data[realrow]
			if rowdata and rowdata.mail then
				ShowItemsTooltip(cellFrame, rowdata.mail)
			end
		end
	end,
	OnLeave = function()
		GameTooltip:Hide()
	end,
}

-- Re-filter and redraw the history rows and the status line.
local function RefreshHistory()
	if not historyFrame then return end
	local data = BuildHistoryData(historyFilter)
	historyST:SetData(data)

	local total = 0
	for _, mail in ipairs(MailOutboxHistory) do
		if mail.Valid then total = total + 1 end
	end
	if historyFilter == "" then
		historyFrame:SetStatusText(total .. " sent mail(s) recorded")
	else
		historyFrame:SetStatusText(#data .. " of " .. total .. " sent mail(s) match")
	end
end

local function ShowHistory()
	-- Build the window once and reuse it: AceGUI recycles frames, but the
	-- ScrollingTable can't be released, so creating one per open leaked frames.
	if not historyFrame then
		local width = 40
		for _, col in ipairs(historyCols) do width = width + col.width end
		local height = 480

		local f = AceGUI:Create("Frame")
		f:SetTitle("Mail Outbox history")
		f:SetLayout("Fill")
		f:SetWidth(width)
		f:SetHeight(height)
		f:SetCallback("OnClose", function(widget) widget.frame:Hide() end)

		-- header ~60px, status bar ~45px
		-- header ~70px (search row + table header), status bar ~45px
		local rows = math.max(5, math.floor((height - 70 - 45) / ROW_HEIGHT) - 1)
		local st = MOScrollingTable:CreateST(historyCols, rows, ROW_HEIGHT, nil, f.frame)
		st.frame:SetPoint("TOPLEFT",     f.frame, "TOPLEFT",     15, -68)
		st.frame:SetPoint("BOTTOMRIGHT", f.frame, "BOTTOMRIGHT", -15, 45)

		-- false: keep lib-st's existing OnClick (header sorting / selection)
		st:RegisterEvents(historyEvents, false)

		-- Search box in the strip between the title and the table, centered
		-- as a group (label + box). The +29 offset compensates for the label
		-- sitting to the left of the box.
		local search = CreateFrame("EditBox", "MailOutboxSearchBox", f.frame, "InputBoxTemplate")
		search:SetSize(200, 20)
		search:SetPoint("TOP", f.frame, "TOP", 29, -30)

		local label = f.frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		label:SetPoint("RIGHT", search, "LEFT", -8, 0)
		label:SetText("Search:")
		-- Keep the box above the table's frames so they can't cover it
		search:SetFrameLevel(st.frame:GetFrameLevel() + 10)
		search:SetAutoFocus(false)
		search:SetMaxLetters(100)
		search:SetScript("OnTextChanged", function(self)
			historyFilter = string.lower(strtrim(self:GetText() or ""))
			RefreshHistory()
		end)
		search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
		search:SetScript("OnEscapePressed", function(self)
			self:SetText("") -- OnTextChanged clears the filter and refreshes
			self:ClearFocus()
		end)

		historyFrame, historyST = f, st
		historySearch = search
	end

	-- Always open newest-first: drop any column sort left from a header click
	-- (clicking a header still sorts while the window is open).
	for _, col in ipairs(historyCols) do col.sort = nil end
	-- The search text is kept between openings; re-apply it to the fresh data.
	RefreshHistory()
	historyFrame.frame:Show()
	historyFrame:Show()
end

local function ToggleHistory()
	if historyFrame and historyFrame.frame:IsShown() then
		historyFrame.frame:Hide()
	else
		ShowHistory()
	end
end

---------------------------------------------------------------------------
-- "History" tab at the bottom of the mailbox window
---------------------------------------------------------------------------

local outboxTab

local function CreateMailFrameTab()
	if outboxTab or not MailFrame or not MailFrameTab2 then return end

	-- Same template as the Inbox / Send Mail tabs. It is deliberately not
	-- added to MailFrame.numTabs, so Blizzard's tab switching never touches
	-- it and it always looks like an unselected tab.
	local tab = CreateFrame("Button", "MailOutboxMailFrameTab", MailFrame, "CharacterFrameTabButtonTemplate")
	tab:SetID(3)
	tab:SetText("History")
	tab:SetPoint("LEFT", MailFrameTab2, "RIGHT", -8, 0)
	PanelTemplates_TabResize(tab, 0)
	PanelTemplates_DeselectTab(tab)

	tab:SetScript("OnClick", function()
		PlaySound("igCharacterInfoTab")
		ToggleHistory()
	end)
	tab:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Mail Outbox history", 1, 1, 1)
		GameTooltip:AddLine("Show the mail you've sent. Also /mo", nil, nil, nil, true)
		GameTooltip:Show()
	end)
	tab:SetScript("OnLeave", function() GameTooltip:Hide() end)

	outboxTab = tab
end

function core:ClearHistory()
	wipe(MailOutboxHistory)
	RefreshHistory()
	self:Print("History cleared.")
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------

function core:OnInitialize()
	-- SavedVariables are loaded before OnInitialize runs
	if type(MailOutboxHistory) ~= "table" then MailOutboxHistory = {} end
	if type(mooptions) ~= "table" then mooptions = {} end
	ApplyDefaults(mooptions, defaults)

	-- Remove the blank entries older versions logged just from opening the
	-- mailbox (a real mail always has a recipient).
	local removed = 0
	for i = #MailOutboxHistory, 1, -1 do
		local mail = MailOutboxHistory[i]
		if type(mail) ~= "table" or not mail.Recipient or mail.Recipient == "" then
			table.remove(MailOutboxHistory, i)
			removed = removed + 1
		end
	end
	if removed > 0 then
		self:Print(("Removed %d empty history entries left by an older version."):format(removed))
	end

	self:RegisterChatCommand("mailoutbox", "SlashCommand")
	self:RegisterChatCommand("mo", "ShortSlashCommand")
	LibStub("AceConfig-3.0"):RegisterOptionsTable(packedtitle, moconfig)
	self.optionsFrame = LibStub("AceConfigDialog-3.0"):AddToBlizOptions(packedtitle, title)
end

local hooked = false
function core:OnEnable()
	if not hooked then -- hooksecurefunc can't be undone, so only hook once
		hooksecurefunc("SendMail", OnSendMail)
		hooked = true
	end
	CreateMailFrameTab()
	self:RegisterEvent("MAIL_SEND_SUCCESS")
	self:RegisterEvent("MAIL_FAILED")
	self:RegisterEvent("MAIL_CLOSED")
end

-- /mo on its own opens the history window; /mo <command> works like /mailoutbox
function core:ShortSlashCommand(input)
	if strtrim(input or "") == "" then
		ShowHistory()
	else
		self:SlashCommand(input)
	end
end

function core:SlashCommand(input)
	input = strlower(strtrim(input or ""))
	if input == "history" then
		ShowHistory()
	elseif input == "config" or input == "options" then
		InterfaceOptionsFrame_OpenToCategory(self.optionsFrame)
	elseif input == "clear" then
		self:ClearHistory()
	else
		self:Print(title .. " " .. version .. " is running.")
		self:Print("/mo or /mailoutbox history - show sent mail history")
		self:Print("/mailoutbox config - open options")
		self:Print("/mailoutbox clear - delete history")
	end
end
