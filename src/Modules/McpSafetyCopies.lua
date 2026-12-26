-- Path of Building
--
-- Module: MCP Safety Copies
-- Copies of the open build the local MCP server (Modules/McpServer) keeps while it runs, so that a change made through
-- it, a crash or a restart can be taken back: one before a tool changes the build, one before a tool replaces unsaved
-- changes with another build, and one every few minutes while there are unsaved changes.
--
-- A copy is a build file of its own in the builds folder, where the build list shows it:
-- "MCP safety copies/<the build's folder and name>/2026-12-26 16.11.30.xml". It ends with a comment that marks it and
-- names its build. Path of Building leaves comments out when it saves, so a copy the user saved over is the user's own
-- build: it is never deleted here, and opens as any other.
--
local t_insert = table.insert
local s_format = string.format

local M = { }

-- Modules/BuildListHelpers knows this name too.
local FOLDER = "MCP safety copies/"
-- Where builds without a file have their copies; the others have the folder their file has in the builds folder.
local UNSAVED_FOLDER = "(not saved yet)/"
-- How many copies of each build stay.
local KEEP = 20
local EVERY_MS = 5 * 60 * 1000

-- The comment at a copy's end: file="Leveling/My Witch.xml", or name="My Witch" for a build without a file.
local MARK = '<!-- MCP safety copy of %s="%s" -->'
local MARK_PATTERN = '<!%-%- MCP safety copy of (%l+)="(.-)" %-%->%s*$'
-- The end of a file that surely holds its mark.
local MARK_BYTES = 1024

local Copies = { }
Copies.__index = Copies

--- Keeps the copies of the build open in the window.
--- @param deps table Overrides for tests: clock (ms), time (the time of day, as os.time)
function M.New(deps)
	return setmetatable({
		deps = deps or { },
		-- When each opened build had its last copy, by its Items tab: opening a build makes new tabs.
		madeAt = setmetatable({ }, { __mode = "k" }),
	}, Copies)
end

-- The build open in the window, or nil while it shows the build list.
local function openBuild()
	local build = main.modes["BUILD"]
	return main.mode == "BUILD" and build.targetVersion and build.spec and build or nil
end

-- The build's text as a save writes it. Composing it switches off the Notes tab's colour codes and counts the tree's
-- search as saved, which the user would notice: both are put back.
local function composed(build)
	local notes, viewer = build.notesTab, build.treeTab.viewer
	local shown, text, search = notes.showColorCodes, notes.controls.edit.buf, viewer.searchStrSaved
	local ran, xml = pcall(build.SaveDB, build, "safety copy")
	viewer.searchStrSaved = search
	notes:SetShowColorCodes(shown)
	notes.controls.edit.buf = text
	if not ran then
		error(xml, 0)
	end
	return xml
end

-- What a build's text holds besides how it is looked at: the tab shown, the tree's position and search, and the Calcs
-- tab's folded sections.
local function contents(xml)
	return (xml:gsub(' viewMode="[^"]*"', "", 1):gsub("<TreeView [^>]*>", ""):gsub("<Section [^>]*>", ""))
end

-- A name or path as a folder can have it and build_open takes it: no "..", nor dots or spaces at its end.
local function folderName(name)
	name = name:gsub("%.%.+", "."):gsub("[%s%.]+$", "")
	return name:match("%S") and name or "Unnamed build"
end

