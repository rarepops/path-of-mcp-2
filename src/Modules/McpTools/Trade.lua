-- Path of Building
--
-- Module: MCP Tools, Trade
-- The Items tab's Trader ("Trade for these items"): the weighted search its "Find best" builds for a slot. The user
-- opens it; nothing here asks the trade site for anything (docs/adr/0003).
--
local T = ...

local dkjson = require "dkjson"
local tradeHelpers = LoadModule("Classes/TradeHelpers")
-- The weights the Trader's search goes by, with their argument, are shared with the advising tools (Goals)
assert(T.StatWeights, "the Trade tools need the goals")

local t_insert = table.insert
local t_concat = table.concat
local t_sort = table.sort

local HOST = "https://www.pathofexile.com/"
local REALM = "poe2"

-- The Trader's listing types, in the order of its dropdown (the API's options are TradeQueryGenerator:FinishQuery's).
local LISTING_TYPES = { "instant_buyout", "instant_buyout_and_in_person", "in_person_online_in_league", "in_person_online", "any" }
local LISTING_TYPE_INDEX = { }
for index, key in ipairs(LISTING_TYPES) do
	LISTING_TYPE_INDEX[key] = index
end

-- The Query Options dialog's max price currencies (TradeQueryGenerator's currencyTable): the trade site's ids, or
-- exalted_equivalent for its first entry, which filters on the site's own conversion.
local CURRENCIES = { "exalted_equivalent", "exalted", "chaos", "divine", "aug", "transmute", "regal", "vaal", "annul", "alch", "mirror" }

-- The Trader's slot rows (TradeQuery's baseSlots), then its "Other trades" rows.
local BASE_SLOTS = { "Weapon 1", "Weapon 2", "Weapon 1 Swap", "Weapon 2 Swap", "Weapon 1 Set 3", "Weapon 2 Set 3", "Helmet", "Body Armour", "Gloves", "Boots", "Amulet", "Ring 1", "Ring 2", "Ring 3", "Belt", "Charm 1", "Charm 2", "Charm 3", "Charm 4", "Charm 5", "Charm 6", "Flask 1", "Flask 2" }
local UNIQUE_ROWS = {
	{ name = "Megalomaniac", alreadyCorrupted = true },
	{ name = "Heart of the Well" },
	{ name = "Against the Darkness" },
	{ name = "Pale Sovereign's Demand", alreadyCorrupted = true },
}

-- Pseudo stats the Query Options dialog leaves out of its stat lists.
local IGNORED_PSEUDO = { "^pseudo.lake", "^pseudo.pseudo_lake", "^pseudo.pseudo_logbook", "^pseudo.pseudo_temple", "^pseudo.pseudo_map", "^pseudo.pseudo_ritual" }

-- The trade site's stat texts by id, from the data Path of Building ships.
local statTexts
local function statText(id)
	if not statTexts then
		statTexts = { }
		for _, category in ipairs(tradeHelpers.getTradeStats() or { }) do
			for _, entry in ipairs(category.entries) do
				statTexts[entry.id] = entry.text
			end
		end
	end
	return statTexts[id]
end

local function plain(text)
	return StripEscapes(tostring(text)):lower():match("^%s*(.-)%s*$")
end

-- A trade stat's text as a client may write it: also with the "+" the game shows before a number.
local function plainStat(text)
	return (plain(text):gsub("%+#", "#"))
end

