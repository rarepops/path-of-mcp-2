local McpTools = LoadModule("Modules/McpTools")
local McpProtocol = LoadModule("Modules/McpProtocol")
local McpSafetyCopies = LoadModule("Modules/McpSafetyCopies")

local registry, dir

-- The time as the copies see it: the frame clock (ms) and the time of day (s), 2026-12-26 16:11:30.
local clock, time
local function pass(seconds)
	clock, time = clock + seconds * 1000, time + seconds
end

-- Call a tool the way the protocol does; returns result, message.
local function call(name, args)
	local def = registry.tools.find(name)
	assert.is_truthy(def, "no tool " .. name)
	args = McpProtocol.Object(args or { })
	assert.is_nil(McpProtocol.ValidateArguments(def.inputSchema, args))
	local answer
	registry.tools.call(def, args, function(result, message)
		answer = { result = result, message = message }
	end)
	assert.is_truthy(answer, "no answer from " .. name)
	return answer.result, answer.message
end

local function ok(name, args)
	local result, message = call(name, args)
	assert.is_truthy(result, tostring(message))
	return result
end

local function readFile(path)
	local file = assert(io.open(path, "r"))
	local text = file:read("*a")
	file:close()
	return text
end

local function writeFile(path, text)
	local file = assert(io.open(path, "w"))
	file:write(text)
	file:close()
end

-- Headless, NewFileSearch finds nothing and MakeDir does nothing: stand-ins that use the real folders. They are set on
-- _G: busted runs each spec file in its own environment, which the module does not see.
local realNewFileSearch, realMakeDir, realBuildPath
local function fakeFiles()
	realNewFileSearch, realMakeDir = _G.NewFileSearch, _G.MakeDir
	_G.NewFileSearch = function(spec, findDirectories)
		local folder, pattern = spec:match("^(.*/)([^/]*)$")
		local namePattern = "^" .. pattern:gsub("%.", "%%."):gsub("%*", ".*") .. "$"
		local names = { }
		local pipe = io.popen('ls -1p "' .. folder .. '" 2>/dev/null')
		for line in pipe:lines() do
			local name, slash = line:match("^(.-)(/?)$")
			if (slash == "/") == (findDirectories == true) and name:match(namePattern) then
				table.insert(names, name)
			end
		end
		pipe:close()
		table.sort(names)
		if not names[1] then
			return nil
		end
		local i = 1
		return {
			GetFileName = function() return names[i] end,
			GetFileModifiedTime = function() return 0 end,
			NextFile = function() i = i + 1 return names[i] ~= nil end,
		}
	end
	_G.MakeDir = function(path)
		local done = os.execute('mkdir "' .. path .. '" 2>/dev/null')
		if done == 0 or done == true then
			return true
		end
		return nil, "could not create it"
	end
end

-- The copies of a build ("Leveling/My Witch"), by file name.
local function copies(place)
	local names = { }
	local handle = NewFileSearch(dir .. "MCP safety copies/" .. place .. "/*.xml")
	while handle do
		table.insert(names, handle:GetFileName())
		if not handle:NextFile() then
			break
		end
	end
	return names
end

local function levelIn(place, name)
	return tonumber(readFile(dir .. "MCP safety copies/" .. place .. "/" .. name):match('<Build [^>]*level="(%d+)"'))
end

local WITCH = '<?xml version="1.0" encoding="UTF-8"?>\n<PathOfBuilding2>\n\t<Build ascendClassName="None" className="Witch" level="90" '
	.. 'mainSocketGroup="1" targetVersion="0_1" viewMode="TREE"/>\n</PathOfBuilding2>\n'
local PLACE = "Leveling/My Witch"
local FIRST = "2026-12-26 16.11.30.xml"

-- Open Leveling/My Witch.xml, a level 90 Witch, from a file as Path of Building writes it: opening the lines above fills in
-- defaults, so their text changes until they were opened and saved.
local saved
local function openWitch()
	if not saved then
		for _ = 1, 2 do
			build.abortSave = true
			loadBuildFromXML(saved or WITCH, "My Witch")
			saved = build:SaveDB("code")
		end
		build.abortSave = true
		newBuild()
	end
	writeFile(dir .. PLACE .. ".xml", saved)
	ok("build_open", { path = PLACE .. ".xml", discard_unsaved = true })
	assert.are.equals(90, build.characterLevel)
	assert.is_falsy(build:HasUnsavedChanges())
end