-- The folder of a build's copies, and the mark they end with. file: its path below the builds folder, nil without one.
local function placeOf(file, name)
	if file then
		-- The copies of a copy the user opened go beside it, not into the folder once more.
		local below = M.Holds(file) and file:sub(#FOLDER + 1) or file
		return FOLDER .. folderName((below:gsub("%.[xX][mM][lL]$", ""))) .. "/", s_format(MARK, "file", file)
	end
	name = folderName(((name or ""):gsub('[\\/:%*%?"<>|%c]', "")))
	return FOLDER .. UNSAVED_FOLDER .. name .. "/", s_format(MARK, "name", name)
end

-- The copies in a folder, oldest first, by file name without ".xml": those named by their time and nothing else. One the
-- user renamed is theirs.
local function copiesIn(folder)
	local names = { }
	local handle = NewFileSearch(main.buildPath .. folder .. "*.xml")
	while handle do
		local name = handle:GetFileName():gsub("%.xml$", "")
		if name:gsub(" %(%d+%)$", ""):match("^%d+%-%d%d%-%d%d %d%d%.%d%d%.%d%d$") then
			t_insert(names, name)
		end
		if not handle:NextFile() then
			break
		end
	end
	table.sort(names)
	return names
end

-- A file's text, or only its last bytes; nil when it is not there.
local function fileText(path, lastBytes)
	local file = io.open(path, "r")
	if not file then
		return nil
	end
	if lastBytes and file:seek("end") > lastBytes then
		file:seek("end", -lastBytes)
	elseif lastBytes then
		file:seek("set")
	end
	local text = file:read("*a")
	file:close()
	return text
end

-- Write a copy, and the folder with the first one. Returns nil and why when it cannot.
local function writeFile(folder, name, text)
	local path = main.buildPath .. folder .. name .. ".xml"
	local file, err = io.open(path, "w")
	if not file then
		for slash in folder:gmatch("()/") do
			MakeDir(main.buildPath .. folder:sub(1, slash - 1))
		end
		file, err = io.open(path, "w")
	end
	if not file then
		return nil, err
	end
	local written, writeErr = file:write(text)
	local closed, closeErr = file:close()
	if not written or not closed then
		os.remove(path)
		return nil, writeErr or closeErr
	end
	return true
end

-- Delete all but the newest copies of a folder (names: oldest first). One without its mark is the user's own build.
local function deleteOldest(folder, names)
	local kept = 0
	for i = #names, 1, -1 do
		local path = main.buildPath .. folder .. names[i] .. ".xml"
		if (fileText(path, MARK_BYTES) or ""):match(MARK_PATTERN) then
			kept = kept + 1
			if kept > KEEP then
				os.remove(path)
			end
		end
	end
end

-- Keep a build's text (xml) as a copy, unless a copy has the same contents already: so looking through old copies does
-- not push others out. Returns nil and why when it cannot.
local function copy(file, name, xml, time)
	if not xml then
		return nil, "its text could not be read or composed"
	end
	local folder, mark = placeOf(file, name)
	local names = copiesIn(folder)
	local text = xml .. "\n" .. mark .. "\n"
	local wanted = contents(text)
	for i = #names, 1, -1 do
		if contents(fileText(main.buildPath .. folder .. names[i] .. ".xml") or "") == wanted then
			return true
		end
	end
	local stamp = os.date("%Y-%m-%d %H.%M.%S", time)
	local copyName, count = stamp, 1
	while isValueInArray(names, copyName) do
		count = count + 1
		copyName = s_format("%s (%d)", stamp, count)
	end
	local done, err = writeFile(folder, copyName, text)
	if done then
		-- The newest whatever its name, so that a clock set back cannot have it deleted at once.
		t_insert(names, copyName)
		deleteOldest(folder, names)
		-- The build list scans the folders again when it is shown next, instead of using what it found before.
		main.modes["LIST"].indexedBuildPath = nil
	end
	return done, err
end

function Copies:Now()
	return (self.deps.clock or GetTime)()
end

-- Keep the text getXML returns. A copy that cannot be made stops nothing: TakeFailure says why.
function Copies:Keep(file, name, getXML)
	local ran, done, err = pcall(function()
		return copy(file, name, getXML(), (self.deps.time or os.time)())
	end)
	if not ran or not done then
		self.failure = tostring(ran and err or done)
		ConPrintf("MCP server: no safety copy of the build: %s", self.failure)
	end
end

--- Copy the build as it is now (xml: its text, if composed already).
function Copies:Make(build, xml)
	self.madeAt[build.itemsTab] = self:Now()
	self:Keep(build.dbFileName and (build.dbFileSubPath or "") .. build.buildName .. ".xml", build.buildName, function()
		return xml or composed(build)
	end)
end

--- Copy what a build's file has (its path below the builds folder), before one of its copies is opened in its place:
--- once that is saved, the file has something else.
function Copies:MakeOfFile(file)
	self:Keep(file, nil, function()
		return fileText(main.buildPath .. file)
	end)
end

-- Whether the build had no copy since it was opened, or not for a while.
function Copies:Due(build)
	local madeAt = self.madeAt[build.itemsTab]
	return not madeAt or self:Now() - madeAt >= EVERY_MS
end

--- Called before a tool changes the open build.
function Copies:BeforeChange()
	local build = openBuild()
	if build and self:Due(build) then
		self:Make(build)
	end
end

--- Called every frame: changes made in the window are copied too.
function Copies:OnFrame()
	local build = openBuild()
	if build and build:HasUnsavedChanges() and self:Due(build) then
		self:Make(build)
	end
end

--- Why a copy could not be made since this was last asked; nil when all were.
function Copies:TakeFailure()
	local failure = self.failure
	self.failure = nil
	return failure and s_format("A safety copy of the build could not be made (%s); tell the user.", failure) or nil
end

--- Whether a path below the builds folder is inside the copies' folder.
function M.Holds(relative)
	return relative:sub(1, #FOLDER):lower() == FOLDER:lower()
end

--- The build a safety copy is of: { name, file }, the file's path below the builds folder, nil without one or once it is
--- gone. Nil for any other build, and for a copy the user saved over or moved out of the folder.
function M.Original(relative, xml)
	local kind, value = xml:match(MARK_PATTERN)
	if not kind or not M.Holds(relative) then
		return nil
	end
	if kind == "name" then
		return { name = value }
	end
	local handle = io.open(main.buildPath .. value, "r")
	if handle then
		handle:close()
	end
	return { name = value:match("([^/]+)%.xml$") or value, file = handle and value or nil }
end

return M
