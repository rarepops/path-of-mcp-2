local McpTools = LoadModule("Modules/McpTools")
local McpProtocol = LoadModule("Modules/McpProtocol")

local function readFixture(name)
	local file = assert(io.open("../spec/System/fixtures/" .. name, "r"))
	local text = file:read("*a")
	file:close()
	return text
end

-- A real PoE2 build (a level 93 Blood Mage) whose amulet is anointed with Barbaric Strength.
local GRIM_PILLARS = readFixture("McpTrade - Grim Pillars.xml")

local registry

-- Call a tool and run frames until it answers; returns result, message.
local function call(name, args, beforeFrame)
	local def = registry.tools.find(name)
	assert.is_truthy(def, "no tool " .. name)
	local input = McpProtocol.Object(args or { })
	assert.is_nil(McpProtocol.ValidateArguments(def.inputSchema, input))
	local answer
	registry.tools.call(def, input, function(result, message)
		answer = { result = result, message = message }
	end)
	local frames = 0
	while not answer and frames < 5000 do
		if beforeFrame then
			beforeFrame(frames)
		end
		registry:OnFrame()
		frames = frames + 1
	end
	assert.is_truthy(answer, "no answer from " .. name)
	return answer.result, answer.message, frames
end

local function ok(name, args, beforeFrame)
	local result, message, frames = call(name, args, beforeFrame)
	assert.is_truthy(result, tostring(message))
	return result, frames
end

local function fails(name, args, beforeFrame)
	local result, message = call(name, args, beforeFrame)
	assert.is_nil(result)
	assert.is_string(message)
	return message
end

local function craft(args)
	return ok("items_craft", args)
end

local function frame()
	build.buildFlag = true
	runCallback("OnFrame")
end

-- A clock that moves 60 ms on every reading, so a sort stops after each calculation.
local function slowClock()
	local realGetTime = _G.GetTime
	local now = 0
	finally(function()
		_G.GetTime = realGetTime
	end)
	_G.GetTime = function()
		now = now + 60
		return now
	end
end

local function labels(options)
	local list = { }
	for _, option in ipairs(options) do
		table.insert(list, option.label or option.name)
	end
	return list
end

local function contains(list, wanted)
	for _, entry in ipairs(list or { }) do
		if entry == wanted then
			return true
		end
	end
	return false
end

-- What the Items tab and its dialogs show, to check that crafting leaves them as they were.
local function tabState()
	local tab = build.itemsTab
	return {
		displayItem = tab.displayItem,
		displayRaw = tab.displayItem and tab.displayItem:BuildRaw(),
		popups = #main.popups,
		lastCraft = { tab.lastCraftRaritySel, tab.lastCraftTypeSel, tab.lastCraftBaseSel },
		anointEnchantSlot = tab.anointEnchantSlot,
		sorting = tab.controls.craftingSorting.selIndex,
		affixList = tab.controls.displayItemAffix1.list,
		items = #tab.itemOrderList,
		modFlag = build.modFlag,
		amulet = tab.items[tab.slots["Amulet"].selItemId]:BuildRaw(),
	}
end

local function closeBuild()
	if build then
		build.abortSave = true
	end
	while main.popups[1] do
		main:ClosePopup()
	end
end

-- Open the real build with these tool files loaded; gives back the table they share.
local function openWith(names)
	closeBuild()
	loadBuildFromXML(GRIM_PILLARS, "Grim Pillars")
	frame()
	build.modFlag = false
	registry = McpTools.New({ })
	local shared
	for _, name in ipairs(names) do
		assert.is_true(registry:Load(name, function(T)
			shared = T
			LoadModule("Modules/McpTools/" .. name, T)
		end))
	end
	return shared
end

-- A rare bow as the game copies it (Ctrl+Alt+C), its one crafted modifier marked by the game.
local BOW = [[
Item Class: Bows
Rarity: Rare
Dread Thirst
Chieftain Bow
--------
Quality: +20% (augmented)
Physical Damage: 190-370 (augmented)
Critical Hit Chance: 5.00%
Attacks per Second: 1.15
--------
Requires: Level 76, 163 Dex
--------
Sockets: S S 
--------
Item Level: 80
--------
36% increased Physical Damage (rune)
--------
{ Implicit Modifier }
Targets can be affected by +1 of your Poisons at the same time
--------
{ Prefix Modifier "Tyrannical" (Tier: 2) — Damage, Physical, Attack }
161(155-169)% increased Physical Damage
{ Prefix Modifier "Consistent" (Tier: 6) — Attack }
+140(124-167) to Accuracy Rating
{ Crafted Prefix Modifier "Razor-sharp" (Tier: 3) — Damage, Physical, Attack }
Adds 19(16-24) to 33(28-42) Physical Damage
{ Suffix Modifier "of Degeneration" (Tier: 1) — Ailment }
38(31-45)% increased Magnitude of Damaging Ailments you inflict
{ Suffix Modifier "of Legend" (Tier: 1) — Life }
Gain 77(69-84) Life per enemy killed
{ Suffix Modifier "of Consumption" (Tier: 4) — Mana }
Gain 17(15-20) Mana per enemy killed]]

-- The same bow without its crafted modifier and with one suffix free
local OPEN_BOW = BOW:gsub("{ Crafted Prefix Modifier[^\n]*\n[^\n]*\n", ""):gsub("\n{ Suffix Modifier \"of Consumption\"[^\n]*\n[^\n]*$", "")
-- And with Astrid's Creativity in a rune socket
local RUNED_BOW = BOW:gsub("36%% increased Physical Damage %(rune%)", "18%% increased Physical Damage (rune)\nCan have 1 additional Crafted Modifier (rune)")
-- A rare bow as plain lines, which the dialog offers its Prefix and Suffix sources
local PLAIN_BOW = "Rarity: Rare\nTest Thing\nChieftain Bow\nItem Level: 80\nImplicits: 0\n161% increased Physical Damage\n"
	.. "Adds 19 to 33 Physical Damage\nAdds 10 to 20 Fire Damage"
local MAGIC_BOW = "Rarity: Magic\nChieftain Bow\nItem Level: 80\nImplicits: 0\nGain 17 Mana per enemy killed"

local CRAFTED_TAKEN = "An item can have one crafted modifier, and this one has it: 'Adds 19 to 33 Physical Damage'. "
	.. "The rune Astrid's Creativity allows one more."
local FOR_MAGIC = "This essence works on a magic item; this one is rare."
local FOR_RARE = "This essence works on a rare item; this one is magic."