-- The rows of the Trader for the open build, as TradeQuery:PriceItem lists them: the slots shown, the jewel
-- sockets of items, the passive tree's jewel sockets, then the unique rows.
local function traderRows(itemsTab)
	-- the socket labels and which sockets are allocated, as the Items tab works them out when drawn
	itemsTab:UpdateSockets()
	local rows = { }
	local itemJewels = { }
	for slotName, slot in pairs(itemsTab.slots) do
		if slotName:find("Jewel Socket") and slot.shown() then
			local parent = slot.parentSlot.slotName
			itemJewels[parent] = itemJewels[parent] or { }
			t_insert(itemJewels[parent], slot)
		end
	end
	for _, slotName in ipairs(BASE_SLOTS) do
		local slot = itemsTab.slots[slotName]
		if slot and slot.shown() then
			t_insert(rows, { name = slotName, slot = slot })
		end
		if itemJewels[slotName] then
			t_sort(itemJewels[slotName], function(a, b) return a.label < b.label end)
			for _, jewel in ipairs(itemJewels[slotName]) do
				t_insert(rows, { name = jewel.slotName, slot = jewel })
			end
		end
	end
	local nodeIds = { }
	for nodeId, socket in pairs(itemsTab.sockets) do
		if not socket.inactive then
			t_insert(nodeIds, nodeId)
		end
	end
	t_sort(nodeIds)
	for _, nodeId in ipairs(nodeIds) do
		t_insert(rows, { name = itemsTab.sockets[nodeId].label, slot = itemsTab.sockets[nodeId] })
	end
	for _, unique in ipairs(UNIQUE_ROWS) do
		t_insert(rows, { name = unique.name, unique = true, alreadyCorrupted = unique.alreadyCorrupted })
	end
	return rows
end

local function findRow(rows, ref)
	for _, row in ipairs(rows) do
		if plain(row.name) == plain(ref) then
			return row
		end
	end
	local names = { }
	for _, row in ipairs(rows) do
		t_insert(names, "'" .. row.name .. "'")
	end
	T.Fail("The Trader has no row '%s'. Its rows for this build are: %s.", tostring(ref), t_concat(names, ", "))
end

