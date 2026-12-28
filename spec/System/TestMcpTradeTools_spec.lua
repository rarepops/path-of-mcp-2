local McpTools = LoadModule("Modules/McpTools")
local McpProtocol = LoadModule("Modules/McpProtocol")
local dkjson = require "dkjson"
local tradeHelpers = LoadModule("Classes/TradeHelpers")

local registry

-- A real PoE2 build (a level 93 Blood Mage with its gear, skills and passive tree), as saved by Path of Building.
local function readFixture(name)
	local file = assert(io.open("../spec/System/fixtures/" .. name, "r"))
	local text = file:read("*a")
	file:close()
	return text
end
local GRIM_PILLARS = readFixture("McpTrade - Grim Pillars.xml")

-- The addresses the tools asked for
local asked
local realDownloadPage, realDeflate, realInflate

-- Let the build recalculate as a frame does.
local function frame()
	build.buildFlag = true
	runCallback("OnFrame")
end

local function loadGrimPillars()
	loadBuildFromXML(GRIM_PILLARS, "Grim Pillars")
	frame()
	build.modFlag = false
end

-- A sword with a jewel socket of its own, which the Trader lists as a row
local function equipJewelledSword()
	local sword = new("Item"):Item("Rarity: RARE\nGrim Edge\nTwilight Longsword\nSockets: S J")
	build.itemsTab:AddItem(sword, true)
	build.itemsTab.slots["Weapon 1"]:SetSelItemId(sword.id)
	build.itemsTab:PopulateSlots()
	frame()
end

-- Call a tool as the client does and let frames pass until it answers. beforeFrame(n) runs before each frame.
local function call(name, args, beforeFrame)
	local def = registry.tools.find(name)
	assert.is_truthy(def, "no tool " .. name)
	local input = McpProtocol.Object(args or { })
	local invalid = McpProtocol.ValidateArguments(def.inputSchema, input)
	assert.is_nil(invalid)
	local answer
	registry.tools.call(def, input, function(result, message)
		assert.is_nil(answer, "answered twice")
		answer = { result = result, message = message }
	end)
	local frames = 0
	while not answer and frames < 20000 do
		if beforeFrame then
			beforeFrame(frames)
		end
		registry:OnFrame()
		frames = frames + 1
	end
	assert.is_truthy(answer, "no answer after " .. frames .. " frames")
	return answer.result, answer.message
end

local function ok(name, args, beforeFrame)
	local result, message = call(name, args, beforeFrame)
	assert.is_truthy(result, tostring(message))
	return result
end

local function fails(name, args, beforeFrame)
	local result, message = call(name, args, beforeFrame)
	assert.is_nil(result)
	assert.is_string(message)
	return message
end