describe("MCP safety copies", function()
	before_each(function()
		if build then
			build.abortSave = true
		end
		while main.popups[1] do
			main:ClosePopup()
		end
		newBuild()
		clock, time = 5000, os.time({ year = 2026, month = 12, day = 26, hour = 16, min = 11, sec = 30 })
		fakeFiles()
		dir = os.tmpname() .. "-builds/"
		os.execute('mkdir -p "' .. dir .. 'Leveling"')
		realBuildPath = main.buildPath
		main.buildPath = dir
		registry = McpTools.New({ })
		assert.is_true(registry:Load("Build", function(T)
			LoadModule("Modules/McpTools/Build", T)
		end))
		registry.copies = McpSafetyCopies.New({
			clock = function() return clock end,
			time = function() return time end,
		})
	end)

	after_each(function()
		build.abortSave = true
		while main.popups[1] do
			main:ClosePopup()
		end
		main.buildPath = realBuildPath
		_G.NewFileSearch, _G.MakeDir = realNewFileSearch, realMakeDir
		os.execute('rm -r "' .. dir .. '"')
	end)

	it("copies the build before the first change, and not again within five minutes", function()
		openWitch()
		assert.are.same({ }, copies(PLACE))
		ok("build_stats", { sidebar = false })
		assert.are.same({ }, copies(PLACE))
		ok("build_edit", { level = 50 })
		assert.are.same({ FIRST }, copies(PLACE))
		assert.are.equals(90, levelIn(PLACE, FIRST))
		pass(299)
		ok("build_edit", { level = 51 })
		assert.are.same({ FIRST }, copies(PLACE))
		pass(1)
		ok("build_edit", { level = 52 })
		assert.are.same({ FIRST, "2026-12-26 16.16.30.xml" }, copies(PLACE))
		assert.are.equals(51, levelIn(PLACE, "2026-12-26 16.16.30.xml"))
	end)

	it("copies a build opened again before its first change, whatever the time", function()
		openWitch()
		ok("build_edit", { level = 50 })
		ok("build_save")
		ok("build_open", { path = PLACE .. ".xml" })
		pass(1)
		ok("build_edit", { level = 51 })
		assert.are.same({ FIRST, "2026-12-26 16.11.31.xml" }, copies(PLACE))
		assert.are.equals(50, levelIn(PLACE, "2026-12-26 16.11.31.xml"))
	end)

	it("makes no copy of what one has already, however the build is looked at", function()
		openWitch()
		registry.copies:Make(build)
		pass(1)
		registry.copies:Make(build)
		assert.are.same({ FIRST }, copies(PLACE))
		build.viewMode = "CALCS"
		build.treeTab.viewer.zoomLevel = 7
		build.treeTab.viewer.searchStr = "poison > 5"
		local section = build.calcsTab.sectionList[1].subSection[1]
		section.collapsed = not section.collapsed
		registry.copies:Make(build)
		assert.are.same({ FIRST }, copies(PLACE))
		-- the same build opened again
		ok("build_open", { path = PLACE .. ".xml" })
		ok("build_edit", { level = 50 })
		assert.are.same({ FIRST }, copies(PLACE))
		registry.copies:Make(build)
		assert.are.same({ FIRST, "2026-12-26 16.11.31.xml" }, copies(PLACE))
		-- back to what the older one has
		ok("build_edit", { level = 90 })
		pass(1)
		registry.copies:Make(build)
		assert.are.same({ FIRST, "2026-12-26 16.11.31.xml" }, copies(PLACE))
	end)

	it("copies the user's own unsaved changes every five minutes, and nothing without any", function()
		openWitch()
		registry:OnFrame()
		assert.are.same({ }, copies(PLACE))
		build.characterLevel, build.modFlag = 60, true
		registry:OnFrame()
		assert.are.same({ FIRST }, copies(PLACE))
		assert.are.equals(60, levelIn(PLACE, FIRST))
		build.characterLevel = 61
		pass(299)
		registry:OnFrame()
		assert.are.same({ FIRST }, copies(PLACE))
		pass(1)
		registry:OnFrame()
		assert.are.same({ FIRST, "2026-12-26 16.16.30.xml" }, copies(PLACE))
		pass(600)
		registry:OnFrame()
		assert.are.equals(2, #copies(PLACE))
	end)

	it("makes none while the build list is shown", function()
		openWitch()
		build.modFlag = true
		local mode = main.mode
		main.mode = "LIST"
		registry:OnFrame()
		main.mode = mode
		assert.are.same({ }, copies(PLACE))
	end)

	it("copies unsaved changes before another build replaces them, whatever the time", function()
		openWitch()
		ok("build_edit", { level = 50 })
		pass(10)
		local result, message = call("build_open", { new = true })
		assert.is_nil(result)
		assert.is_truthy(message:find("unsaved changes", 1, true))
		assert.are.same({ FIRST }, copies(PLACE))
		ok("build_open", { new = true, discard_unsaved = true })
		assert.are.same({ FIRST, "2026-12-26 16.11.40.xml" }, copies(PLACE))
		assert.are.equals(50, levelIn(PLACE, "2026-12-26 16.11.40.xml"))
		-- nothing to lose: no copy
		ok("build_open", { path = PLACE .. ".xml" })
		pass(10)
		ok("build_open", { new = true })
		assert.are.equals(2, #copies(PLACE))
	end)

	it("keeps the newest 20, and never deletes one the user saved over or renamed", function()
		openWitch()
		ok("build_edit", { level = 50 })
		local folder = dir .. "MCP safety copies/" .. PLACE .. "/"
		local text = readFile(folder .. FIRST)
		for day = 1, 22 do
			writeFile(folder .. ("2026-11-%02d 10.00.00.xml"):format(day), text)
		end
		-- a save leaves the mark out
		local unmarked, count = text:gsub("<!%-%-.-%-%->%s*", "")
		assert.are.equals(1, count)
		writeFile(folder .. "2026-11-01 10.00.00.xml", unmarked)
		os.rename(folder .. "2026-11-02 10.00.00.xml", folder .. "2026-11-02 10.00.00 before the respec.xml")
		os.rename(folder .. "2026-11-03 10.00.00.xml", folder .. "good one.xml")
		pass(300)
		ok("build_edit", { level = 51 })
		local expected = { "2026-11-01 10.00.00.xml", "2026-11-02 10.00.00 before the respec.xml" }
		for day = 5, 22 do
			table.insert(expected, ("2026-11-%02d 10.00.00.xml"):format(day))
		end
		table.insert(expected, FIRST)
		table.insert(expected, "2026-12-26 16.16.30.xml")
		table.insert(expected, "good one.xml")
		assert.are.same(expected, copies(PLACE))
	end)

	it("keeps the copy just made when the clock was set back", function()
		openWitch()
		ok("build_edit", { level = 50 })
		local folder = dir .. "MCP safety copies/" .. PLACE .. "/"
		local text = readFile(folder .. FIRST)
		for day = 1, 20 do
			writeFile(folder .. ("2026-12-%02d 10.00.00.xml"):format(day), text)
		end
		time = os.time({ year = 2026, month = 10, day = 1, hour = 9, min = 0, sec = 0 })
		clock = clock + 300000
		ok("build_edit", { level = 51 })
		assert.are.equals(20, #copies(PLACE))
		assert.are.equals(50, levelIn(PLACE, "2026-10-01 09.00.00.xml"))
	end)

	it("keeps both of two copies made in one second", function()
		openWitch()
		registry.copies:Make(build)
		build.characterLevel = 50
		registry.copies:Make(build)
		assert.are.equals(2, #copies(PLACE))
		assert.are.equals(90, levelIn(PLACE, FIRST))
		assert.are.equals(50, levelIn(PLACE, "2026-12-26 16.11.30 (2).xml"))
		-- the second is the last one
		registry.copies:Make(build)
		assert.are.equals(2, #copies(PLACE))
	end)

	it("goes back to a copy as unsaved changes of its build", function()
		openWitch()
		ok("build_edit", { level = 50 })
		ok("build_save")
		local result = ok("build_open", { path = "MCP safety copies/" .. PLACE .. "/" .. FIRST })
		assert.are.equals("My Witch", result.opened.name)
		assert.are.equals(PLACE .. ".xml", result.opened.file)
		assert.are.equals(90, result.opened.level)
		assert.is_true(result.opened.unsaved)
		assert.is_truthy(result.note:find(PLACE .. ".xml", 1, true))
		assert.is_truthy(readFile(dir .. PLACE .. ".xml"):find('level="50"', 1, true))
		ok("build_save")
		local file = readFile(dir .. PLACE .. ".xml")
		assert.is_truthy(file:find('level="90"', 1, true))
		assert.is_nil(file:find("<!--", 1, true))
	end)

	it("keeps what going back replaces", function()
		openWitch()
		ok("build_edit", { level = 50 })
		pass(20)
		ok("build_open", { path = "MCP safety copies/" .. PLACE .. "/" .. FIRST, discard_unsaved = true })
		assert.are.equals(90, build.characterLevel)
		assert.are.equals(50, levelIn(PLACE, "2026-12-26 16.11.50.xml"))
	end)

	it("keeps what the build's file has before a copy opens in its place, once", function()
		openWitch()
		ok("build_edit", { level = 50 })
		ok("build_save")
		pass(20)
		ok("build_open", { path = "MCP safety copies/" .. PLACE .. "/" .. FIRST })
		ok("build_save")
		local both = { FIRST, "2026-12-26 16.11.50.xml" }
		assert.are.same(both, copies(PLACE))
		assert.are.equals(90, levelIn(PLACE, both[1]))
		assert.are.equals(50, levelIn(PLACE, both[2]))
		-- looking through the copies makes no more of them
		for i = 1, 4 do
			pass(400)
			ok("build_open", { path = "MCP safety copies/" .. PLACE .. "/" .. both[i % 2 + 1], discard_unsaved = true })
			registry:OnFrame()
		end
		assert.are.same(both, copies(PLACE))
	end)

	it("opens no copy that names a build outside the builds folder", function()
		openWitch()
		ok("build_edit", { level = 50 })
		local copied = dir .. "MCP safety copies/" .. PLACE .. "/" .. FIRST
		writeFile(copied, (readFile(copied):gsub('of file="', '%0../' .. dir:match("([^/]+)/$") .. "/")))
		local result, message = call("build_open", { path = "MCP safety copies/" .. PLACE .. "/" .. FIRST, discard_unsaved = true })
		assert.is_nil(result)
		assert.is_truthy(message:find("inside the builds folder", 1, true), message)
		assert.are.equals(50, build.characterLevel)
	end)

	it("opens a copy of a build that is gone, or was never saved, without a file", function()
		openWitch()
		ok("build_edit", { level = 50 })
		os.remove(dir .. PLACE .. ".xml")
		local result = ok("build_open", { path = "MCP safety copies/" .. PLACE .. "/" .. FIRST, discard_unsaved = true })
		assert.are.equals("My Witch", result.opened.name)
		assert.is_nil(result.opened.file)
		assert.is_truthy(result.note:find("name", 1, true))

		ok("build_open", { code = WITCH, name = "Zap", discard_unsaved = true })
		ok("build_edit", { level = 40 })
		assert.are.same({ FIRST }, copies("(not saved yet)/Zap"))
		result = ok("build_open", { path = "MCP safety copies/(not saved yet)/Zap/" .. FIRST, discard_unsaved = true })
		assert.are.equals("Zap", result.opened.name)
		assert.is_nil(result.opened.file)
		assert.are.equals(90, result.opened.level)
	end)

	it("opens a copy the user saved over, or moved out of the folder, as any other build", function()
		openWitch()
		ok("build_edit", { level = 50 })
		local folder = dir .. "MCP safety copies/" .. PLACE .. "/"
		local text = readFile(folder .. FIRST)
		writeFile(folder .. "2026-11-01 10.00.00.xml", (text:gsub("<!%-%-.-%-%->%s*", "")))
		writeFile(dir .. "Leveling/Mine.xml", text)
		local result = ok("build_open", { path = "MCP safety copies/" .. PLACE .. "/2026-11-01 10.00.00.xml", discard_unsaved = true })
		assert.are.equals("2026-11-01 10.00.00", result.opened.name)
		assert.is_false(result.opened.unsaved)
		assert.is_nil(result.note)
		result = ok("build_open", { path = "Leveling/Mine.xml" })
		assert.are.equals("Leveling/Mine.xml", result.opened.file)
		assert.is_false(result.opened.unsaved)
	end)

	it("leaves copies out of a search, unless their folder is given", function()
		openWitch()
		ok("build_edit", { level = 50 })
		local function paths(args)
			local list = { }
			for _, entry in ipairs(ok("builds_list", args).entries) do
				table.insert(list, entry.path)
			end
			return list
		end
		assert.are.same({ PLACE .. ".xml" }, paths({ search = "Witch" }))
		assert.are.same({ "MCP safety copies/" .. PLACE .. "/", "MCP safety copies/" .. PLACE .. "/" .. FIRST },
			paths({ search = "Witch", folder = "MCP safety copies" }))
		assert.are.same({ "Leveling/", "MCP safety copies/" }, paths())
		assert.are.same({ "MCP safety copies/" .. PLACE .. "/" .. FIRST }, paths({ folder = "MCP safety copies/" .. PLACE }))
	end)

	it("leaves the copies' folder unread until it is opened, and shows it in the build list", function()
		openWitch()
		main:SetMode("LIST")
		runCallback("OnFrame")
		local function shown()
			local names = { }
			for _, entry in ipairs(main.modes["LIST"].list) do
				table.insert(names, entry.folderName or entry.buildName)
			end
			return names
		end
		assert.are.same({ "Leveling" }, shown())
		ok("build_open", { path = PLACE .. ".xml" })
		ok("build_edit", { level = 50 })
		build.abortSave = true
		local opened = { }
		local realOpen = io.open
		io.open = function(path, ...)
			table.insert(opened, path)
			return realOpen(path, ...)
		end
		main:SetMode("LIST", "My Witch")
		runCallback("OnFrame")
		io.open = realOpen
		assert.are.same({ "Leveling", "MCP safety copies" }, shown())
		assert.are.same({ dir .. PLACE .. ".xml" }, opened)
		main:SetMode("LIST", nil, "MCP safety copies/" .. PLACE .. "/")
		runCallback("OnFrame")
		assert.are.same({ (FIRST:gsub("%.xml$", "")) }, shown())
		main:SetMode("LIST", nil, "")
		runCallback("OnFrame")
	end)

	it("says so once when a copy cannot be made, and makes the change all the same", function()
		openWitch()
		writeFile(dir .. "MCP safety copies", "a file where the folder should be")
		local result = ok("build_edit", { level = 50 })
		assert.are.equals(50, build.characterLevel)
		assert.is_truthy(result.safetyCopy:find("could not be made", 1, true))
		assert.is_nil(ok("build_edit", { level = 51 }).safetyCopy)
		-- nor does an error while the build is composed
		pass(300)
		local saveDB = build.SaveDB
		build.SaveDB = function() error("cannot compose") end
		result = ok("build_edit", { level = 52 })
		build.SaveDB = saveDB
		assert.are.equals(52, build.characterLevel)
		assert.is_truthy(result.safetyCopy:find("cannot compose", 1, true))
	end)

	it("leaves the notes' colour codes and the tree search as they were", function()
		openWitch()
		local notes = build.notesTab
		notes.controls.edit:SetText("^1red and ^xFF8800orange")
		notes:SetShowColorCodes(true)
		local shown = notes.controls.edit.buf
		local viewer = build.treeTab.viewer
		viewer.searchStr, viewer.searchStrSaved = "life", "mana"
		registry.copies:Make(build)
		assert.is_true(notes.showColorCodes)
		assert.are.equals(shown, notes.controls.edit.buf)
		assert.are.equals("Hide Color Codes", notes.controls.toggleColorCodes.label)
		assert.are.equals("mana", viewer.searchStrSaved)
		assert.is_truthy(readFile(dir .. "MCP safety copies/" .. PLACE .. "/" .. FIRST):find("^1red and ^xFF8800orange", 1, true))
		notes:SetShowColorCodes(false)
		notes.controls.edit:SetText("a literal ^_1")
		registry.copies:Make(build)
		assert.is_false(notes.showColorCodes)
		assert.are.equals("a literal ^_1", notes.controls.edit.buf)
		-- nor when the build cannot be composed
		notes:SetShowColorCodes(true)
		shown = notes.controls.edit.buf
		viewer.searchStr, viewer.searchStrSaved = "life", "mana"
		local save = build.calcsTab.Save
		build.calcsTab.Save = function()
			notes:Save({ })
			viewer:Save({ })
			error("cannot compose")
		end
		registry.copies:Make(build)
		build.calcsTab.Save = save
		assert.is_truthy(registry.copies:TakeFailure():find("cannot compose", 1, true))
		assert.is_true(notes.showColorCodes)
		assert.are.equals(shown, notes.controls.edit.buf)
		assert.are.equals("mana", viewer.searchStrSaved)
	end)

	it("files a build without a file under its name, without what a folder's name cannot have", function()
		ok("build_open", { code = WITCH, name = 'Who? <me>: "1/2"...' })
		registry.copies:Make(build)
		assert.are.same({ FIRST }, copies("(not saved yet)/Who me 12"))
		build.buildName = "Witch..v2 "
		registry.copies:Make(build)
		assert.are.same({ FIRST }, copies("(not saved yet)/Witch.v2"))
		build.buildName = "..."
		registry.copies:Make(build)
		assert.are.same({ FIRST }, copies("(not saved yet)/Unnamed build"))
	end)

	it("files the copies of a copy opened from the build list beside it", function()
		openWitch()
		ok("build_edit", { level = 50 })
		ok("build_save")
		pass(600)
		main:SetMode("BUILD", dir .. "MCP safety copies/" .. PLACE .. "/" .. FIRST, (FIRST:gsub("%.xml$", "")))
		runCallback("OnFrame")
		assert.are.equals(90, build.characterLevel)
		ok("build_edit", { level = 70 })
		assert.are.same({ "2026-12-26 16.21.30.xml" }, copies(PLACE .. "/2026-12-26 16.11.30"))
	end)
end)