-- The jewel sockets a unique row can be measured in (the Query Options dialog's Jewel Slot list), by node id.
local function uniqueSockets(build)
	local itemsTab = build.itemsTab
	local nodeIds = { }
	for nodeId, socket in pairs(itemsTab.sockets) do
		if not socket.inactive and not build.spec.nodes[nodeId].containJewelSocket then
			t_insert(nodeIds, nodeId)
		end
	end
	t_sort(nodeIds)
	return nodeIds
end

local function uniqueSocket(build, ref)
	local nodeIds = uniqueSockets(build)
	if not nodeIds[1] then
		T.Fail("The Trader's unique rows are measured in an allocated jewel socket of the passive tree; this build has none.")
	end
	if ref == nil then
		-- the Trader's choice: the first by node id
		return build.itemsTab.sockets[nodeIds[1]]
	end
	local labels = { }
	for _, nodeId in ipairs(nodeIds) do
		local socket = build.itemsTab.sockets[nodeId]
		if plain(socket.label) == plain(ref) then
			return socket
		end
		t_insert(labels, "'" .. socket.label .. "'")
	end
	T.Fail("No allocated jewel socket is '%s'. Give one of: %s.", tostring(ref), t_concat(labels, ", "))
end

-- The stats the Query Options dialog offers as required or blocked for a slot (its getModList).
local function offeredStats(generator, itemCategory)
	local offered = { }
	local included = { }
	for _, modType in ipairs({ "Explicit", "Implicit", "Corrupted" }) do
		for _, modData in pairs(generator.modData[modType]) do
			if modData[itemCategory] ~= nil and not included[modData.tradeMod.id] then
				included[modData.tradeMod.id] = true
				t_insert(offered, { id = modData.tradeMod.id, text = modData.tradeMod.text })
			end
		end
	end
	for _, category in ipairs(tradeHelpers.getTradeStats() or { }) do
		if category.id == "pseudo" then
			for _, entry in ipairs(category.entries) do
				local ignored = false
				for _, pattern in ipairs(IGNORED_PSEUDO) do
					ignored = ignored or entry.id:find(pattern) ~= nil
				end
				if not ignored then
					t_insert(offered, { id = entry.id, text = entry.text })
				end
			end
		end
	end
	return offered
end

-- Required or blocked stats as the dialog's lists hold them: { tradeId, value }.
local function statFilters(given, offered, what)
	if not given then
		return nil
	end
	local list = { }
	for _, entry in ipairs(given) do
		local found = { }
		for _, stat in ipairs(offered) do
			if stat.id == entry.stat then
				found = { stat }
				break
			elseif plainStat(stat.text) == plainStat(entry.stat) then
				t_insert(found, stat)
			end
		end
		if not found[1] then
			T.Fail("'%s' is not one of the stats the Query Options dialog offers as %s for this slot. Give a trade stat id or its exact text (# for the number).", tostring(entry.stat), what)
		elseif found[2] then
			local ids = { }
			for _, stat in ipairs(found) do
				t_insert(ids, stat.id)
			end
			T.Fail("Several stats are '%s' (%s); give the id of the one meant.", tostring(entry.stat), t_concat(ids, ", "))
		end
		t_insert(list, { tradeId = found[1].id, value = entry.min })
	end
	return list[1] and list or nil
end

-- Path of Building's own weight generator, loaded once (its mod data is large). It holds no user choices: the
-- Trader uses one of its own.
local generatorInstance
local function generator(itemsTab)
	if not generatorInstance then
		generatorInstance = new("TradeQueryGenerator"):TradeQueryGenerator({ itemsTab = itemsTab })
	end
	generatorInstance.queryTab = { itemsTab = itemsTab }
	generatorInstance.itemsTab = itemsTab
	generatorInstance.calcContext = { }
	generatorInstance.lastMaxPrice, generatorInstance.lastMaxPriceTypeIndex, generatorInstance.lastMaxLevel = nil, nil, nil
	return generatorInstance
end

-- Run fn with PoB's popups turned into no-ops: the generator opens and closes its "Please Wait" popup itself, and
-- closing would take down whatever dialog is on top.
local function withoutPopups(fn)
	local open, close = main.OpenPopup, main.ClosePopup
	main.OpenPopup = function() return { } end
	main.ClosePopup = function() end
	local ok, err = pcall(fn)
	main.OpenPopup, main.ClosePopup = open, close
	if not ok then
		error(err, 0)
	end
end

-- The league for a search: the one given, else the Trader's, else that of the character last imported into the build.
local function findLeague(build, given)
	for _, league in ipairs({ given or "", build.itemsTab.tradeQuery.pbLeague or "", build.importTab.lastLeague or "" }) do
		if league ~= "" then
			return league
		end
	end
	T.Fail("Path of Building does not know which league to search in. Ask the user which league they play in, and give it as 'league'.")
end

local AUGMENT_BEHAVIOURS = { "Copy Current", "Keep", "Remove" }
local JEWEL_TYPES = { "Base", "Radius" }

-- Whether a slot's name has one of these words in it.
local function namedAny(slotName, words)
	for _, word in ipairs(words) do
		if slotName:find(word, 1, true) then
			return true
		end
	end
	return false
end

local RUNE_BEHAVIOUR_SLOTS = { "Weapon 1", "Weapon 2", "Helmet", "Body Armour", "Gloves", "Boots" }
local NO_SOCKET_SLOTS = { "Jewel", "Flask", "Belt", "Ring", "Amulet", "Charm" }

-- Which of the Query Options that only some rows have the dialog shows for this one, by argument; stats stands for required
-- and blocked. category is the trade site's for the slot and its item.
local function offeredOptions(row, slotName, category)
	local forSlot = not row.unique
	local forJewel = forSlot and namedAny(slotName, { "Jewel" })
	return {
		runeBehaviour = forSlot and not forJewel and namedAny(slotName, RUNE_BEHAVIOUR_SLOTS),
		minWard = forSlot and category:find("^armour%.") and category ~= "armour.quiver",
		sockets = forSlot and not namedAny(slotName, NO_SOCKET_SLOTS),
		jewelType = forJewel,
		jewelSocket = not forSlot,
		stats = forSlot,
	}
end

-- Fail on the first option given that the dialog does not offer for the row.
local function checkOffered(row, offers, args)
	for _, option in ipairs({
		{ args.runeBehaviour, offers.runeBehaviour, "runeBehaviour", "for weapons, helmets, body armours, gloves and boots" },
		{ args.minWard, offers.minWard, "minWard", "for helmets, body armours, gloves, boots, and a shield or focus in the slot" },
		{ args.sockets, offers.sockets, "sockets", "for weapons and armour" },
		{ args.jewelType, offers.jewelType, "jewelType", "for jewel sockets" },
		{ args.jewelSocket, offers.jewelSocket, "jewelSocket", "for Megalomaniac, Heart of the Well, Against the Darkness and Pale Sovereign's Demand" },
		{ args.required or args.blocked, offers.stats, "required and blocked", "for slots, not for the unique rows" },
	}) do
		local given, offered, name, where = unpack(option, 1, 4)
		if given and not offered then
			T.Fail("The Query Options dialog offers '%s' only %s; leave it out for %s.", name, where, row.name)
		end
	end
	if row.alreadyCorrupted and args.includeCorrupted then
		T.Fail("%s is already corrupted; the dialog does not weight corruption mods for it.", row.name)
	end
end

-- The choices the dialog's Execute button would find, for the result: the ones given, else the Trader's remembered ones
-- (read, never changed), else its defaults.
local function chosenOptions(row, offers, args, remembered)
	local function given(name, rememberedValue, default)
		if args[name] ~= nil then
			return args[name]
		elseif rememberedValue ~= nil then
			return rememberedValue
		end
		return default
	end
	return {
		includeCorrupted = not row.alreadyCorrupted and given("includeCorrupted", remembered.lastIncludeCorrupted, true),
		includeMirrored = given("includeMirrored", remembered.lastIncludeMirrored, true),
		runeBehaviour = offers.runeBehaviour and given("runeBehaviour", AUGMENT_BEHAVIOURS[remembered.lastAugmentBehaviourIdx], "Copy Current") or nil,
		jewelType = offers.jewelType and given("jewelType", JEWEL_TYPES[remembered.lastJewelType], "Base") or nil,
		maxPrice = given("maxPrice", remembered.lastMaxPrice, 0),
		maxPriceCurrency = given("maxPriceCurrency", CURRENCIES[remembered.lastMaxPriceTypeIndex], "exalted_equivalent"),
		maxLevel = given("maxLevel", remembered.lastMaxLevel, 0),
		minWard = offers.minWard and given("minWard", remembered.lastMinWard, 0) or nil,
		sockets = offers.sockets and given("sockets", remembered.lastSockets, 0) or nil,
	}
end

-- The Query Options for a row, as the dialog's Execute button collects them; fails on choices it does not offer.
-- What is not given is what the dialog would show: the Trader's remembered choices (read, never changed), else its
-- defaults. Returns the generator's options and the choices made, for the result.
local function queryOptions(build, row, slot, args, weights, gen)
	local slotName = slot and slot.slotName or ""
	local category, itemCategory = tradeHelpers.getTradeCategory(slotName, slot and build.itemsTab.items[slot.selItemId])
	local offers = offeredOptions(row, slotName, category or "")
	checkOffered(row, offers, args)
	local chosen = chosenOptions(row, offers, args, build.itemsTab.tradeQuery.tradeQueryGenerator or { })
	local options = {
		includeCorrupted = chosen.includeCorrupted,
		includeMirrored = chosen.includeMirrored,
		includeRunes = chosen.runeBehaviour == "Keep" or nil,
		jewelType = chosen.jewelType,
		maxLevel = chosen.maxLevel,
		minWard = chosen.minWard,
		sockets = chosen.sockets,
		statWeights = weights,
	}
	if chosen.maxPrice > 0 then
		options.maxPrice = chosen.maxPrice
		options.maxPriceType = chosen.maxPriceCurrency ~= "exalted_equivalent" and chosen.maxPriceCurrency or nil
	end
	if row.unique then
		options.special = { itemName = row.name }
	end
	if not row.unique and (args.required or args.blocked) then
		if options.jewelType and itemCategory then
			itemCategory = options.jewelType .. itemCategory
		end
		local offered = offeredStats(gen, itemCategory)
		options.requiredMods = statFilters(args.required, offered, "required")
		options.blockedMods = statFilters(args.blocked, offered, "blocked")
	end
	return options, chosen
end

local queryInput = {
	slot = { type = "string", maxLength = 100, description = "The Trader's row: a slot ('Helmet', 'Ring 1', 'Weapon 1 Swap', 'Flask 1'), the jewel socket of an item by its full name ('Ring 1 Jewel Socket 1', which the Trader labels 'Jewel #1'), a passive tree jewel socket by the Items tab's label ('Socket #1'), or one of its unique rows: 'Megalomaniac', 'Heart of the Well', 'Against the Darkness', 'Pale Sovereign\'s Demand'." },
	league = { type = "string", maxLength = 100, description = "Trade league (default: the league chosen in the Trader, else the one of the character last imported into the build)." },
	listingType = { type = "string", enum = LISTING_TYPES, description = "Listings to search, as the Trader's dropdown (default: its choice, else instant_buyout)." },
	weights = T.WEIGHTS_INPUT,
	includeCorrupted = { type = "boolean", description = "Weight corruption mods (default: the Trader's last choice, else true; never for Megalomaniac and Pale Sovereign's Demand, which are already corrupted)." },
	includeMirrored = { type = "boolean", description = "Allow mirrored items (default: the Trader's last choice, else true)." },
	runeBehaviour = { type = "string", enum = AUGMENT_BEHAVIOURS, description = "Weapons, helmet, body armour, gloves, boots: the dialog's Rune Behaviour; Keep also weights runes (default: the Trader's last choice, else Copy Current)." },
	jewelType = { type = "string", enum = JEWEL_TYPES, description = "Jewel sockets: which jewels to search (default: the Trader's last choice, else Base)." },
	jewelSocket = { type = "string", maxLength = 100, description = "The unique rows: the passive tree jewel socket to measure in, by label ('Socket #1'; default the Trader's choice)." },
	maxPrice = { type = "integer", minimum = 0, description = "Maximum price; 0 for none (default: the Trader's last choice, else none)." },
	maxPriceCurrency = { type = "string", enum = CURRENCIES, description = "Currency of maxPrice (default: the Trader's last choice, else exalted_equivalent: the trade site's own conversion; any other only finds listings in that currency)." },
	maxLevel = { type = "integer", minimum = 0, maximum = 100, description = "Maximum level requirement; 0 for none (default: the Trader's last choice, else none)." },
	minWard = { type = "integer", minimum = 0, description = "Helmet, body armour, gloves, boots, and a shield or focus in the slot: minimum Runic Ward; 0 for none (default: the Trader's last choice, else none)." },
	sockets = { type = "integer", minimum = 0, maximum = 6, description = "Weapons and armour: number of empty rune sockets; 0 for any (default: the Trader's last choice, else any)." },
	required = {
		type = "array", maxItems = 5, description = "Slots: the dialog's Required Stats, by trade stat id or exact text ('+# to maximum Life'), each with an optional minimum.",
		items = { type = "object", required = { "stat" }, additionalProperties = false, properties = {
			stat = { type = "string", maxLength = 200 },
			min = { type = "number" },
		} },
	},
	blocked = {
		type = "array", maxItems = 5, description = "Slots: the dialog's Blocked Stats, as required.",
		items = { type = "object", required = { "stat" }, additionalProperties = false, properties = {
			stat = { type = "string", maxLength = 200 },
			min = { type = "number" },
		} },
	},
}

-- At most this many of the weighted stats the query had no room for are named in the result.
local LEFT_OUT_LISTED = 10

-- The weighted search for a row, worked out a little every frame. Returns the work for T.Defer, which calls
-- done(search) once the query is ready.
local function weightedSearch(build, args, done)
	local itemsTab = build.itemsTab
	local tradeQuery = itemsTab.tradeQuery
	local row = findRow(traderRows(itemsTab), args.slot)
	local slot = row.slot
	if row.unique then
		slot = uniqueSocket(build, args.jewelSocket)
	end
	local weights = T.StatWeights(tradeQuery, args.weights)
	local gen = generator(itemsTab)
	local options, choices = queryOptions(build, row, slot, args, weights, gen)
	local league = findLeague(build, args.league)
	local listingIndex = LISTING_TYPE_INDEX[args.listingType] or tradeQuery.tradeTypeIndex or 1

	local spec, revision = build.spec, build.outputRevision
	local generated
	gen.tradeTypeIndex = listingIndex
	gen.requesterContext = nil
	gen.requesterCallback = function(_, queryTable, errMsg)
		generated = { query = queryTable, err = errMsg }
	end
	withoutPopups(function()
		gen:StartQuery(slot, options)
	end)
	local weighing = gen.calcContext.co
	if not weighing then
		T.Fail("The Trader cannot build a weighted search for %s.", row.name)
	end
	return function()
		if not generated then
			-- Another build or tree, or a change waiting for the next frame's calculation: the weights would not hold
			if main.mode ~= "BUILD" or build.spec ~= spec or build.buildFlag or build.outputRevision ~= revision then
				T.Fail("The build changed while the weights were worked out; run it again.")
			end
			-- It stops by itself every 50 ms
			local resumed, err = coroutine.resume(weighing, gen)
			if not resumed then
				error(err, 0)
			end
			if coroutine.status(weighing) == "dead" then
				gen.calcContext.co = nil
				withoutPopups(function()
					gen:FinishQuery()
				end)
			end
		end
		if generated and generated.err then
			T.Fail("%s (%s).", generated.err, row.name)
		elseif generated then
			done({
				row = row, slot = slot, query = generated.query, league = league, weights = weights, choices = choices,
				listingType = LISTING_TYPES[listingIndex], modWeights = gen.modWeights,
			})
		end
	end
end

-- The trade_query result for a weighted search.
local function queryResult(build, search)
	local query = search.query
	local weightGroup = query.stats[1]
	local weightedStats = { }
	for _, filter in ipairs(weightGroup.filters) do
		t_insert(weightedStats, { id = filter.id, text = statText(filter.id), weight = filter.value.weight })
	end
	local statWeightsUsed = { }
	for _, entry in ipairs(search.weights) do
		t_insert(statWeightsUsed, { stat = entry.stat, label = entry.label, weight = entry.weightMult })
	end
	local result = {
		slot = search.row.name,
		jewelSocket = search.row.unique and search.slot.label or nil,
		league = search.league,
		listingType = search.listingType,
		options = search.choices,
		statWeights = T.Array(statWeightsUsed),
		weightedStats = T.Array(weightedStats),
		minWeight = weightGroup.value.min,
		query = { query = query, sort = { ["statgroup.0"] = "desc" } },
	}
	-- The generator fills the weighted group in the order of its weights, as far as the trade site's query limit goes
	local leftOut = #search.modWeights - #weightGroup.filters
	if leftOut > 0 then
		local listed = { }
		for i = #weightGroup.filters + 1, math.min(#search.modWeights, #weightGroup.filters + LEFT_OUT_LISTED) do
			local entry = search.modWeights[i]
			t_insert(listed, { id = entry.tradeModId, text = statText(entry.tradeModId), weight = entry.weight })
		end
		result.leftOut = { count = leftOut, stats = T.Array(listed) }
	end
	local code = tradeHelpers.B64GzipEncode(dkjson.encode(query))
	if code then
		result.link = build.itemsTab.tradeQuery.tradeQueryRequests:buildUrl(HOST .. "trade2/search", REALM, search.league) .. "/" .. code
	end
	return result
end

-- The resolve of the call being worked out, if any: one at a time, as they share the generator.
local runningSearch

T.Tool {
	name = "trade_query",
	title = "Weighted trade search",
	description = "Builds the weighted trade search the Items tab's Trader ('Find best') makes for one of its rows of the open build: "
		.. "Path of Building measures every modifier that can appear on that item with the build's calculator, weights each by how "
		.. "much it improves the chosen stats, and sets the minimum weighted sum to half the current item's. Returns the query for the "
		.. "trade site, the weighted stats in readable form (and the best ones the site's query limit left out), the options used "
		.. "and the trade site link. It takes a few seconds, a little every frame, so the window keeps responding. Options are the "
		.. "Trader's Query Options dialog's, by default as it last had them; the Trader's own choices and the build's saved "
		.. "weights are left as they are. Nothing is sent to the trade site. Give the user 'link': it opens the search there, in "
		.. "their own browser and login. Compare the items they paste from it with items_compare.",
	readOnly = true,
	idempotent = true,
	input = queryInput,
	required = { "slot" },
	-- Measured on 2 real builds (Grim Pillars, MCP test), every row: 1 to 8 KB, up to 33 weighted stats and the link
	maxBytes = 16 * 1024,
	run = function(args)
		local build = T.Build()
		if runningSearch and not T.Answered(runningSearch) then
			T.Fail("Another trade_query is still working; wait for it, then try again.")
		end
		return T.Defer(function(resolve)
			runningSearch = resolve
			return weightedSearch(build, args, function(search)
				T.Settle(resolve, queryResult, build, search)
			end)
		end, 120)
	end,
}