describe("MCP trade tools", function()
	-- docs/adr/0003: the user opens the searches. Code merged from another repository must not bring the requests back unseen.
	it("have no code that asks the trade site for anything", function()
		local pipe = io.popen("ls Modules/Mcp*.lua Modules/McpTools/*")
		local files = { }
		for path in pipe:lines() do
			files[path] = true
			local file = assert(io.open(path, "r"))
			local source = file:read("*a")
			file:close()
			for _, request in ipairs({ "api/trade2", "PerformSearch", "FetchResults", "SearchWithQuery", "SearchWithQueryWeightAdjusted",
				"SearchWithURL", "ProcessQueue" }) do
				assert.is_nil(source:find(request, 1, true), path .. " has " .. request)
			end
		end
		pipe:close()
		assert.is_true(files["Modules/McpServer.lua"] and files["Modules/McpTools/Trade.lua"])
	end)

	before_each(function()
		registry = McpTools.New()
		for _, name in ipairs({ "Goals", "Trade" }) do
			assert.is_true(registry:Load(name, function(T)
				LoadModule("Modules/McpTools/" .. name, T)
			end))
		end
		-- Nothing here goes on the internet: a request fails the call, and the test
		asked = { }
		realDownloadPage = launch.DownloadPage
		launch.DownloadPage = function(_, url)
			table.insert(asked, url)
			error("asked for " .. url)
		end
		-- Headless, Deflate and Inflate are stubs; stand in for them so links can be made and read.
		realDeflate, realInflate = _G.Deflate, _G.Inflate
		_G.Deflate = function(text) return "Z" .. text end
		_G.Inflate = function(data) return data:sub(1, 1) == "Z" and data:sub(2) or nil end
	end)

	after_each(function()
		launch.DownloadPage = realDownloadPage
		_G.Deflate, _G.Inflate = realDeflate, realInflate
		assert.are.same({ }, asked)
	end)

	describe("trade_query", function()
		-- One weighted search for the helmet with the defaults, shared by the tests that only read it.
		local helmet
		local function helmetQuery()
			if not helmet then
				loadGrimPillars()
				helmet = ok("trade_query", { slot = "Helmet", league = "Forbidden Rites" })
			end
			return helmet
		end

		it("builds the Trader's weighted search for a slot, as Find best does", function()
			local result = helmetQuery()
			assert.are.equals("Helmet", result.slot)
			local query = result.query.query
			assert.are.equals("armour.helmet", query.filters.type_filters.filters.category.option)
			assert.are.equals("nonunique", query.filters.type_filters.filters.rarity.option)
			assert.are.equals("securable", query.status.option)
			assert.are.same({ ["statgroup.0"] = "desc" }, result.query.sort)
			local weightGroup = query.stats[1]
			assert.are.equals("weight", weightGroup.type)
			assert.is_true(#weightGroup.filters > 5)
			assert.is_number(weightGroup.value.min)
			assert.are.equals(weightGroup.value.min, result.minWeight)
			-- the weighted stats, readable, in the query's order
			assert.are.equals(#weightGroup.filters, #result.weightedStats)
			for i, filter in ipairs(weightGroup.filters) do
				assert.are.equals(filter.id, result.weightedStats[i].id)
				assert.are.equals(filter.value.weight, result.weightedStats[i].weight)
				assert.is_string(result.weightedStats[i].text)
			end
		end)

		it("weights by the build's saved trade weights, else Full DPS and Effective Hit Pool as the Trader does", function()
			local result = helmetQuery()
			assert.are.same({
				{ stat = "FullDPS", label = "Full DPS", weight = 1 },
				{ stat = "TotalEHP", label = "Effective Hit Pool", weight = 0.5 },
			}, result.statWeights)
		end)

		it("links the search it returns, for the trade site to open in the league it names", function()
			loadGrimPillars()
			local result = ok("trade_query", { slot = "Ring 1", league = "Runes of Aldur", maxPrice = 5, maxPriceCurrency = "divine" })
			assert.are.equals("Runes of Aldur", result.league)
			local league, code = result.link:match("^https://www%.pathofexile%.com/trade2/search/poe2/([^/]+)/([^/]+)$")
			assert.are.equals("Runes%20of%20Aldur", league)
			-- as the client reads both: JSON keeps 14 digits of a weight
			local asSent = dkjson.decode(dkjson.encode(result.query.query))
			assert.are.same(asSent, (dkjson.decode(tradeHelpers.B64GzipDecode(code))))
		end)

		it("leaves the Trader's choices and the build as they were", function()
			loadGrimPillars()
			local tradeQuery = build.itemsTab.tradeQuery
			tradeQuery.statSortSelectionList = { { label = "Life", stat = "Life", weightMult = 0.7 } }
			tradeQuery.pbLeague = "Standard"
			tradeQuery.tradeTypeIndex = 2
			local generator = tradeQuery.tradeQueryGenerator
			local popup = main.popups[1]
			local result = ok("trade_query", { slot = "Ring 1", league = "Hardcore", weights = { { stat = "TotalEHP", weight = 1 } }, maxPrice = 3, listingType = "any" })
			assert.are.equals("Hardcore", result.league)
			assert.are.same({ { label = "Life", stat = "Life", weightMult = 0.7 } }, tradeQuery.statSortSelectionList)
			assert.are.equals("Standard", tradeQuery.pbLeague)
			assert.are.equals(2, tradeQuery.tradeTypeIndex)
			assert.are.equals(generator, tradeQuery.tradeQueryGenerator)
			assert.is_false(build.modFlag)
			assert.are.equals(popup, main.popups[1])
		end)

		it("uses the Trader's league, listing type and the build's saved weights when none are given", function()
			loadGrimPillars()
			local tradeQuery = build.itemsTab.tradeQuery
			tradeQuery.statSortSelectionList = { { label = "Life", stat = "Life", weightMult = 0.7 } }
			tradeQuery.pbLeague = "Standard"
			tradeQuery.tradeTypeIndex = 2
			local result = ok("trade_query", { slot = "Ring 1" })
			assert.are.equals("Standard", result.league)
			assert.are.equals("available", result.query.query.status.option)
			assert.are.same({ { stat = "Life", label = "Life", weight = 0.7 } }, result.statWeights)
		end)

		it("passes the Query Options dialog's choices into the search", function()
			loadGrimPillars()
			local result = ok("trade_query", {
				slot = "Helmet", league = "Standard", listingType = "any",
				maxPrice = 5, maxPriceCurrency = "divine", maxLevel = 60, minWard = 30, sockets = 2, includeMirrored = false,
				required = { { stat = "+# to maximum Life", min = 50 } },
				blocked = { { stat = "explicit.stat_3299347043" } },
			})
			local query = result.query.query
			assert.are.equals("any", query.status.option)
			assert.are.same({ option = "divine", max = 5 }, query.filters.trade_filters.filters.price)
			assert.are.same({ max = 60 }, query.filters.req_filters.filters.lvl)
			assert.are.same({ ward = { min = 30 }, rune_sockets = { min = 2 } }, query.filters.equipment_filters.filters)
			assert.is_false(query.filters.misc_filters.filters.mirrored)
			assert.are.same({ { id = "explicit.stat_3299347043", value = { min = 50 } } }, query.stats[2].filters)
			assert.are.equals("explicit.stat_3299347043", query.stats[3].filters[1].id)
		end)

		it("defaults to the Trader's last Query Options, and leaves them as they were", function()
			loadGrimPillars()
			local remembered = { lastMaxPrice = 7, lastMaxPriceTypeIndex = 4, lastIncludeMirrored = false, lastMaxLevel = 50, lastMinWard = 25, lastAugmentBehaviourIdx = 2 }
			build.itemsTab.tradeQuery.tradeQueryGenerator = remembered
			local before = copyTable(remembered)
			local result = ok("trade_query", { slot = "Helmet", league = "Standard" })
			local query = result.query.query
			assert.are.same({ option = "divine", max = 7 }, query.filters.trade_filters.filters.price)
			assert.are.same({ max = 50 }, query.filters.req_filters.filters.lvl)
			assert.are.same({ min = 25 }, query.filters.equipment_filters.filters.ward)
			assert.is_false(query.filters.misc_filters.filters.mirrored)
			assert.are.equals("Keep", result.options.runeBehaviour)
			assert.are.equals(7, result.options.maxPrice)
			assert.are.same(before, remembered)
			-- what is given wins, and 0 clears a limit
			result = ok("trade_query", { slot = "Helmet", league = "Standard", maxPrice = 0, maxLevel = 0, minWard = 0, includeMirrored = true })
			assert.is_nil(result.query.query.filters.trade_filters)
			assert.is_nil(result.query.query.filters.req_filters)
			assert.is_nil(result.query.query.filters.equipment_filters)
			assert.is_nil(result.query.query.filters.misc_filters)
			assert.are.same(before, remembered)
		end)

		it("refuses the options the dialog does not offer for the row, the first of them, saying where it does", function()
			loadGrimPillars()
			equipJewelledSword()
			for _, case in ipairs({
				{ "Ring 1", { runeBehaviour = "Keep", sockets = 1 }, "'runeBehaviour' only for weapons, helmets, body armours, gloves and boots; leave it out for Ring 1." },
				{ "Weapon 1 Jewel Socket 1", { runeBehaviour = "Keep" }, "'runeBehaviour' only" },
				{ "Ring 1", { minWard = 0, sockets = 0 }, "'minWard' only for helmets, body armours, gloves, boots, and a shield or focus in the slot; leave it out for Ring 1." },
				{ "Weapon 1", { minWard = 10 }, "'minWard' only" },
				{ "Weapon 1 Jewel Socket 1", { minWard = 10 }, "'minWard' only" },
				{ "Heart of the Well", { minWard = 10 }, "'minWard' only" },
				{ "Ring 1", { sockets = 0, jewelType = "Base" }, "'sockets' only for weapons and armour" },
				{ "Socket #1", { sockets = 1 }, "'sockets' only for weapons and armour" },
				{ "Ring 1", { jewelType = "Base", jewelSocket = "Socket #1" }, "'jewelType' only for jewel sockets" },
				{ "Helmet", { jewelSocket = "Socket #1" }, "'jewelSocket' only for Megalomaniac, Heart of the Well, Against the Darkness and Pale Sovereign's Demand" },
				{ "Heart of the Well", { runeBehaviour = "Keep" }, "'runeBehaviour' only" },
				{ "Heart of the Well", { sockets = 1 }, "'sockets' only" },
				{ "Heart of the Well", { jewelType = "Base" }, "'jewelType' only" },
				{ "Heart of the Well", { required = { { stat = "x" } } }, "'required and blocked' only for slots, not for the unique rows" },
				{ "Heart of the Well", { blocked = { { stat = "x" } } }, "'required and blocked' only" },
			}) do
				local args = case[2]
				args.slot, args.league = case[1], "Standard"
				local message = fails("trade_query", args)
				assert.is_truthy(message:find(case[3], 1, true), message)
			end
		end)

		it("reports the options the dialog shows for the row, at its defaults, and no others", function()
			loadGrimPillars()
			local function options(slot)
				return ok("trade_query", { slot = slot, league = "Standard" }).options
			end
			local shared = { includeCorrupted = true, includeMirrored = true, maxPrice = 0, maxPriceCurrency = "exalted_equivalent", maxLevel = 0 }
			local function with(more)
				local expected = copyTable(shared)
				for key, value in pairs(more) do
					expected[key] = value
				end
				return expected
			end
			assert.are.same(shared, options("Ring 1"))
			assert.are.same(with({ runeBehaviour = "Copy Current", minWard = 0, sockets = 0 }), options("Helmet"))
			assert.are.same(with({ jewelType = "Base" }), options("Socket #1"))
			assert.are.same(shared, options("Heart of the Well"))
			equipJewelledSword()
			assert.are.same(with({ jewelType = "Base" }), options("Weapon 1 Jewel Socket 1"))
		end)

		it("offers the minimum Runic Ward for every kind of shield and foci, as the dialog does", function()
			loadGrimPillars()
			local slot = build.itemsTab.slots["Weapon 2"]
			local trader = new("TradeQueryGenerator"):TradeQueryGenerator({ itemsTab = build.itemsTab })
			for _, case in ipairs({
				{ "Hardwood Targe", true }, { "Splintered Tower Shield", true }, { "Blazon Crest Shield", true }, { "Leather Buckler", true },
				{ "Twig Focus", true }, { "Broadhead Quiver", false },
			}) do
				local base, offered = unpack(case)
				local item = new("Item"):Item("Rarity: RARE\nGrim Ward\n" .. base .. "\nItem Level: 50\n+40 to maximum Life")
				build.itemsTab:AddItem(item, true)
				slot.selItemId = item.id
				trader:RequestQuery(slot, { slotTbl = { slotName = "Weapon 2" }, controls = { } }, { { stat = "Life", label = "Life", weightMult = 1 } }, function() end)
				assert.are.equals(offered, main.popups[1].controls.minWard ~= nil, base .. ", the dialog")
				main:ClosePopup()
				if offered then
					local result = ok("trade_query", { slot = "Weapon 2", league = "Standard", minWard = 10 })
					assert.are.same({ min = 10 }, result.query.query.filters.equipment_filters.filters.ward)
				else
					assert.is_truthy(fails("trade_query", { slot = "Weapon 2", league = "Standard", minWard = 10 }):find("'minWard' only", 1, true))
				end
			end
		end)

		it("searches each kind of shield and quarterstaves in its own category, by the modifiers it rolls", function()
			loadGrimPillars()
			for _, case in ipairs({
				{ "Weapon 2", "Hardwood Targe", "armour.targe" }, { "Weapon 2", "Splintered Tower Shield", "armour.towershield" },
				{ "Weapon 2", "Blazon Crest Shield", "armour.crestshield" }, { "Weapon 2", "Leather Buckler", "armour.buckler" },
				{ "Weapon 1", "Wrapped Quarterstaff", "weapon.warstaff" },
			}) do
				local slotName, base, category = unpack(case)
				local item = new("Item"):Item("Rarity: RARE\nGrim Search\n" .. base .. "\nItem Level: 50")
				build.itemsTab:AddItem(item, true)
				build.itemsTab.slots[slotName].selItemId = item.id
				local result, message = call("trade_query", { slot = slotName, league = "Standard", weights = { { stat = "Life", weight = 1 }, { stat = "Str", weight = 1 }, { stat = "Dex", weight = 1 }, { stat = "Int", weight = 1 } } })
				assert.is_truthy(result, base .. ": " .. tostring(message))
				assert.are.equals(category, result.query.query.filters.type_filters.filters.category.option)
				local kinds = { }
				for _, stat in ipairs(result.weightedStats) do
					local kind = stat.id:match("^(%a+)%.")
					kinds[kind] = (kinds[kind] or 0) + 1
				end
				assert.is_true((kinds.explicit or 0) >= 2, base .. " has " .. (kinds.explicit or 0) .. " explicit modifiers")
			end
		end)

		it("gives the generator the choices as the dialog's Execute button does", function()
			loadGrimPillars()
			local class = common.classes.TradeQueryGenerator
			local startQuery = class.StartQuery
			finally(function()
				class.StartQuery = startQuery
			end)
			local given
			class.StartQuery = function(self, slot, options)
				given = copyTable(options, true)
				return startQuery(self, slot, options)
			end
			ok("trade_query", { slot = "Helmet", league = "Standard", runeBehaviour = "Keep", maxPrice = 5, includeCorrupted = false })
			assert.is_true(given.includeRunes)
			assert.is_false(given.includeCorrupted)
			assert.are.equals(5, given.maxPrice)
			-- The trade site's own conversion is no currency
			assert.is_nil(given.maxPriceType)
			assert.is_nil(given.special)
			ok("trade_query", { slot = "Helmet", league = "Standard", runeBehaviour = "Remove" })
			assert.is_nil(given.includeRunes)
			assert.is_nil(given.maxPrice)
			-- A stat only base jewels can have
			ok("trade_query", { slot = "Socket #1", league = "Standard", jewelType = "Base", required = { { stat = "# to Maximum Rage", min = 1 } } })
			assert.are.same({ { tradeId = "explicit.stat_1181501418", value = 1 } }, given.requiredMods)
			local message = fails("trade_query", { slot = "Socket #1", league = "Standard", jewelType = "Radius", required = { { stat = "# to Maximum Rage" } } })
			assert.is_truthy(message:find("# to Maximum Rage", 1, true), message)
			ok("trade_query", { slot = "Heart of the Well", league = "Standard" })
			assert.are.same({ itemName = "Heart of the Well" }, given.special)
		end)

		it("takes stat weights as Adjust search weights does", function()
			loadGrimPillars()
			local result = ok("trade_query", { slot = "Helmet", league = "Standard", weights = { { stat = "Life", weight = 1 } } })
			assert.are.same({ { stat = "Life", label = "Life", weight = 1 } }, result.statWeights)
			local message = fails("trade_query", { slot = "Helmet", league = "Standard", weights = { { stat = "Nonsense", weight = 1 } } })
			assert.is_truthy(message:find("Nonsense", 1, true))
			assert.is_truthy(message:find("FullDPS", 1, true))
		end)

		it("refuses a slot the Trader does not list, naming the ones it does", function()
			loadGrimPillars()
			local message = fails("trade_query", { slot = "Ring 3" })
			assert.is_truthy(message:find("Helmet", 1, true))
			assert.is_truthy(message:find("Heart of the Well", 1, true))
		end)

		it("offers the jewel options, not the rune ones, for a jewel socket in a weapon", function()
			loadGrimPillars()
			local weapon = new("Item"):Item("Rarity: RARE\nTest Weapon\nWooden Club\nSockets: J")
			build.itemsTab:AddItem(weapon, true)
			build.itemsTab:EquipItemInSet(weapon, build.itemsTab.activeItemSetId)
			build.buildFlag = true
			runCallback("OnFrame")
			local result = ok("trade_query", { slot = "Weapon 1 Jewel Socket 1", league = "Standard" })
			assert.are.equals("jewel", result.query.query.filters.type_filters.filters.category.option)
			assert.are.equals("Base", result.options.jewelType)
			assert.is_nil(result.options.runeBehaviour)
			local message = fails("trade_query", { slot = "Weapon 1 Jewel Socket 1", league = "Standard", runeBehaviour = "Keep" })
			assert.is_truthy(message:find("runeBehaviour", 1, true))
		end)

		it("refuses a slot the Trader cannot weight", function()
			loadGrimPillars()
			local message = fails("trade_query", { slot = "Charm 1", league = "Standard" })
			assert.is_truthy(message:find("Charm 1", 1, true))
		end)

		it("refuses a required stat that is not offered for the slot", function()
			loadGrimPillars()
			local message = fails("trade_query", { slot = "Helmet", league = "Standard", required = { { stat = "no such stat" } } })
			assert.is_truthy(message:find("no such stat", 1, true))
		end)

		it("searches a jewel for a passive tree socket", function()
			loadGrimPillars()
			local result = ok("trade_query", { slot = "Socket #1", league = "Standard" })
			assert.are.equals("jewel", result.query.query.filters.type_filters.filters.category.option)
		end)

		it("searches one of the Trader's unique rows in a jewel socket", function()
			loadGrimPillars()
			local result = ok("trade_query", { slot = "Heart of the Well", jewelSocket = "Socket #1", league = "Standard" })
			assert.are.equals("Heart of the Well", result.query.query.name)
			assert.are.equals("Socket #1", result.jewelSocket)
		end)

		it("weights the passives a Megalomaniac can allocate, in a jewel socket", function()
			loadGrimPillars()
			local result = ok("trade_query", { slot = "Megalomaniac", league = "Standard" })
			assert.are.equals("Megalomaniac", result.query.query.name)
			assert.is_false(result.options.includeCorrupted)
			assert.is_true(#result.weightedStats > 0)
			assert.is_truthy(result.weightedStats[1].id:find("^enchant%."))
			local message = fails("trade_query", { slot = "Megalomaniac", league = "Standard", includeCorrupted = true })
			assert.is_truthy(message:find("already corrupted", 1, true))
		end)

		it("works out one search at a time", function()
			loadGrimPillars()
			local refused
			ok("trade_query", { slot = "Belt", league = "Standard" }, function()
				refused = refused or fails("trade_query", { slot = "Helmet", league = "Standard" })
			end)
			assert.are.equals("Another trade_query is still working; wait for it, then try again.", refused)
		end)

		it("stops when the build changes while the weights are worked out", function()
			loadGrimPillars()
			local message = fails("trade_query", { slot = "Helmet", league = "Standard" }, function(frames)
				if frames == 0 then
					build.buildFlag = true
				end
			end)
			assert.is_truthy(message:find("run it again", 1, true))
		end)

		it("searches in the league given, else the Trader's, else the one of the character last imported into the build", function()
			-- as the build file keeps it
			loadBuildFromXML(GRIM_PILLARS:gsub("<Import ", '<Import lastLeague="Runes of Aldur" ', 1), "Grim Pillars")
			frame()
			local tradeQuery = build.itemsTab.tradeQuery
			tradeQuery.pbLeague = "Standard"
			assert.are.equals("Hardcore", ok("trade_query", { slot = "Belt", league = "Hardcore" }).league)
			assert.are.equals("Standard", ok("trade_query", { slot = "Belt" }).league)
			for _, none in ipairs({ "", false }) do
				tradeQuery.pbLeague = none or nil
				assert.are.equals("Runes of Aldur", ok("trade_query", { slot = "Belt" }).league)
			end
		end)

		it("asks for the league when none is known, before it works anything out", function()
			loadGrimPillars()
			build.itemsTab.tradeQuery.pbLeague, build.importTab.lastLeague = nil, nil
			local class = common.classes.TradeQueryGenerator
			local startQuery, started = class.StartQuery, 0
			finally(function()
				class.StartQuery = startQuery
			end)
			class.StartQuery = function(...)
				started = started + 1
				return startQuery(...)
			end
			assert.are.equals("Path of Building does not know which league to search in. Ask the user which league they play in, "
				.. "and give it as 'league'.", fails("trade_query", { slot = "Belt" }))
			assert.are.equals(0, started)
		end)
	end)
end)