-- The option of a source's list whose label starts with name, and the listing
local function option(item, source, name)
	local listing = craft({ action = "modifier", item = item, source = source, limit = 100 })
	for _, entry in ipairs(listing.options) do
		if entry.label:sub(1, #name + 1) == name .. " " then
			return entry, listing
		end
	end
	error("no option " .. name .. " of " .. source)
end

local function add(item, source, name)
	local entry = option(item, source, name)
	return craft({ action = "modifier", item = item, source = source, modifier = entry.label })
end

local function matching(list, text)
	local found = 0
	for _, entry in ipairs(list or { }) do
		if entry:find(text, 1, true) then
			found = found + 1
		end
	end
	return found
end

describe("MCP items_craft", function()
	before_each(function()
		openWith({ "Goals", "Rules", "Items", "Tree", "Crafting" })
	end)

	after_each(closeBuild)

	it("lists base types and the bases of a type or a search, as 'Craft item...' does", function()
		local types = craft({ action = "bases" })
		assert.are.equals(#build.data.itemBaseTypeList, #types.baseTypes)
		assert.are.equals("Amulet", types.baseTypes[1].type)
		local amulets = craft({ action = "bases", base_type = "amulet", limit = 100 })
		assert.are.equals(#build.data.itemBaseLists["Amulet"], amulets.page.total)
		assert.is_true(contains(labels(amulets.bases), "Solar Amulet"))
		local solar = craft({ action = "bases", search = "solar amulet" }).bases[1]
		assert.are.same({ name = "Solar Amulet", type = "Amulet", levelReq = 30 }, { name = solar.name, type = solar.type, levelReq = solar.levelReq })
		assert.is_truthy(solar.implicits[1]:find("Spirit", 1, true))
		local message = fails("items_craft", { action = "bases", base_type = "Hat" })
		assert.is_truthy(message:find("Helmet", 1, true), message)
	end)

	it("creates an item as 'Craft item...' does, and refuses an unknown base", function()
		local before = tabState()
		local created = craft({ action = "create", base = "Solar Amulet", name = "Doom Gorget" })
		assert.are.equals("RARE", created.rarity)
		assert.are.equals("Doom Gorget", created.name:match("^[^,]+"))
		assert.is_truthy(created.item:find("Crafted: true", 1, true))
		assert.are.equals(6, #created.affixes)
		assert.is_true(created.affixes[1].empty)
		assert.are.same(before, tabState())
		local magic = craft({ action = "create", base = "Solar Amulet", rarity = "magic" })
		assert.are.equals("MAGIC", magic.rarity)
		assert.are.equals(2, #magic.affixes)
		-- Charms are magic at most
		local charmBase = build.data.itemBaseLists[build.data.itemBaseTypeList[1]]
		for _, typeName in ipairs(build.data.itemBaseTypeList) do
			if typeName == "Charm" then
				charmBase = build.data.itemBaseLists[typeName][1].name
			end
		end
		local charm = craft({ action = "create", base = charmBase })
		assert.are.equals("MAGIC", charm.rarity)
		assert.is_truthy(charm.note:find("magic at most", 1, true), charm.note)
		local unique = craft({ action = "create", base = "Solar Amulet", rarity = "Unique", name = "Mine" })
		assert.are.equals("UNIQUE", unique.rarity)
		assert.is_truthy(unique.note:find("text editor", 1, true))
		local message = fails("items_craft", { action = "create", base = "Solar Amulett" })
		assert.is_truthy(message:find("no item base 'Solar Amulett'", 1, true), message)
		assert.is_truthy(message:find("Solar Amulet", 1, true), message)
		message = fails("items_craft", { action = "create", base = "Solar Amulet", rarity = "Normal", name = "X" })
		assert.is_truthy(message:find("only rare", 1, true), message)
		assert.are.same(before, tabState())
	end)

	it("chooses a crafted item's prefixes and suffixes by tier and roll, and removes them", function()
		local before = tabState()
		local item = craft({ action = "create", base = "Solar Amulet" }).item
		local listing = craft({ action = "affix", item = item })
		assert.are.same({ type = "prefix", index = 1 }, listing.affixSlot)
		assert.is_true(listing.page.total > 5)
		-- The tab's own dropdown for the same item lists the same options
		local tab = build.itemsTab
		local control = { slider = { } }
		tab:UpdateAffixControl(control, new("Item"):Item(item), "Prefix", "prefixes", 1)
		assert.are.equals(#control.list - 1, listing.page.total)
		assert.are.equals(StripEscapes(control.list[2].label), listing.options[1].label)
		local life
		for offset = 0, listing.page.total, 25 do
			for _, option in ipairs(craft({ action = "affix", item = item, offset = offset }).options) do
				if option.label == "+# to maximum Mana" then
					life = option
				end
			end
		end
		assert.is_truthy(life, "no maximum Mana prefix")
		assert.is_true(life.tiers > 2)
		local best = craft({ action = "affix", item = item, modifier = "+# to maximum mana", roll = 1 })
		assert.are.same({ type = "prefix", index = 1 }, best.set)
		assert.are.equals(life.bestId, best.affixes[1].id)
		assert.are.equals(1, best.affixes[1].tier)
		assert.are.equals(1, best.affixes[1].roll)
		local max = tonumber(life.best[1]:match("%-(%d+)%)"))
		assert.is_truthy(contains(best.explicitMods, "+" .. max .. " to maximum Mana"), table.concat(best.explicitMods, "; "))
		-- The next prefix does not offer a modifier of the same group again, as its dropdown does not
		local message = fails("items_craft", { action = "affix", item = best.item, modifier = "+# to maximum Mana", tier = 3 })
		assert.is_truthy(message:find("prefix 2 offers no", 1, true), message)
		-- A lower tier by its number, in the prefix asked for
		local third = craft({ action = "affix", item = best.item, affix_index = 1, modifier = "+# to maximum Mana", tier = 3, roll = 0 })
		assert.are.equals(3, third.affixes[1].tier)
		local suffix = craft({ action = "affix", item = third.item, affix_type = "suffix", search = "resistance" })
		assert.are.same({ type = "suffix", index = 1 }, suffix.affixSlot)
		for _, option in ipairs(suffix.options) do
			assert.is_truthy(option.label:lower():find("resistance", 1, true), option.label)
		end
		local removed = craft({ action = "affix", item = third.item, affix_index = 1, remove = true })
		assert.is_true(removed.affixes[1].empty)
		assert.are.same(before, tabState())
		-- Only crafted items have them
		message = fails("items_craft", { action = "affix", slot = "Amulet" })
		assert.is_truthy(message:find("action 'modifier'", 1, true), message)
		message = fails("items_craft", { action = "affix", item = item, modifier = "+# to Nothing" })
		assert.is_truthy(message:find("offers no '+# to Nothing'", 1, true), message)
		message = fails("items_craft", { action = "affix", item = item, modifier = "+# to maximum Mana", tier = 30 })
		assert.is_truthy(message:find("tier", 1, true), message)
	end)

	it("lands on the tier and roll asked for at every tier of a long series", function()
		-- No series has this many tiers yet (13 at most); floating point once picked the next tier at the top
		-- of some tiers of longer ones (7 and 14 of 25, 15 of 29). A series of stand-in maximum Mana prefixes.
		local item = craft({ action = "create", base = "Solar Amulet" }).item
		local affixes = new("Item"):Item(item).affixes
		local model
		for _, option in ipairs(craft({ action = "affix", item = item, search = "to maximum Mana" }).options) do
			if option.label == "+# to maximum Mana" then
				model = affixes[option.bestId]
			end
		end
		assert.is_truthy(model, "no maximum Mana prefix")
		-- busted keeps only the last finally of a test, so one takes both series away
		finally(function()
			for id in pairs(affixes) do
				if id:find("^McpSpecTier") then
					affixes[id] = nil
				end
			end
		end)
		for _, tiers in ipairs({ 25, 29 }) do
			local ids = { }
			for tier = 1, tiers do
				local id = "McpSpecTier" .. tiers .. "_" .. tier
				local mod = copyTable(model)
				-- Ranges far apart, so none is flipped as the tab's verifyRange flips touching ones
				mod[1] = "+(" .. (tier * 10 + 1) .. "-" .. (tier * 10 + 5) .. ") to maximum Mana"
				mod.level = tier
				mod.group = "McpSpecTiers" .. tiers
				mod.statOrder = { 999990 + tiers }
				affixes[id] = mod
				ids[tier] = id
			end
			for tier = 1, tiers do
				for _, roll in ipairs({ 0, 0.5, 1 }) do
					local set = craft({ action = "affix", item = item, modifier = ids[tier], roll = roll })
					local affix = set.affixes[1]
					assert.are.same({ id = ids[tier], tier = tiers - tier + 1, tiers = tiers, roll = roll },
						{ id = affix.id, tier = affix.tier, tiers = affix.tiers, roll = affix.roll })
				end
			end
		end
	end)

	it("sets a modifier with two values, both at the roll asked for, and goes on working with that item", function()
		local before = tabState()
		local ring = craft({ action = "create", base = "Iron Ring" }).item
		local label = "Adds # to # Physical Damage to Attacks"
		local option = craft({ action = "affix", item = ring, search = label }).options[1]
		assert.are.equals(label, option.label)
		-- The best tier's "(a-b) to (c-d)"
		local lowA, highA, lowB, highB = option.best[1]:match("%((%d+)%-(%d+)%) to %((%d+)%-(%d+)%)")
		local function added(result)
			for _, line in ipairs(result.explicitMods) do
				local low, high = line:match("^Adds ([%d%.]+) to ([%d%.]+) Physical Damage to Attacks$")
				if low then
					return { tonumber(low), tonumber(high) }
				end
			end
		end
		-- The default roll is in between, 0 and 1 are the two ends, for both values
		local middle = craft({ action = "affix", item = ring, modifier = label })
		assert.are.equals(main.defaultItemAffixQuality, middle.affixes[1].roll)
		local values = added(middle)
		assert.is_true(values[1] > tonumber(lowA) and values[1] < tonumber(highA)
			and values[2] > tonumber(lowB) and values[2] < tonumber(highB), table.concat(middle.explicitMods, "; "))
		local lowest = craft({ action = "affix", item = ring, modifier = label, roll = 0 })
		assert.are.same({ tonumber(lowA), tonumber(lowB) }, added(lowest))
		assert.are.equals(0, lowest.affixes[1].roll)
		local highest = craft({ action = "affix", item = ring, modifier = label, roll = 1 })
		assert.are.same({ tonumber(highA), tonumber(highB) }, added(highest))
		assert.are.equals(1, highest.affixes[1].roll)
		assert.are.same({ "Adds " .. highA .. " to " .. highB .. " Physical Damage to Attacks" }, highest.affixes[1].lines)
		-- The item's other lists still work, its own slot's too, sorted as well
		assert.is_true(craft({ action = "affix", item = highest.item }).page.total > 5)
		assert.is_true(craft({ action = "affix", item = highest.item, affix_type = "suffix" }).page.total > 5)
		local sorted = craft({ action = "affix", item = highest.item, affix_index = 1, sort_by = "Life" })
		assert.are.same({ type = "prefix", index = 1 }, sorted.affixSlot)
		assert.is_number(sorted.options[1].value)
		assert.are.same(before, tabState())
	end)

	it("says each value's roll when they were rolled apart, as the window's own sliders let them be", function()
		-- A hybrid modifier's two lines, each with a value of its own
		local vest = craft({ action = "create", base = "Leather Vest" }).item
		local hybrid = "LocalIncreasedEvasionAndLife1"
		local set = craft({ action = "affix", item = vest, modifier = hybrid, roll = 1 })
		assert.are.same({ "13% increased Evasion Rating", "+10 to maximum Life" }, set.affixes[1].lines)
		assert.are.equals(1, set.affixes[1].roll)
		local apart = set.item:gsub("{range:1}" .. hybrid, "{range:0,1}" .. hybrid)
		local result = craft({ action = "affix", item = apart, affix_type = "suffix", modifier = "+#% to Fire Resistance" })
		assert.are.same({ 0, 1 }, result.affixes[1].roll)
		assert.are.same({ "6% increased Evasion Rating", "+10 to maximum Life" }, result.affixes[1].lines)
		assert.is_truthy(contains(result.explicitMods, "6% increased Evasion Rating"), table.concat(result.explicitMods, "; "))
		-- Both at one roll, however it was written, are one roll
		local together = set.item:gsub("{range:1}" .. hybrid, "{range:0.5,0.5}" .. hybrid)
		assert.are.equals(0.5, craft({ action = "affix", item = together, affix_type = "suffix", modifier = "+#% to Fire Resistance" }).affixes[1].roll)
	end)

	-- Prefixes only this test offers, by id; they are gone when it ends. Each is { group, line }.
	local function standInPrefixes(item, prefixes)
		local affixes = new("Item"):Item(item).affixes
		local model
		for _, option in ipairs(craft({ action = "affix", item = item, search = "to maximum Mana" }).options) do
			if option.label == "+# to maximum Mana" then
				model = affixes[option.bestId]
			end
		end
		finally(function()
			for id in pairs(prefixes) do
				affixes[id] = nil
			end
		end)
		for id, given in pairs(prefixes) do
			local mod = copyTable(model)
			mod[1], mod.group, mod.level, mod.statOrder = given[2], given[1], 1, { 999900 + #given[1] }
			affixes[id] = mod
		end
	end

	it("says which prefix or suffix is meant when it cannot tell, or the item does not have it", function()
		local rare = craft({ action = "create", base = "Solar Amulet" }).item
		local message = fails("items_craft", { action = "affix", item = rare, affix_index = 4 })
		assert.is_truthy(message:find("affix_index: this item has 3 prefixes.", 1, true), message)
		message = fails("items_craft", { action = "affix", item = rare, affix_type = "suffix", remove = true })
		assert.is_truthy(message:find("remove: give affix_index, the suffix to remove.", 1, true), message)
		local magic = craft({ action = "create", base = "Solar Amulet", rarity = "Magic" }).item
		magic = craft({ action = "affix", item = magic, modifier = "+# to maximum Mana" }).item
		message = fails("items_craft", { action = "affix", item = magic })
		assert.is_truthy(message:find("Every prefix of this item is chosen; give affix_index", 1, true), message)
		message = fails("items_craft", { action = "affix", item = magic, affix_index = 2 })
		assert.is_truthy(message:find("affix_index: this item has 1 prefix.", 1, true), message)
	end)

	it("takes the first empty prefix, and as many as the item itself allows", function()
		local item = craft({ action = "create", base = "Solar Amulet" }).item
		local set = craft({ action = "affix", item = item, affix_index = 2, modifier = "+# to maximum Mana" })
		assert.are.same({ type = "prefix", index = 1 }, craft({ action = "affix", item = set.item }).affixSlot)
		-- An item with a line of its own about how many it can have
		local more = item:gsub("Implicits: (%d+)", function(count)
			return "Implicits: " .. (tonumber(count) + 1) .. "\n+1 Prefix Modifier allowed"
		end)
		assert.are.same({ type = "prefix", index = 4 }, craft({ action = "affix", item = more, affix_index = 4 }).affixSlot)
		local message = fails("items_craft", { action = "affix", item = more, affix_index = 5 })
		assert.is_truthy(message:find("this item has 4 prefixes.", 1, true), message)
	end)

	it("chooses the best tier at the affix quality option unless told otherwise, and says how many tiers there are", function()
		local item = craft({ action = "create", base = "Solar Amulet" }).item
		local set = craft({ action = "affix", item = item, modifier = "+# to maximum Mana" })
		assert.are.equals(1, set.affixes[1].tier)
		assert.are.equals(main.defaultItemAffixQuality, set.affixes[1].roll)
		local message = fails("items_craft", { action = "affix", item = item, modifier = "+# to maximum Mana", tier = 30 })
		assert.is_truthy(message:find("tier: '+# to maximum Mana' has " .. set.affixes[1].tiers .. " tiers for this item.", 1, true), message)
	end)

	it("offers close labels for a modifier it does not know, and asks which of several with one label is meant", function()
		local item = craft({ action = "create", base = "Solar Amulet" }).item
		local message = fails("items_craft", { action = "affix", item = item, modifier = "maximum Mana" })
		assert.is_truthy(message:find("Close ones: +# to maximum Mana", 1, true), message)
		message = fails("items_craft", { action = "affix", item = item, modifier = "zzz" })
		assert.is_truthy(message:find("Leave 'modifier' out to list what it offers.", 1, true), message)
		standInPrefixes(item, { McpSpecA = { "McpSpecGroup", "Twin line" }, McpSpecB = { "McpSpecOtherGroup", "Twin line" } })
		message = fails("items_craft", { action = "affix", item = item, modifier = "Twin line" })
		assert.is_truthy(message:find("several prefixs are 'Twin line'; give the mod id of the one meant", 1, true), message)
		assert.are.equals("McpSpecB", craft({ action = "affix", item = item, modifier = "McpSpecB" }).affixes[1].id)
		-- One tier is no series
		local option = craft({ action = "affix", item = item, search = "Twin line" }).options[1]
		assert.is_nil(option.tiers)
		assert.are.same({ "Twin line" }, option.best)
	end)

	it("measures each prefix as the tab's Modifier sorting does: the middle tier, at the affix quality option", function()
		local item = craft({ action = "create", base = "Solar Amulet" }).item
		local tab = build.itemsTab
		local sorting = tab.controls.craftingSorting
		local displayItem, selected = tab.displayItem, sorting.selIndex
		for index, entry in ipairs(sorting.list) do
			if entry.label == "Mana" then
				sorting.selIndex = index
			end
		end
		tab.displayItem = new("Item"):Item(item)
		local control = { slider = { } }
		tab:UpdateAffixControl(control, tab.displayItem, "Prefix", "prefixes", 1, { })
		tab.displayItem, sorting.selIndex = displayItem, selected
		local window = { }
		for _, entry in ipairs(control.list) do
			if type(entry) == "table" then
				window[StripEscapes(entry.label)] = math.floor(entry.sortValue + 0.5)
			end
		end
		local options = craft({ action = "affix", item = item, search = "mana", sort_by = "Mana" }).options
		for _, option in ipairs(options) do
			assert.are.equals(window[option.label], option.value, option.label)
		end
		assert.is_true(options[1].value > options[#options].value)
	end)

	it("adds modifiers as 'Add modifier...' does, from each source it offers", function()
		local before = tabState()
		local listing = craft({ action = "modifier", slot = "Amulet" })
		assert.are.same({ "Prefix", "Suffix", "Essence", "Desecrated", "Bloodmarked", "Custom" }, listing.sources)
		assert.are.equals("Prefix", listing.source)
		assert.is_true(listing.page.total > 20)
		local essences = craft({ action = "modifier", slot = "Amulet", source = "Essence", limit = 100 })
		assert.are.equals("Essence", essences.source)
		local option = essences.options[1]
		assert.is_string(option.id)
		local added = craft({ action = "modifier", slot = "Amulet", source = "essence", modifier = option.id })
		assert.are.equals(option.label, added.added)
		local amulet = build.itemsTab.items[build.itemsTab.slots["Amulet"].selItemId]
		assert.are.equals(#amulet.explicitModLines + 1, #added.explicitMods)
		-- By label, from item text
		local byLabel = craft({ action = "modifier", item = amulet:BuildRaw(), source = "Essence", modifier = option.label:upper() })
		assert.are.equals(added.item, byLabel.item)
		local custom = craft({ action = "modifier", slot = "Amulet", custom = "+5 to Strength" })
		assert.is_true(contains(custom.explicitMods, "+5 to Strength"))
		assert.are.equals("Custom", custom.source)
		-- Bloodmarked modifiers come fractured, as the dialog adds them
		local bloodOption = craft({ action = "modifier", slot = "Amulet", source = "Bloodmarked" }).options[1]
		local blood = craft({ action = "modifier", slot = "Amulet", source = "Bloodmarked", modifier = bloodOption.label })
		assert.are.equals(bloodOption.label, blood.added)
		assert.is_truthy(blood.item:find("{fractured}", 1, true))
		local message = fails("items_craft", { action = "modifier", slot = "Amulet", source = "Essence", modifier = "Essence of Nothing" })
		assert.is_truthy(message:find("offers no 'Essence of Nothing'", 1, true), message)
		message = fails("items_craft", { action = "modifier", slot = "Amulet", source = "Emotion" })
		assert.is_truthy(message:find("Prefix, Suffix, Essence, Desecrated, Bloodmarked, Custom", 1, true), message)
		message = fails("items_craft", { action = "modifier", item = craft({ action = "create", base = "Solar Amulet", rarity = "Unique" }).item })
		assert.is_truthy(message:find("magic and rare", 1, true), message)
		-- A crafted item gets its prefixes and suffixes from its dropdowns
		local crafted = craft({ action = "modifier", item = craft({ action = "create", base = "Solar Amulet" }).item })
		assert.is_false(contains(crafted.sources, "Prefix"))
		assert.are.same(before, tabState())
	end)

	it("sorts options by a stat as the dialog's Sort by does, a little every frame", function()
		local before = tabState()
		slowClock()
		local sorted, frames = ok("items_craft", { action = "modifier", slot = "Amulet", source = "Essence", sort_by = "Life", limit = 100 })
		assert.is_true(frames > 5, "answered after " .. frames .. " frames")
		assert.are.equals("Life", sorted.sort.stat)
		assert.are.equals(build.calcsTab.mainOutput.Life, sorted.sort.current)
		-- The window's own dialog, on the amulet open in the editor, sorted by Life
		local tab = build.itemsTab
		local amulet = tab.items[tab.slots["Amulet"].selItemId]
		local copy = new("Item"):Item(amulet:BuildRaw())
		copy.id = amulet.id
		tab:SetDisplayItem(copy)
		tab:AddCustomModifierToDisplayItem()
		local controls = main.popups[1].controls
		for index, source in ipairs(controls.source.list) do
			if source.label == "Essence" then
				controls.source.selIndex = index
				controls.source.selFunc(index, source)
			end
		end
		for index, entry in ipairs(controls.sort.list) do
			if entry.label == "Life" then
				controls.sort.selIndex = index
				controls.sort.selFunc(index, entry)
			end
		end
		local window = { }
		for _, entry in ipairs(controls.modSelect.list) do
			table.insert(window, (StripEscapes(entry.label):gsub("%s+", " ")))
		end
		main:ClosePopup()
		tab:SetDisplayItem(before.displayItem)
		-- The dialog's order, with the options that cannot be chosen (the lower essences on a rare amulet) at the end
		local blocked, ordered = { }, { }
		for _, option in ipairs(sorted.options) do
			blocked[option.label] = option.blocked ~= nil
		end
		for _, wanted in ipairs({ false, true }) do
			for _, label in ipairs(window) do
				if blocked[label] == wanted then
					table.insert(ordered, label)
				end
			end
		end
		assert.are.same(ordered, labels(sorted.options))
		assert.is_true(blocked[window[1]])
		local best
		for _, option in ipairs(sorted.options) do
			best = best or (option.label == window[1] and option)
		end
		assert.is_true(best.change > 0)
		assert.are.equals(best.value - sorted.sort.current, best.change)
		-- Rounded as the stat comparisons show Life: whole numbers
		for _, option in ipairs(sorted.options) do
			assert.are.equals(math.floor(option.value), option.value)
			assert.are.equals(math.floor(option.change), option.change)
		end
		assert.are.same(before, tabState())
		-- An affix list too, in the order the tab's Modifier sorting gives it
		local item = craft({ action = "create", base = "Solar Amulet" }).item
		local affixes = craft({ action = "affix", item = item, search = "mana", sort_by = "Mana" })
		assert.are.equals("Mana", affixes.sort.stat)
		local sorting = tab.controls.craftingSorting
		for index, entry in ipairs(sorting.list) do
			if entry.label == "Mana" then
				sorting.selIndex = index
			end
		end
		tab.displayItem = new("Item"):Item(item)
		local control = { slider = { } }
		tab:UpdateAffixControl(control, tab.displayItem, "Prefix", "prefixes", 1, { })
		tab.displayItem, sorting.selIndex = before.displayItem, before.sorting
		window = { }
		for _, entry in ipairs(control.list) do
			if type(entry) == "table" and entry.label:lower():find("mana", 1, true) then
				table.insert(window, entry.label)
			end
		end
		assert.is_number(control.list[2].sortValue)
		assert.is_true(#window > 1)
		assert.are.same(window, labels(affixes.options))
		assert.is_true(affixes.options[1].change > 0)
		local message = fails("items_craft", { action = "affix", item = item, sort_by = "Shoe size" })
		assert.is_truthy(message:find("Full DPS", 1, true), message)
	end)

	it("stops a sort when the build changes", function()
		slowClock()
		local message = fails("items_craft", { action = "modifier", slot = "Amulet", source = "Essence", sort_by = "Life" }, function(frames)
			if frames == 2 then
				build.buildFlag = true
			end
		end)
		assert.is_truthy(message:find("changed while the sort ran", 1, true), message)
	end)

	it("anoints as 'Anoint...' does: the list in pages, by name, sorted, removed", function()
		local before = tabState()
		local listing = craft({ action = "anoint", slot = "Amulet" })
		assert.are.same({ "Barbaric Strength" }, listing.current)
		assert.is_true(listing.page.total > 100)
		assert.are.equals(25, #listing.notables)
		assert.is_truthy(listing.notables[1].emotions[1])
		local searched = craft({ action = "anoint", slot = "Amulet", search = "Cooked" })
		assert.are.same({ "Cooked" }, labels(searched.notables))
		local anointed = craft({ action = "anoint", slot = "Amulet", notable = "cooked" })
		assert.are.equals("Cooked", anointed.anointed)
		assert.are.same({ "Allocates Cooked" }, anointed.enchantMods)
		local removed = craft({ action = "anoint", slot = "Amulet", remove = true })
		assert.is_nil(removed.enchantMods)
		local message = fails("items_craft", { action = "anoint", slot = "Amulet", notable = "Cookd" })
		assert.is_truthy(message:find("no notable 'Cookd'", 1, true), message)
		message = fails("items_craft", { action = "anoint", slot = "Amulet", anoint_slot = 2 })
		assert.is_truthy(message:find("Anoint 2", 1, true), message)
		message = fails("items_craft", { action = "anoint", slot = "Ring 1" })
		assert.is_truthy(message:find("amulets", 1, true), message)
		-- Sorted as the list's Sort by does, its values kept off the tree's notables
		slowClock()
		local sorted, frames = ok("items_craft", { action = "anoint", slot = "Amulet", search = "life", sort_by = "Life" })
		assert.is_true(frames > 2, "answered after " .. frames .. " frames")
		assert.are.equals("Sort by Life", sorted.sort)
		for i = 2, #sorted.notables do
			assert.is_true((sorted.notables[i - 1].change or 0) >= (sorted.notables[i].change or 0))
		end
		assert.is_true(sorted.notables[1].change > 0)
		for _, notable in ipairs(sorted.notables) do
			assert.are.equals(math.floor(notable.change or 0), notable.change or 0)
		end
		for _, node in pairs(build.spec.tree.nodes) do
			assert.is_nil(node.measuredPower)
		end
		assert.are.same(before, tabState())
	end)

	it("says when an anoint changes nothing, marks the allocated notables, and offers close names", function()
		local allocated, free
		for offset = 0, 900, 100 do
			for _, notable in ipairs(craft({ action = "anoint", slot = "Amulet", limit = 100, offset = offset }).notables) do
				assert.are.equals(build.spec.allocNodes[notable.id] ~= nil, notable.allocated == true, notable.name)
				allocated = allocated or (notable.allocated and notable.name)
				free = free or (not notable.allocated and notable.name)
			end
		end
		local note = craft({ action = "anoint", slot = "Amulet", notable = allocated }).note
		assert.are.equals("Anointing " .. allocated .. " changes nothing because this node is already allocated on the tree.", note)
		note = craft({ action = "anoint", slot = "Amulet", notable = "Barbaric Strength" }).note
		assert.are.equals("Anointing Barbaric Strength changes nothing because this node is already anointed.", note)
		assert.is_nil(craft({ action = "anoint", slot = "Amulet", notable = free }).note)
		local message = fails("items_craft", { action = "anoint", slot = "Amulet", notable = "Cook" })
		assert.is_truthy(message:find("Close names: Cooked", 1, true), message)
		message = fails("items_craft", { action = "anoint", slot = "Amulet", notable = "zzz" })
		assert.is_truthy(message:find("Leave 'notable' out to list them, with 'search'.", 1, true), message)
	end)

	it("runs one sort at a time, and stops one of the anoint list when the build changes", function()
		slowClock()
		local args = { action = "anoint", slot = "Amulet", search = "life", sort_by = "Life" }
		local second
		local message = fails("items_craft", args, function(frames)
			if frames == 1 then
				registry.tools.call(registry.tools.find("items_craft"), args, function(_, err)
					second = err
				end)
			elseif frames == 2 then
				build.buildFlag = true
			end
		end)
		assert.is_truthy(second:find("A sort by a stat is still running", 1, true), second)
		assert.is_truthy(message:find("changed while the sort ran", 1, true), message)
	end)

	it("gives the notables' own values back after a sort, also after one that fails, and passes the failure on", function()
		slowClock()
		local node = build.spec.tree.notableMap["cooked"]
		-- A value the window's own anoint list left there
		node.measuredPower = 7
		craft({ action = "anoint", slot = "Amulet", search = "cooked", sort_by = "Life" })
		assert.are.equals(7, node.measuredPower)
		local class = common.classes.NotableDBControl
		local listBuilder = class.ListBuilder
		class.ListBuilder = function()
			node.measuredPower = 1
			coroutine.yield()
			error("the list broke")
		end
		local message = fails("items_craft", { action = "anoint", slot = "Amulet", sort_by = "Life" })
		class.ListBuilder = listBuilder
		assert.is_truthy(message:find("the list broke", 1, true), message)
		assert.are.equals(7, node.measuredPower)
		node.measuredPower = nil
	end)

	it("rounds an anoint's change as the side bar shows the stat", function()
		local notables = craft({ action = "anoint", slot = "Amulet", search = "life", sort_by = "Effective Hit Pool" }).notables
		assert.is_true(notables[1].change > 0)
		for _, notable in ipairs(notables) do
			assert.are.equals(math.floor(notable.change), notable.change, notable.name)
		end
	end)

	it("refuses an unknown item, slot or a slot that does not take the item", function()
		local message = fails("items_craft", { action = "anoint", item = "Rarity: RARE\nOdd\nNonexistent Crown" })
		assert.is_truthy(message:find("base type", 1, true), message)
		message = fails("items_craft", { action = "anoint" })
		assert.is_truthy(message:find("'slot'", 1, true), message)
		message = fails("items_craft", { action = "anoint", slot = "Hat" })
		assert.is_truthy(message:find("Amulet", 1, true), message)
		message = fails("items_craft", { action = "anoint", slot = "Ring 3" })
		assert.is_truthy(message:find("hides", 1, true) or message:find("empty", 1, true), message)
		local amulet = craft({ action = "create", base = "Solar Amulet" }).item
		message = fails("items_craft", { action = "anoint", item = amulet, slot = "Helmet" })
		assert.is_truthy(message:find("does not go in Helmet", 1, true), message)
	end)
	it("says a second crafted modifier cannot be had, naming the first, unless a rune allows one more", function()
		local entry, listing = option(BOW, "Essence", "Perfect Essence of Battle")
		assert.are.same({ CRAFTED_TAKEN }, listing.blocked)
		local added = craft({ action = "modifier", item = BOW, source = "Essence", modifier = entry.label })
		assert.are.equals(CRAFTED_TAKEN, added.blocked[1])
		assert.are.equals(1, matching(added.blocked, "2 crafted modifiers, at most 1: "), table.concat(added.blocked, " | "))
		assert.is_truthy(added.item:find("{crafted}", 1, true))
		-- With the rune no more than the free places count, and the bow is full
		local runed, runedListing = option(RUNED_BOW, "Essence", "Perfect Essence of Battle")
		assert.is_nil(runedListing.blocked)
		local second = craft({ action = "modifier", item = RUNED_BOW, source = "Essence", modifier = runed.label })
		assert.are.equals(1, #second.blocked, table.concat(second.blocked, " | "))
		assert.is_truthy(second.blocked[1]:find("at most 3: ", 1, true), second.blocked[1])
	end)

	it("counts an essence's line as the crafted modifier, also after the affixes changed or the item was pasted", function()
		local first = add(OPEN_BOW, "Essence", "Perfect Essence of Battle")
		assert.is_nil(first.blocked)
		assert.is_truthy(first.item:find("{crafted}", 1, true))
		local function crafted(item)
			local _, listing = option(item, "Essence", "Perfect Essence of Abrasion")
			return listing.blocked and listing.blocked[1] or ""
		end
		assert.is_truthy(crafted(first.item):find("and this one has it: '+2 to Level of all Attack Skills'", 1, true), crafted(first.item))
		local changed = craft({ action = "affix", item = first.item, affix_type = "suffix", affix_index = 1, remove = true })
		assert.is_truthy(crafted(changed.item):find("this one has it", 1, true), crafted(changed.item))
		-- Pasted with its crafted modifier, and a suffix taken off before
		local pasted = craft({ action = "affix", item = BOW, affix_type = "suffix", affix_index = 1, remove = true })
		assert.is_truthy(pasted.item:find("{crafted}", 1, true), pasted.item)
		assert.is_truthy(crafted(pasted.item):find("this one has it: 'Adds 19 to 33 Physical Damage'", 1, true), crafted(pasted.item))
	end)

	it("keeps the crafted mark on its modifier when another one shares its wording", function()
		local hale, monk = "{ Crafted Prefix Modifier \"Hale\" }\n+15 to maximum Life", "{ Prefix Modifier \"Monk's\" }\n10% increased Energy Shield\n+8 to maximum Life"
		for _, order in ipairs({ { hale, monk }, { monk, hale } }) do
			local robe = "Rarity: Rare\nTest Thing\nVile Robe\n--------\nItem Level: 80\n--------\n" .. table.concat(order, "\n")
				.. "\n{ Suffix Modifier \"of the Brute\" }\n+7 to Strength"
			for _ = 1, 2 do
				robe = craft({ action = "affix", item = robe, affix_type = "suffix", affix_index = 1, remove = true }).item
				local _, listing = option(robe, "Essence", "Perfect Essence of the Body")
				assert.are.equals(1, #listing.blocked)
				assert.is_truthy(listing.blocked[1]:find("this one has it: '+", 1, true), listing.blocked[1])
				assert.is_falsy(listing.blocked[1]:find("Energy Shield", 1, true), listing.blocked[1])
			end
		end
		-- An essence's own line that reads as a line of another modifier is the crafted one
		local made = add("Rarity: Magic\nMonk's Vile Robe\n--------\nItem Level: 80\n--------\n" .. monk, "Essence", "Greater Essence of the Body")
		assert.is_nil(made.blocked)
		local _, listing = option(made.item, "Essence", "Perfect Essence of the Body")
		assert.is_truthy(listing.blocked[1]:find("this one has it: '%+%d+ to maximum Life'%."), listing.blocked[1])
	end)

	it("says an essence is for the other rarity, and makes a magic item rare with a lower one", function()
		local greater = option(MAGIC_BOW, "Essence", "Greater Essence of Flames")
		assert.is_nil(greater.blocked)
		assert.are.same({ FOR_RARE }, option(MAGIC_BOW, "Essence", "Perfect Essence of Battle").blocked)
		local made = craft({ action = "modifier", item = MAGIC_BOW, source = "Essence", modifier = greater.label })
		assert.are.equals("RARE", made.rarity)
		assert.are.equals("New Item", made.name:match("^[^,]+"))
		assert.is_nil(made.blocked)
		assert.is_nil(made.note)
		-- On an item Path of Building crafted, whose affixes are kept
		local empty = craft({ action = "create", base = "Prismatic Ring", rarity = "magic" }).item
		local strength = craft({ action = "affix", item = empty, affix_type = "suffix", search = "strength" }).options[1].bestId
		local ring = craft({ action = "affix", item = empty, affix_type = "suffix", modifier = strength })
		local rare = add(ring.item, "Essence", "Greater Essence of the Mind")
		assert.are.equals("RARE", rare.rarity)
		assert.are.equals(6, #rare.affixes)
		assert.are.equals(ring.affixes[2].id, rare.affixes[4].id)
		assert.is_nil(rare.blocked)

		assert.are.same({ FOR_MAGIC }, option(OPEN_BOW, "Essence", "Greater Essence of Flames").blocked)
		local onRare = add(OPEN_BOW, "Essence", "Greater Essence of Flames")
		assert.are.same({ FOR_MAGIC }, onRare.blocked)
		assert.are.equals("RARE", onRare.rarity)
	end)

	it("says what holds whatever is chosen, and which options repeat a modifier the item has", function()
		local abrasion = option(BOW, "Essence", "Greater Essence of Abrasion")
		assert.are.same({ "The item has a modifier of this group already: 'Adds 19 to 33 Physical Damage'.", FOR_MAGIC }, abrasion.blocked)
		local tyrannical, prefixes = option(PLAIN_BOW, "Prefix", "Tyrannical")
		assert.are.same({ "The item has a modifier of this group already: '161% increased Physical Damage'." }, tyrannical.blocked)
		assert.are.equals(1, matching(prefixes.blocked, "All 3 prefixes are taken: "), tostring(prefixes.blocked and prefixes.blocked[1]))
		assert.is_nil(craft({ action = "modifier", item = PLAIN_BOW, source = "Suffix" }).blocked)
		-- A line written without its mark: nothing is known of it but its wording
		assert.are.same({ "The item has a modifier of this group already: 'Adds 19 to 33 Physical Damage'.", FOR_MAGIC },
			option(PLAIN_BOW, "Essence", "Greater Essence of Abrasion").blocked)

		for _, state in ipairs({ "Corrupted", "Mirrored", "Sanctified" }) do
			local text = PLAIN_BOW .. "\n--------\n" .. state
			local expected = "The item is " .. state:lower() .. ": most methods of crafting cannot be used on it."
			assert.are.same({ expected }, craft({ action = "modifier", item = text, source = "Suffix" }).blocked)
			assert.are.same({ expected }, craft({ action = "affix", item = OPEN_BOW .. "\n--------\n" .. state }).blocked)
			assert.is_nil(craft({ action = "modifier", item = text, custom = "+5 to Strength" }).blocked)
		end

		local desecrate = craft({ action = "modifier", item = OPEN_BOW, source = "Desecrated" })
		assert.is_nil(desecrate.blocked)
		assert.is_nil(desecrate.options[1].blocked)
		local done = craft({ action = "modifier", item = OPEN_BOW, source = "Desecrated", modifier = desecrate.options[1].id })
		assert.is_nil(done.blocked)
		local again = craft({ action = "modifier", item = done.item, source = "Desecrated" })
		assert.are.equals(1, matching(again.blocked, "has a desecrated modifier already"), tostring(again.blocked and again.blocked[1]))
	end)

	it("notes that a Perfect essence and desecrating a full item take a modifier off first", function()
		local LOSES = "a modifier that will be gone"
		local function note(args)
			return craft(args).note or ""
		end
		assert.is_truthy(note({ action = "modifier", item = BOW, source = "Essence" }):find(LOSES, 1, true))
		assert.is_falsy(note({ action = "modifier", item = MAGIC_BOW, source = "Essence" }):find(LOSES, 1, true))
		assert.is_truthy(add(OPEN_BOW, "Essence", "Perfect Essence of Battle").note:find("Perfect or corrupted essence", 1, true))
		assert.is_truthy(note({ action = "modifier", item = BOW, source = "Desecrated" }):find(LOSES, 1, true))
		assert.is_falsy(note({ action = "modifier", item = OPEN_BOW, source = "Desecrated" }):find(LOSES, 1, true))
		-- A modifier of one line: what one of two lines holds is not certain
		local single
		for _, entry in ipairs(craft({ action = "modifier", item = BOW, source = "Desecrated", limit = 100 }).options) do
			if not entry.blocked and not entry.label:find("/", 1, true) then
				single = single or entry
			end
		end
		local lost = craft({ action = "modifier", item = BOW, source = "Desecrated", modifier = single.id })
		assert.is_truthy(lost.note:find("Desecrating a full item", 1, true), lost.note)
		assert.are.equals(1, matching(lost.blocked, "at most "), tostring(lost.blocked and lost.blocked[1]))
	end)

	it("lists the options that are not blocked first, and pages through every option once", function()
		local all = craft({ action = "modifier", item = BOW, source = "Essence", limit = 100 })
		assert.is_nil(all.options[1].blocked)
		local seenBlocked = false
		for _, entry in ipairs(all.options) do
			seenBlocked = seenBlocked or entry.blocked ~= nil
			assert.are.equals(seenBlocked, entry.blocked ~= nil, entry.label)
		end
		assert.is_true(seenBlocked)
		local paged = { }
		for offset = 0, all.page.total - 1, 7 do
			for _, entry in ipairs(craft({ action = "modifier", item = BOW, source = "Essence", offset = offset, limit = 7 }).options) do
				table.insert(paged, entry.label)
			end
		end
		assert.are.same(labels(all.options), paged)
	end)
end)

describe("MCP tree_get granted passives", function()
	before_each(function()
		if build then
			build.abortSave = true
		end
		loadBuildFromXML(GRIM_PILLARS, "Grim Pillars")
		frame()
		registry = McpTools.New({ })
		assert.is_true(registry:Load("Tree", function(T)
			LoadModule("Modules/McpTools/Tree", T)
		end))
	end)

	after_each(function()
		build.abortSave = true
	end)

	it("lists the notables items grant, with the item and slot", function()
		local tab = build.itemsTab
		local amulet = tab.items[tab.slots["Amulet"].selItemId]
		local result = ok("tree_get", { })
		assert.are.equals(1, #result.grantedByItems)
		local granted = result.grantedByItems[1]
		assert.are.same({ name = "Barbaric Strength", type = "Notable", item = { id = amulet.id, name = amulet.name }, slot = "Amulet" },
			{ name = granted.name, type = granted.type, item = granted.item, slot = granted.slot })
		assert.are.equals(build.spec.tree.notableMap["barbaric strength"].id, granted.id)
		for _, notable in ipairs(result.notables) do
			assert.are_not.equals(granted.id, notable.id)
		end
		-- A second anoint on a ring that allows it is listed too, from its own slot
		local ring = tab.items[tab.slots["Ring 1"].selItemId]
		local text = ring:BuildRaw():gsub("Implicits: (%d+)", function(count)
			return "Implicits: " .. (tonumber(count) + 1) .. "\n{enchant}Allocates Cooked"
		end)
		local anointed = new("Item"):Item(text)
		tab:AddItem(anointed, true)
		tab.slots["Ring 1"]:SetSelItemId(anointed.id)
		tab:PopulateSlots()
		frame()
		result = ok("tree_get", { })
		assert.are.equals(2, #result.grantedByItems)
		local names = { }
		for _, entry in ipairs(result.grantedByItems) do
			names[entry.name] = entry.slot
		end
		assert.are.same({ ["Barbaric Strength"] = "Amulet", ["Cooked"] = "Ring 1" }, names)
	end)
end)

describe("MCP items_wishlist", function()
	local T

	before_each(function()
		T = openWith({ "Goals", "Rules", "Items", "Tree", "Config", "Skills", "Calcs", "Crafting" })
	end)

	after_each(closeBuild)

	local function wish(args)
		return ok("items_wishlist", args)
	end

	local function refused(args, words)
		local message = fails("items_wishlist", args)
		assert.is_truthy(message:find(words, 1, true), message)
	end

	-- What simulate makes of an item equipped in a slot, by output field: before (the build as it is) and after
	local function simulated(slot, text)
		return ok("simulate", { equip = { slot = slot, text = text, copyAugments = false },
			fields = { "CombinedDPS", "TotalEHP", "ColdResist", "EffectiveMovementSpeedMod" } }).values
	end

	-- From a field's value (the build's own when not given) to its value after, in percent of the build's own
	local function percent(values, from)
		return 100 * (values.after - (from or values.before)) / math.abs(values.before)
	end

	-- Where an item has a modifier: 'prefix' or 'suffix', and which one
	local function placeOf(text, id)
		local item = new("Item"):Item(text)
		for _, side in ipairs({ "prefix", "suffix" }) do
			for index, affix in ipairs(item[side .. "es"]) do
				if affix.modId == id then
					return side, index
				end
			end
		end
		error("the item has no " .. id)
	end

	-- items_craft's prefix or suffix dropdown of a modifier of an item
	local function craftAt(text, id, args)
		local side, index = placeOf(text, id)
		args.action, args.item, args.affix_type, args.affix_index = "affix", text, side, index
		return craft(args)
	end

	-- The item with one of its modifiers at its best tier and roll, as items_craft sets it
	local function atItsBest(text, id)
		local mods = new("Item"):Item(text).affixes
		for _, option in ipairs(craftAt(text, id, { limit = 100 }).options) do
			local best = mods[option.bestId]
			if best.group == mods[id].group and #best == #mods[id] and best.statOrder[1] == mods[id].statOrder[1] then
				return craftAt(text, id, { modifier = option.bestId, roll = 1 }).item
			end
		end
		error("the list has no tiers of " .. id)
	end

	-- What the gain takes off for what is lost: 3 a point of resistance, 1 a percent of movement speed, 2 a point of
	-- the others, and 50 more for each of those the build meets today (all but Spirit, which it reserves too much of)
	local function price(lost)
		local total = 0
		for name, amount in pairs(lost or { }) do
			if name:find("Resistance") then
				total = total + 3 * amount
			elseif name == "Movement Speed" then
				total = total + amount
			else
				total = total + 2 * amount + (name == "Spirit" and 0 or 50)
			end
		end
		return total
	end

	-- The first modifier of a wished item with this in its text, or keeping this need
	local function modifierWith(result, line, need)
		for _, modifier in ipairs(result.modifiers) do
			if line and modifier.text:find(line, 1, true) or need and modifier.keeps and modifier.keeps[need] then
				return modifier
			end
		end
	end

	it("wishes for a ring and says what it and each modifier give, as simulate works them out", function()
		local result = wish({ slot = "Ring 1" })
		assert.are.equals("Ring 1", result.slot)
		assert.are.equals("Entropy Knot, Ruby Ring", result.worn)
		assert.are.equals(0.5, result.quality)
		assert.is_truthy(result.item:find("\n" .. result.base .. "\n", 1, true))
		assert.is_true(#result.modifiers >= 4)
		local values = simulated("Ring 1", result.item)
		local most = result.modifiers[1]
		local without = simulated("Ring 1", craftAt(result.item, most.id, { remove = true }).item)
		local best = result.item
		for _, modifier in ipairs(result.modifiers) do
			best = atItsBest(best, modifier.id)
		end
		local bestValues = simulated("Ring 1", best)
		for _, goal in ipairs({ "CombinedDPS", "TotalEHP" }) do
			assert.near(percent(values[goal]), result.stats[goal], 0.11)
			assert.near(percent(values[goal], without[goal].after), most.gives[goal], 0.11)
			assert.near(percent(bestValues[goal]), result.bestRolls.stats[goal], 0.11)
		end
		assert.near(result.stats.CombinedDPS + 0.5 * result.stats.TotalEHP - price(result.lost), result.gain, 0.3)
		assert.is_true(result.bestRolls.gain > result.gain)
		assert.is_truthy(result.note:find("simulate", 1, true) and result.note:find("trade_search", 1, true))
		-- Each modifier's text and tier are those items_craft shows at that roll
		assert.are.equals(placeOf(result.item, most.id), most.type)
		for _, affix in ipairs(craftAt(result.item, most.id, { modifier = most.id, roll = result.quality }).affixes) do
			if affix.id == most.id then
				assert.are.equals(table.concat(affix.lines, " / "), most.text)
				assert.are.same({ affix.tier, affix.tiers }, { most.tier, most.tiers })
			end
		end
		-- The next best are not on it, one of a group, the best first
		local mods = new("Item"):Item(result.item).affixes
		local groups = { }
		for _, modifier in ipairs(result.modifiers) do
			groups[mods[modifier.id].group] = true
		end
		assert.are.equals(3, #result.alternatives)
		local last = math.huge
		for _, other in ipairs(result.alternatives) do
			assert.is_falsy(groups[mods[other.id].group])
			groups[mods[other.id].group] = true
			assert.is_true(other.gain > 0 and other.gain <= last)
			assert.is_string(other.text)
			last = other.gain
		end
	end)

	it("leaves no modifier in the editor's list that would do better than the least valuable one wished for", function()
		local result = wish({ slot = "Helmet", quality = 1 })
		local least = result.modifiers[#result.modifiers]
		local calcFunc = build.calcsTab:GetMiscCalculator()
		local goals = T.Goals(T.StatWeights({ }), calcFunc({ }, true))
		local function score(text)
			return goals.score(calcFunc({ repSlotName = "Helmet", repItem = new("Item"):Item(text) }, true))
		end
		local reached = score(result.item)
		local listing = craftAt(result.item, least.id, { limit = 100 })
		assert.is_true(listing.page.total > 1 and listing.page.total <= 100)
		for _, option in ipairs(listing.options) do
			local tiers = option.tiers or 1
			local other = craftAt(result.item, least.id,
				{ modifier = option.label, tier = tiers - round((tiers - 1) * result.quality), roll = result.quality })
			assert.is_true(score(other.item) <= reached + 1e-6, option.label)
		end
	end)

	it("finds the best base too, also one that does less than others until it has its modifiers", function()
		for _, case in ipairs({ { "Weapon 1", 1, "Chiming Staff" }, { "Ring 2", 0.5, "Sapphire Ring" }, { "Body Armour", 1, "Vile Robe" } }) do
			local slot, quality, base = unpack(case)
			local found, asked = wish({ slot = slot, quality = quality }), wish({ slot = slot, quality = quality, base = base })
			assert.are.equals(base, asked.base)
			assert.is_true(found.gain >= asked.gain, string.format("%s: %s %s, %s %s", slot, found.base, found.gain, base, asked.gain))
		end
	end)

	it("keeps the boots' movement speed and a ring's capped resistance, and names what it cannot keep", function()
		local boots = wish({ slot = "Boots", quality = 1 })
		assert.is_nil(boots.lost and boots.lost["Movement Speed"])
		local moved = simulated("Boots", boots.item).EffectiveMovementSpeedMod
		assert.is_true(moved.after >= moved.before - 1e-6)
		assert.is_true(modifierWith(boots, "increased Movement Speed").keeps["Movement Speed"] > 0)
		-- What the boots lose is priced in the gain, and named
		assert.is_truthy(boots.lost.Spirit)
		assert.near(boots.stats.CombinedDPS + 0.5 * boots.stats.TotalEHP - price(boots.lost), boots.gain, 0.3)
		-- Ring 2 holds the cold resistance at its maximum, and so does the ring wished for, and one of its modifiers
		-- says it keeps it
		local ring = wish({ slot = "Ring 2", quality = 1 })
		local cold = simulated("Ring 2", ring.item).ColdResist
		assert.are.equals(cold.before, cold.after)
		assert.is_nil(ring.lost)
		local keeper = modifierWith(ring, nil, "Cold Resistance")
		local without = simulated("Ring 2", craftAt(ring.item, keeper.id, { remove = true }).item).ColdResist
		assert.are.equals(cold.before - without.after, keeper.keeps["Cold Resistance"])
		-- The lowest tiers cannot, and 'lost' says by how much, as simulate does
		local poor = wish({ slot = "Ring 2", quality = 0 })
		local lowered = simulated("Ring 2", poor.item).ColdResist
		assert.is_true(lowered.after < lowered.before)
		assert.are.equals(lowered.before - lowered.after, poor.lost["Cold Resistance"])
	end)

	it("goes by the weights given, else the build's saved ones, and refuses a stat the Trader does not weigh by", function()
		local life = wish({ slot = "Ring 1", weights = { { stat = "Life", weight = 1 } } })
		assert.are.equals(1, #life.goals)
		assert.are.equals("Life", life.goals[1].stat)
		assert.is_true(life.stats.Life > 0)
		assert.is_true(modifierWith(life, "to maximum Life").gives.Life > 0)
		refused({ slot = "Ring 1", weights = { { stat = "Nope", weight = 1 } } },
			"'Nope' is not a stat the Trader weights by. Give one of: ")
		build.itemsTab.tradeQuery.statSortSelectionList = { { label = "Life", stat = "Life", weightMult = 1 } }
		local saved = wish({ slot = "Ring 1" })
		assert.are.same(life.goals, saved.goals)
		assert.are.equals(life.item, saved.item)
	end)

	it("counts a gain past +100%, which the Trader would not tell apart", function()
		newBuild()
		build.characterLevelAutoMode = false
		build.characterLevel = 90
		build.itemsTab:CreateDisplayItemFromRaw("New Item\nCrude Bow")
		build.itemsTab:AddDisplayItem()
		build.skillsTab:PasteSocketGroup("Lightning Arrow 1/0  1")
		frame()
		local result = wish({ slot = "Weapon 1" })
		assert.is_truthy(result.worn:find("Crude Bow", 1, true))
		assert.is_true(result.stats.CombinedDPS > 100)
		assert.is_true(result.gain > 100)
	end)

	it("wishes for the lowest or the best tiers, on the bases asked for, and refuses what cannot be", function()
		local low = wish({ slot = "Ring 1", quality = 0, maxLevel = 1 })
		local req = new("Item"):Item(low.item).base.req
		assert.is_true((req and req.level or 0) <= 1, low.base)
		for _, modifier in ipairs(low.modifiers) do
			assert.are.equals(modifier.tiers, modifier.tier)
		end
		local high = wish({ slot = "Ring 1", quality = 1, base = "iron ring" })
		assert.are.equals("Iron Ring", high.base)
		for _, modifier in ipairs(high.modifiers) do
			assert.are.equals(modifier.tiers and 1, modifier.tier)
		end
		assert.are.equals(high.gain, high.bestRolls.gain)
		refused({ slot = "Helmet", base = "Iron Ring" }, "base: 'Iron Ring' does not go in Helmet.")
		refused({ base = "Iron Ring" }, "base: give the slot it is for")
		refused({ slot = "Weapon 2" }, "Weapon 2 is empty")
		refused({ slot = "Charm 1" }, "looks for gear and jewels, not Charm 1")
	end)

	it("looks for nothing in the weapon set the calculation does not use", function()
		newBuild()
		-- The main skill in Weapon Set I only, the window showing Weapon Set II
		build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
		local group = build.skillsTab.socketGroupList[1]
		group.set1, group.set2 = true, false
		build.mainSocketGroup = 1
		build.itemsTab.activeItemSet.weaponSet = 2
		frame()
		assert.are.equals(1, build.calcsTab.mainEnv.weaponSet)
		refused({ slot = "Weapon 1 Swap", base = "Ashen Staff" }, "Weapon 1 Swap is in the weapon set the calculation does not use")
	end)

	it("says which slot to upgrade first: every gear slot and jewel socket, the biggest gain first", function()
		local result = wish({ })
		local bySlot, last = { }, math.huge
		for _, entry in ipairs(result.slots) do
			assert.is_true(entry.gain <= last, entry.slot)
			last = entry.gain
			bySlot[entry.slot] = entry
		end
		local slots = { "Weapon 1", "Helmet", "Body Armour", "Gloves", "Boots", "Amulet", "Ring 1", "Ring 2", "Belt",
			"Jewel 7960", "Jewel 21984", "Jewel 26196", "Jewel 32763", "Jewel 61419", "Jewel 61834" }
		assert.are.equals(#slots, #result.slots)
		for _, slot in ipairs(slots) do
			assert.is_truthy(bySlot[slot], slot)
		end
		assert.are.equals(1, #result.skipped)
		assert.are.equals("Weapon 2", result.skipped[1].slot)
		assert.is_truthy(result.skipped[1].why:find("empty", 1, true))
		assert.is_truthy(result.note:find("trade_search", 1, true))
		-- A slot is searched as when it is asked for alone
		local ring = wish({ slot = "Ring 1" })
		local texts = { }
		for _, modifier in ipairs(ring.modifiers) do
			table.insert(texts, modifier.text)
		end
		assert.are.same({ slot = "Ring 1", worn = ring.worn, base = ring.base, modifiers = texts, gain = ring.gain,
			stats = ring.stats, lost = ring.lost, bestRolls = { gain = ring.bestRolls.gain, stats = ring.bestRolls.stats } },
			bySlot["Ring 1"])
	end)

	it("gives the slots it got to when the time runs out, and names the others", function()
		slowClock()
		-- Only the search's own time runs, not the time limit of the call
		registry.deps.clock = function()
			return 0
		end
		local result = wish({ })
		assert.is_true(#result.slots >= 1 and #result.slots < 15)
		local late = 0
		for _, entry in ipairs(result.skipped) do
			late = late + (entry.why == "not reached in time; ask for it with 'slot'" and 1 or 0)
		end
		assert.are.equals(15, #result.slots + late)
	end)

	it("wishes for items that simulate does not block", function()
		for _, slot in ipairs({ "Ring 1", "Helmet", "Body Armour", "Weapon 1" }) do
			local result = ok("simulate", { equip = { slot = slot, text = wish({ slot = slot }).item, copyAugments = false } })
			assert.is_nil(result.blocked, slot .. ": " .. table.concat(result.blocked or { }, " "))
		end
	end)

	it("wishes for an empty slot, and for one with a unique, keeping its runes", function()
		build.itemsTab.slots["Ring 1"]:SetSelItemId(0)
		frame()
		local empty = wish({ slot = "Ring 1" })
		assert.is_nil(empty.worn)
		assert.is_true(empty.gain > 0)
		local gloves = wish({ slot = "Gloves" })
		assert.are.equals("Nightscale, Pauascale Gloves", gloves.worn)
		assert.is_truthy(gloves.item:find("Rarity: RARE", 1, true))
		assert.is_truthy(gloves.item:find("Rune: Courtesan Mannan's Rune of Cruelty", 1, true))
		assert.is_truthy(gloves.item:find("Rune: Thane Grannell's Rune of Mastery", 1, true))
	end)

	it("changes nothing, also while the user has a dialog open, and keeps the anoint of the item worn", function()
		local tab = build.itemsTab
		tab:SetDisplayItem(new("Item"):Item(tab.items[tab.slots["Belt"].selItemId]:BuildRaw()))
		main:OpenMessagePopup("Mine", "The user's own dialog")
		local dialog, revision = main.popups[1], build.outputRevision
		local saved, undos, redos, state = build:SaveDB("code"), #tab.undo, #tab.redo, tabState()
		local result = wish({ slot = "Amulet" })
		assert.is_truthy(result.item:find("Allocates Barbaric Strength", 1, true))
		assert.are.equals(dialog, main.popups[1])
		assert.are.equals(revision, build.outputRevision)
		assert.are.equals(saved, build:SaveDB("code"))
		assert.are.same({ undos, redos }, { #tab.undo, #tab.redo })
		assert.are.same(state, tabState())
	end)

	it("searches a little every frame, one at a time, and stops when the build changes", function()
		slowClock()
		local second, sort
		local result, message, frames = call("items_wishlist", { slot = "Ring 1" }, function(count)
			if count == 2 then
				second = fails("items_wishlist", { slot = "Ring 2" })
				sort = fails("items_craft", { action = "affix", item = craft({ action = "create", base = "Ruby Ring" }).item, sort_by = "Life" })
			elseif count == 40 then
				build.buildFlag = true
			end
		end)
		assert.is_nil(result)
		assert.are.equals("The build changed while the search ran; run it again.", message)
		assert.are.equals(41, frames)
		assert.are.equals("A search for wished items is still running; wait for its answer, then try again.", second)
		assert.are.equals(second, sort)
	end)
end)
