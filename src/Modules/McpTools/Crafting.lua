-- Path of Building
--
-- Module: MCP Tools - Crafting
-- The Items tab's crafting: Craft item..., a crafted item's prefixes and suffixes, Add modifier... and Anoint...,
-- run on a stand-in for the tab, so its own item and dialogs are left as they are. items_wishlist builds, with the
-- same crafting, the rare item that would do most for the build in a slot.
--
local T = ...

-- The Items tools' own helpers, so that items and slots read and choose here as there
local choose = assert(T.ChooseInDropdown, "the Crafting tools need the Items tools")
assert(T.Goals, "the Crafting tools need the goals")
assert(T.ItemModifiers, "the Crafting tools need the rules")
local findSlot = T.FindItemSlot
local modLines = T.ItemModLines

local t_insert = table.insert
local t_concat = table.concat
local t_sort = table.sort
local m_min = math.min
local m_max = math.max
local m_huge = math.huge
local s_format = string.format

-- Option and base lists come in pages of this many (at most OPTIONS_MAX).
local OPTIONS_PAGE = 25
local OPTIONS_MAX = 100

-- The longest item text the 'item' argument takes.
local ITEM_TEXT_MAX = 20000

-- Measured headless on a real build (Grim Pillars): the base types are 2.7 KB, a page of 100 bases 13 KB; a page
-- of 100 options is up to 11 KB (Desecrated modifiers of an amulet), 14 KB sorted by Full DPS; the anoint list's
-- 100 notables 17.6 KB, 19.5 KB sorted by Full DPS; an item made or changed 0.65 to 2 KB (a rare amulet with six
-- affixes). An item result holds the item's text and its mod lines, so one from the longest text the 'item'
-- argument takes is at most about twice that.
local MAX_BYTES = 2 * ITEM_TEXT_MAX + 4 * 1024

-- A sort by a stat calculates the build for a while every frame, then lets the window draw.
local FRAME_MS = 50
-- Measured headless on a real build (Grim Pillars, a level 93 Blood Mage): every anointable notable (875) in
-- 2.4 s, the 240 Desecrated modifiers of an amulet in about 1.7 s; the window spreads that over frames.
local SORT_TIMEOUT_SECONDS = 120

-- The sort or search running, by its deferred call's resolve, and what it is: one at a time.
local runningSort, runningName

local function clean(text)
	return (StripEscapes(tostring(text)):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

-- A name as a client may write it: without colour codes, case, or extra spaces.
local function plain(text)
	return clean(text):lower()
end

-- Up to 10 labels that contain the text asked for, to offer when nothing is called that.
local function closeLabels(labels, wanted)
	local close = { }
	local text = plain(wanted)
	for _, label in ipairs(labels) do
		if #close < 10 and text ~= "" and plain(label):find(text, 1, true) then
			t_insert(close, label)
		end
	end
	return close
end

------------------------------------------------------------------------------
-- What the game would not allow (Modules/McpTools/Rules)
------------------------------------------------------------------------------

-- Lesser, plain and Greater essences turn a magic item rare; Perfect ones and the corrupted ones work on a rare item.
local function essenceRarity(essence)
	return (essence.name:match("^Perfect ") or essence.tierLevel == 1) and "RARE" or "MAGIC"
end

local LOSES = "so a gain measured on the whole item counts a modifier that will be gone: take one off first (affix with "
	.. "'remove') to measure what is left."
local PERFECT_NOTE = "A Perfect or corrupted essence takes a random modifier off the item first, " .. LOSES
local DESECRATE_NOTE = "Desecrating a full item takes a random modifier off it first, " .. LOSES

-- Why nothing of a source can be put on the item, whatever is chosen. Custom is no source of the game's.
local function itemReasons(item, rules, sourceId)
	local reasons = { }
	if sourceId == "CUSTOM" then
		return reasons
	end
	for _, state in ipairs({ "corrupted", "mirrored", "sanctified" }) do
		if item[state] then
			t_insert(reasons, s_format("The item is %s: most methods of crafting cannot be used on it.", state))
		end
	end
	if not rules then
		return reasons
	end
	if sourceId == "ESSENCE" and rules.count.crafted >= rules.craftedAllowed then
		local names = "'" .. t_concat(rules.lines.crafted, "', '") .. "'"
		if rules.craftedAllowed == 1 then
			t_insert(reasons, "An item can have one crafted modifier, and this one has it: " .. names
				.. ". The rune Astrid's Creativity allows one more.")
		else
			t_insert(reasons, s_format("This item can have %d crafted modifiers, and has them: %s.", rules.craftedAllowed, names))
		end
	elseif sourceId == "DESECRATED" and (rules.count.desecrated > 0 or rules.unrevealed) then
		local line = rules.lines.desecrated[1]
		t_insert(reasons, "The item has a desecrated modifier already" .. (line and (" ('" .. line .. "')") or "")
			.. ": it cannot be desecrated again.")
	elseif sourceId == "PREFIX" or sourceId == "SUFFIX" then
		local kind, plural = "Prefix", "prefixes"
		if sourceId == "SUFFIX" then
			kind, plural = "Suffix", "suffixes"
		end
		if rules.count[kind] >= rules.limit[kind] then
			t_insert(reasons, rules.limit[kind] == 0 and s_format("This item can have no %s.", plural)
				or s_format("All %d %s are taken: '%s'.", rules.limit[kind], plural, t_concat(rules.lines[kind], "', '")))
		end
	end
	return reasons
end

-- Why a modifier of a list cannot be put on the item: one like it is there, or it is an essence for the other rarity.
-- without: the affix entry the modifier replaces.
local function optionReasons(item, rules, mod, essence, without)
	local reasons = { }
	local line = rules and T.SameModifier(item, rules, mod, without)
	if line then
		t_insert(reasons, s_format("The item has a modifier of this group already: '%s'.", line))
	end
	if essence and rules and item.rarity ~= essenceRarity(essence) then
		t_insert(reasons, s_format("This essence works on a %s item; this one is %s.", essenceRarity(essence):lower(), item.rarity:lower()))
	end
	return reasons[1] and T.Array(reasons) or nil
end

-- The marks the dialog leaves out, which the game's item text carries: a line of an essence is a crafted modifier (it
-- stays Custom, or Craft() would drop it), and each line is of a prefix or a suffix.
local function markAdded(item, from, mod, sourceId)
	for index = from, #item.explicitModLines do
		local modLine = item.explicitModLines[index]
		if mod.type == "Prefix" then
			modLine.prefix = true
		elseif mod.type == "Suffix" then
			modLine.suffix = true
		end
		modLine.crafted = modLine.crafted or sourceId == "ESSENCE" or nil
	end
end

------------------------------------------------------------------------------
-- The stand-in
------------------------------------------------------------------------------

-- A stand-in for the Items tab: the tab's own crafting functions run on it (methods, the build, the slots and
-- items read through to the tab), while the item they work on, the choices they remember and the item a
-- dialog gives when it is done stay on the stand-in. Its only control is the "Modifier sorting" dropdown,
-- left at Default: the affix lists are sorted here, a little per frame.
local function standIn(itemsTab, item, slotName)
	local sorting = new("DropDownControl"):DropDownControl(nil, { 0, 0, 0, 0 }, itemsTab.controls.craftingSorting.list)
	local proxy = setmetatable({ displayItem = item, controls = { craftingSorting = sorting } }, { __index = itemsTab })
	-- What the dialogs do with the item they make: here it is only kept
	function proxy:SetDisplayItem(newItem)
		self.displayItem = newItem
	end
	-- "Craft item..." opens the text editor for a new unique or relic
	function proxy:EditDisplayItemText()
		self.textEditorOpened = true
	end
	if slotName then
		-- Compared in the slot asked for, as when that slot's item is open in the editor
		function proxy:GetComparisonSlotNameForItem()
			return slotName
		end
	end
	return proxy
end

-- Open one of the tab's dialogs with open() and return its controls; the dialog is closed again once the call ends.
local function openDialog(open)
	local before = #main.popups
	open()
	if #main.popups ~= before + 1 then
		T.Fail("Path of Building did not open the dialog for this item.")
	end
	return main.popups[1].controls
end

-- The item to craft on: its text, or a copy of the item in a slot of the open build (as opening it in the
-- editor makes one). With a slot, the item is compared in that slot.
local function startItem(build, args)
	local itemsTab = build.itemsTab
	local slot = args.slot and findSlot(itemsTab, args.slot, "slot")
	if slot and not slot:IsShown() then
		T.Fail("slot: the window hides %s; give a slot it shows.", slot.slotName)
	end
	local slotItem = slot and itemsTab.items[slot.selItemId]
	local item
	if args.item then
		local parsed
		parsed, item = pcall(function()
			return new("Item"):Item(args.item)
		end)
		if not parsed or not item.base then
			T.Fail("item: Path of Building does not recognise this item's base type. Give the item's text as items_craft returns it, "
				.. "or as copying it in the game (Ctrl+C) or in Path of Building gives it.")
		end
		if slot and not itemsTab:IsItemValidForSlot(item, slot.slotName) then
			T.Fail("slot: '%s' does not go in %s.", item.name, slot.slotName)
		end
	elseif slotItem then
		item = new("Item"):Item(slotItem:BuildRaw())
		item.id = slotItem.id
	elseif slot then
		T.Fail("slot: %s is empty; give the item's text ('item').", slot.slotName)
	else
		T.Fail("Give the item to craft on: its text ('item', as 'create' returns it) or a slot of the open build ('slot').")
	end
	-- An item pasted from the game has a modifier's mark only on its line, which Craft() rebuilds from the affix
	local rules = T.ItemModifiers(item)
	for _, modifier in ipairs(rules and rules.known or { }) do
		local entry = modifier.entry
		entry.crafted, entry.desecrated, entry.fractured = modifier.crafted, modifier.desecrated, modifier.fractured
	end
	return item, slot and slot.slotName
end

------------------------------------------------------------------------------
-- Results
------------------------------------------------------------------------------

-- The affix dropdown of a crafted item's prefix or suffix, as the tab fills it (ItemsTab:UpdateAffixControl),
-- on a stand-in control. Its second value's and later sliders are left out: nothing here moves them.
local function affixControl(proxy, item, outputTable, index)
	local control = { slider = { }, rollSliders = { } }
	proxy:UpdateAffixControl(control, item, outputTable == "prefixes" and "Prefix" or "Suffix", outputTable, index)
	return control
end

-- A modifier's roll as the item has it: one for all its values, or one per value when they were rolled apart.
local function itemRoll(range)
	if type(range) ~= "table" then
		return type(range) == "number" and range or nil
	end
	for i = 2, #range do
		if range[i] ~= range[1] then
			return T.Array(copyTable(range))
		end
	end
	return range[1]
end

-- A crafted item's prefixes and suffixes as its dropdowns and roll sliders show them.
local function affixSlots(proxy, item)
	local slots = { }
	for _, outputTable in ipairs({ "prefixes", "suffixes" }) do
		for index = 1, item[outputTable].limit or (item.affixLimit / 2) do
			local affix = item[outputTable][index]
			local mod = affix and item.affixes[affix.modId]
			local entry = { type = outputTable == "prefixes" and "prefix" or "suffix", index = index }
			if mod then
				local control = affixControl(proxy, item, outputTable, index)
				local chosen = control.list[control.selIndex]
				local position = type(chosen) == "table" and isValueInArray(chosen.modList, affix.modId)
				entry.id = affix.modId
				entry.affix = mod.affix
				entry.lines = T.Array(T.LinesAt(mod, affix.range or 0.5))
				if position and #chosen.modList > 1 then
					entry.tier = #chosen.modList - position + 1
					entry.tiers = #chosen.modList
				end
				entry.roll = itemRoll(affix.range)
				entry.fractured = affix.fractured or nil
			else
				entry.empty = true
			end
			t_insert(slots, entry)
		end
	end
	return T.Array(slots)
end

-- What every action that gives an item returns: its text, to pass on or equip, and what it holds.
local function itemResult(proxy, item, extra)
	local result = extra or { }
	result.item = item:BuildRaw()
	result.name = item.name
	result.rarity = item.rarity
	result.base = item.baseName
	result.enchantMods = modLines(item, item.enchantModLines)
	result.runeMods = modLines(item, item.runeModLines)
	result.implicitMods = modLines(item, item.implicitModLines)
	result.explicitMods = modLines(item, item.explicitModLines)
	if item.crafted then
		result.affixes = affixSlots(proxy, item)
	end
	-- What holds for the item as it was, then for the one made
	local blocked = result.blocked or { }
	for _, reason in ipairs(T.ItemBlocked(item)) do
		t_insert(blocked, reason)
	end
	result.blocked = blocked[1] and T.Array(blocked) or nil
	result.freePrefixes, result.freeSuffixes = T.FreeModifiers(item)
	return result
end

------------------------------------------------------------------------------
-- Sorting by a stat
------------------------------------------------------------------------------

-- The stat a sort_by names, among the dialogs' "Sort by" stats: by label or output key.
local function findSortStat(ref)
	local labels = { }
	for _, entry in ipairs(data.powerStatList) do
		if entry.stat and not entry.ignoreForItems then
			if plain(entry.label) == plain(ref) or entry.stat:lower() == plain(ref) then
				return entry
			end
			t_insert(labels, entry.label)
		end
	end
	T.Fail("sort_by: the dialogs sort by no stat '%s'. Their stats: %s.", tostring(ref), t_concat(labels, ", "))
end

local function finite(value)
	return type(value) == "number" and value == value and value ~= m_huge and value ~= -m_huge and value or nil
end

-- The decimals Path of Building's stat comparisons show a stat with: its side bar format's ("d" none, ".1f"
-- one), two more for a percentage kept as a fraction (Move speed); one for a stat the side bar does not show.
local function statDecimals(build, stat)
	for _, statData in ipairs(build.displayStats) do
		if statData.stat == stat and statData.fmt then
			local places = tonumber(statData.fmt:match("%.(%d)f")) or 0
			return (statData.pc or statData.mod) and places + 2 or places
		end
	end
	return 1
end

-- A sort value rounded as the comparisons show it, or nil when there is none.
local function rounded(value, places)
	value = finite(value)
	return value and round(value, places)
end

-- A modifier's value for the sort, as the dialogs work it out (getSortedModValue in ItemsTab): the item with the
-- modifier added (by addMod), calculated in its comparison slot.
local function sortedModValue(item, sortOption, calcFunc, slotName, addMod)
	local testItem = new("Item"):Item(item:BuildRaw())
	testItem.id = item.id
	addMod(testItem)
	testItem:BuildAndParseRaw()
	local output = calcFunc({ repSlotName = slotName, repItem = testItem }, sortOption.stat == "FullDPS")
	return data.powerStatList.GetFromOutput(output, sortOption)
end

-- The dialogs' order once sorted (sortModList in ItemsTab): the highest value first, then the list's own order.
local function sortByValue(options)
	t_sort(options, function(a, b)
		if a.sortValue ~= b.sortValue then
			return a.sortValue > b.sortValue
		end
		return a.defaultSortOrder < b.defaultSortOrder
	end)
end

-- Fail when the build changed since a sort (or 'what') started: another build opened (the build object is reused),
-- or a change waiting for the next frame's calculation.
local function checkUnchanged(build, itemsTab, revision, what)
	if main.mode ~= "BUILD" or build.itemsTab ~= itemsTab or build.buildFlag or build.outputRevision ~= revision then
		T.Fail("The build changed while the %s ran; run it again.", what or "sort")
	end
end

local function checkNoSortRunning()
	if runningSort and not T.Answered(runningSort) then
		T.Fail("%s is still running; wait for its answer, then try again.", runningName)
	end
end

-- Measure every option (measure(option) sets option.sortValue), a little every frame, then sort them as the
-- dialogs do and answer with finish().
local function measureOptions(build, options, measure, finish)
	checkNoSortRunning()
	return T.Defer(function(resolve)
		runningSort, runningName = resolve, "A sort by a stat"
		local itemsTab, revision = build.itemsTab, build.outputRevision
		local done = 0
		return function()
			checkUnchanged(build, itemsTab, revision)
			local start = GetTime()
			while done < #options do
				done = done + 1
				measure(options[done])
				if GetTime() - start >= FRAME_MS then
					break
				end
			end
			if done < #options then
				return
			end
			T.Settle(resolve, function()
				sortByValue(options)
				return finish()
			end)
		end
	end, SORT_TIMEOUT_SECONDS)
end

-- A page of options as a listing returns them, with each one's value and change when sorted (rounded to places), and
-- why one cannot be chosen (reasonsOf). Those that can come first.
local function optionsPage(options, args, describe, sort, current, places, reasonsOf)
	local entries, blocked = { }, { }
	for _, option in ipairs(options) do
		local entry = describe(option)
		if sort then
			local value = finite(option.sortValue)
			entry.value = rounded(value, places)
			entry.change = value and current and rounded(value - current, places) or nil
		end
		entry.blocked = reasonsOf and reasonsOf(option) or nil
		t_insert(entry.blocked and blocked or entries, entry)
	end
	for _, entry in ipairs(blocked) do
		t_insert(entries, entry)
	end
	return T.Page(entries, args, OPTIONS_PAGE, OPTIONS_MAX)
end

-- Keep the options whose label contains 'search'.
local function searched(options, search, labelOf)
	if not search then
		return options
	end
	local text = plain(search)
	local kept = { }
	for _, option in ipairs(options) do
		if plain(labelOf(option)):find(text, 1, true) then
			t_insert(kept, option)
		end
	end
	return kept
end

-- A listing's options, sorted by args.sort_by when given (deferred): result(options, sort, current, places)
-- makes the answer, with the stat's current value and the decimals to round values to.
local function listOptions(build, args, options, addModFor, item, slotName, result)
	if not args.sort_by then
		return result(options)
	end
	local sortOption = findSortStat(args.sort_by)
	local calcFunc = build.calcsTab:GetMiscCalculator()
	local useFullDPS = sortOption.stat == "FullDPS"
	local current = finite(data.powerStatList.GetFromOutput(calcFunc({ repSlotName = slotName, repItem = item }, useFullDPS), sortOption))
	local places = statDecimals(build, sortOption.stat)
	for index, option in ipairs(options) do
		option.defaultSortOrder = index
	end
	return measureOptions(build, options, function(option)
		option.sortValue = sortedModValue(item, sortOption, calcFunc, slotName, addModFor(option))
	end, function()
		return result(options, { stat = sortOption.label, current = rounded(current, places) }, current, places)
	end)
end

------------------------------------------------------------------------------
-- Actions
------------------------------------------------------------------------------

local actions = { }

-- The rarities "Craft item..." offers, by the names the client gives.
local function findRarity(list, ref)
	local names = { }
	for index, entry in ipairs(list) do
		if plain(entry.label) == plain(ref) or entry.rarity:lower() == plain(ref) then
			return index
		end
		t_insert(names, clean(entry.label))
	end
	T.Fail("rarity: 'Craft item...' offers no rarity '%s'. It offers: %s.", tostring(ref), t_concat(names, ", "))
end

-- The base types "Craft item..." lists in its Type dropdown, by name.
local function findBaseType(build, ref)
	for _, typeName in ipairs(build.data.itemBaseTypeList) do
		if typeName:lower() == plain(ref) then
			return typeName
		end
	end
	T.Fail("base_type: 'Craft item...' lists no type '%s'. Its types: %s.", tostring(ref), t_concat(build.data.itemBaseTypeList, ", "))
end

-- A base by name (or by the label its dropdown shows): its type's position and its position in that type's list.
local function findBase(build, ref)
	local wanted = plain(ref)
	local byLabel, names = { }, { }
	for typeIndex, typeName in ipairs(build.data.itemBaseTypeList) do
		for baseIndex, entry in ipairs(build.data.itemBaseLists[typeName]) do
			if entry.name:lower() == wanted then
				return typeIndex, baseIndex
			elseif plain(entry.label) == wanted then
				t_insert(byLabel, { typeIndex, baseIndex, entry.name })
			end
			t_insert(names, entry.name)
		end
	end
	if #byLabel == 1 then
		return byLabel[1][1], byLabel[1][2]
	elseif byLabel[1] then
		local which = { }
		for _, found in ipairs(byLabel) do
			t_insert(which, found[3])
		end
		T.Fail("base: several bases are called '%s': %s; give the whole name.", tostring(ref), t_concat(which, ", "))
	end
	local close = closeLabels(names, ref)
	T.Fail("base: Path of Building has no item base '%s'.%s", tostring(ref),
		close[1] and s_format(" Close names: %s.", t_concat(close, ", ")) or " Find it with action 'bases'.")
end

-- "Craft item...": its Type and Base lists.
function actions.bases(build, args)
	local data = build.data
	if not args.base_type and not args.search then
		local types = { }
		for _, typeName in ipairs(data.itemBaseTypeList) do
			t_insert(types, { type = typeName, bases = #data.itemBaseLists[typeName] })
		end
		return { baseTypes = T.Array(types), note = "Give base_type or search to list bases." }
	end
	local wantedType = args.base_type and findBaseType(build, args.base_type)
	local text = args.search and plain(args.search)
	local bases = { }
	for _, typeName in ipairs(data.itemBaseTypeList) do
		if not wantedType or typeName == wantedType then
			for _, entry in ipairs(data.itemBaseLists[typeName]) do
				local implicit = entry.base.implicit
				if not text or entry.name:lower():find(text, 1, true) or (implicit and implicit:lower():find(text, 1, true)) then
					local implicits = { }
					for line in (implicit or ""):gmatch("[^\n]+") do
						t_insert(implicits, line)
					end
					t_insert(bases, {
						name = entry.name,
						type = typeName,
						levelReq = entry.base.req and entry.base.req.level or nil,
						implicits = implicits[1] and T.Array(implicits) or nil,
					})
				end
			end
		end
	end
	local page, paging = T.Page(bases, args, OPTIONS_PAGE, OPTIONS_MAX)
	return { bases = page, page = paging }
end

-- "Craft item...": Rarity, Name, Type and Base, then Create.
function actions.create(build, args)
	if not args.base then
		T.Fail("create: give the base ('base'); action 'bases' lists them.")
	end
	local itemsTab = build.itemsTab
	local proxy = standIn(itemsTab, nil)
	local controls = openDialog(function()
		proxy:CraftItem()
	end)
	controls.rarity.selIndex = findRarity(controls.rarity.list, args.rarity or "Rare")
	if args.name then
		if args.name:find("%c") then
			T.Fail("name: give it without line breaks, tabs or other control characters.")
		elseif not controls.title:IsShown() then
			T.Fail("name: only rare, unique and relic items have a name in 'Craft item...'.")
		end
		controls.title:SetText(args.name)
	end
	local typeIndex, baseIndex = findBase(build, args.base)
	choose(controls.type, typeIndex)
	controls.base.selIndex = baseIndex
	controls.save.onClick()
	local item = proxy.displayItem
	local notes = { }
	if controls.rarity.list[controls.rarity.selIndex].rarity ~= item.rarity then
		t_insert(notes, s_format("Path of Building makes this base %s at most, as 'Craft item...' does.", item.rarity:lower()))
	end
	if proxy.textEditorOpened then
		t_insert(notes, "Path of Building makes a new unique or relic without modifiers and opens its text editor for them: "
			.. "write them into the returned text.")
	elseif item.crafted then
		t_insert(notes, "Choose its prefixes and suffixes with action 'affix'; 'modifier' adds others.")
	end
	return itemResult(proxy, item, { note = notes[1] and t_concat(notes, " ") or nil })
end

-- The affix dropdown's choice of a tier and roll (the displayItemAffix controls' selFunc and their slider):
-- the tier's mod at the roll, flipped where the tiers' ranges run the other way (its verifyRange).
local function verifyRange(item, entry, range, index)
	local modList = entry.modList
	local priorMod = index - 1 > 0 and item.affixes[modList[index - 1]] or nil
	local nextMod = index + 1 < #modList and item.affixes[modList[index + 1]] or nil
	local function getMinMax(mod)
		for _, line in ipairs(mod) do
			local min, max = line:match("%((%d[%d%.]*)%-(%d[%d%.]*)%)")
			if min and max then
				return tonumber(min), tonumber(max)
			end
		end
	end
	local function flipRange(modA, modB)
		local minA, maxA = getMinMax(modA)
		local minB, maxB = getMinMax(modB)
		if not minA or not minB or not maxA or not maxB then
			return false
		end
		local allInts = minA == math.floor(minA) and maxA == math.floor(maxA) and minB == math.floor(minB) and maxB == math.floor(maxB)
		if allInts then
			if minA < minB then
				return minA + 1 == maxB
			else
				return minA - 1 == maxB
			end
		end
		return false
	end
	if priorMod then
		if flipRange(priorMod, item.affixes[modList[index]]) then
			range = 1 - range
		end
	elseif nextMod then
		if flipRange(item.affixes[modList[index]], nextMod) then
			range = 1 - range
		end
	end
	return range
end

-- How far inside a tier's part of the slider a roll at its edge is put: far below any roll that matters, far above
-- floating point error.
local ROLL_MARGIN = 1e-6

-- The roll slider's value for the tier at a position in a series and a roll within it. The slider spans every
-- tier and picks one with ceil(value * tiers): a roll at a tier's edge, taken exactly, can land in the tier next
-- to it ((7 - 1 + 1) / 25 * 25 is just above 7), so the value is kept a margin inside the tier.
local function sliderValue(position, tiers, roll)
	return (position - 1 + m_min(m_max(roll, ROLL_MARGIN), 1 - ROLL_MARGIN)) / tiers
end

-- Choose an option of an affix dropdown at a roll (0 to 1), as its selFunc and slider do; with a series of tiers,
-- the one at 'position'.
local function setAffix(item, control, entry, roll, position)
	local affix = { modId = "None", fractured = item[control.outputTable][control.outputIndex].fractured }
	if type(entry) == "table" and entry.modId then
		affix.modId = entry.modId
		affix.range = roll
	elseif type(entry) == "table" and entry.modList then
		local slider = new("SliderControl"):SliderControl(nil, { 0, 0, 100, 16 })
		slider.divCount = #entry.modList
		slider.val = sliderValue(position, slider.divCount, roll)
		local index, range = slider:GetDivVal()
		if index ~= position then
			T.Fail("Path of Building's roll slider chose another tier than the one asked for; try a roll a little further from 0 or 1.")
		end
		-- The roll asked for, without the margin
		if math.abs(range - roll) <= 2 * ROLL_MARGIN then
			range = roll
		end
		affix.modId = entry.modList[index]
		affix.range = verifyRange(item, entry, range, index)
	end
	item[control.outputTable][control.outputIndex] = affix
	item:Craft()
end

-- What an affix option is called: its label, with each value a '#' when it has several tiers.
local function affixLabel(entry)
	return clean(entry.label)
end

-- Which prefix or suffix a call is about: the one asked for, or the first empty one.
local function affixIndex(item, args, outputTable, which)
	local count = item[outputTable].limit or (item.affixLimit / 2)
	local index = args.affix_index
	if index and index > count then
		T.Fail("affix_index: this item has %d %s%s.", count, which, count == 1 and "" or "es")
	elseif index then
		return index
	elseif args.remove then
		T.Fail("remove: give affix_index, the %s to remove.", which)
	end
	for i = 1, count do
		if item[outputTable][i].modId == "None" then
			return i
		end
	end
	T.Fail("Every %s of this item is chosen; give affix_index, the one to replace (or remove).", which)
end

-- What a prefix or suffix dropdown offers, as 'affix' lists it without a modifier.
local function affixListing(build, args, item, proxy, options, outputTable, slot, reasons)
	options = searched(options, args.search, affixLabel)
	local rules = T.ItemModifiers(item)
	return listOptions(build, args, options, function(entry)
		-- As the Modifier sorting does: the tier at the default affix quality, at that roll
		local modId = entry.modList[1 + round((#entry.modList - 1) * main.defaultItemAffixQuality)]
		return function(testItem)
			testItem[outputTable][slot.index] = { modId = modId, range = main.defaultItemAffixQuality }
			testItem:Craft()
		end
	end, item, proxy:GetComparisonSlotNameForItem(item), function(list, sort, current, places)
		local page, paging = optionsPage(list, args, function(entry)
			local best = { }
			for _, line in ipairs(item.affixes[entry.modList[#entry.modList]]) do
				t_insert(best, line)
			end
			return {
				label = affixLabel(entry),
				tiers = #entry.modList > 1 and #entry.modList or nil,
				best = T.Array(best),
				bestId = entry.modList[#entry.modList],
			}
		end, sort, current, places, function(entry)
			return optionReasons(item, rules, item.affixes[entry.modList[1]], nil, item[outputTable][slot.index])
		end)
		return { affixSlot = slot, sort = sort, options = page, page = paging, blocked = reasons[1] and T.Array(reasons) or nil,
			note = "Give one of these labels, or a mod id, as 'modifier', with 'tier' (1 is the best) and 'roll'." }
	end)
end

-- The option a client names in a prefix or suffix dropdown, by mod id (that exact tier) or by label, and the position of
-- its tier in the option's series.
local function findAffixOption(options, args, slot)
	for _, entry in ipairs(options) do
		local at = isValueInArray(entry.modList, args.modifier)
		if at then
			return entry, at
		end
	end
	local labels, found = { }, { }
	for _, entry in ipairs(options) do
		t_insert(labels, affixLabel(entry))
		if plain(entry.label) == plain(args.modifier) then
			t_insert(found, entry)
		end
	end
	if #found > 1 then
		T.Fail("modifier: several %ss are '%s'; give the mod id of the one meant (bestId in the listing).", slot.type, args.modifier)
	elseif not found[1] then
		local close = closeLabels(labels, args.modifier)
		T.Fail("modifier: %s %d offers no '%s' for this item.%s", slot.type, slot.index, args.modifier,
			close[1] and s_format(" Close ones: %s.", t_concat(close, "; ")) or " Leave 'modifier' out to list what it offers.")
	end
	local chosen = found[1]
	local tiers = #chosen.modList
	local tier = args.tier or 1
	if tier > tiers then
		T.Fail("tier: '%s' has %d tier%s for this item.", affixLabel(chosen), tiers, tiers == 1 and "" or "s")
	end
	return chosen, tiers - tier + 1
end

-- The prefix or suffix dropdowns of a crafted magic or rare item.
function actions.affix(build, args, item, proxy, slotName)
	if not item.crafted then
		T.Fail("affix: only items made with action 'create' as magic or rare (Path of Building's crafted items) have prefix and "
			.. "suffix dropdowns; use action 'modifier' to add modifiers to other magic and rare items.")
	end
	if args.sort_by and item.clusterJewel then
		T.Fail("sort_by: the editor offers no Modifier sorting for cluster jewels.")
	end
	local outputTable = args.affix_type == "suffix" and "suffixes" or "prefixes"
	local which = outputTable == "prefixes" and "prefix" or "suffix"
	local index = affixIndex(item, args, outputTable, which)
	local control = affixControl(proxy, item, outputTable, index)
	local slot = { type = which, index = index }
	local reasons = itemReasons(item, nil, "AFFIX")
	if args.remove then
		setAffix(item, control, control.list[1])
		return itemResult(proxy, item, { removed = slot, blocked = reasons })
	end
	local options = { }
	for i = 2, #control.list do
		t_insert(options, control.list[i])
	end
	if not args.modifier then
		return affixListing(build, args, item, proxy, options, outputTable, slot, reasons)
	end
	local chosen, position = findAffixOption(options, args, slot)
	for _, reason in ipairs(optionReasons(item, T.ItemModifiers(item), item.affixes[chosen.modList[position]], nil, item[outputTable][index]) or { }) do
		t_insert(reasons, reason)
	end
	setAffix(item, control, chosen, args.roll or main.defaultItemAffixQuality or 0.5, position)
	return itemResult(proxy, item, { set = slot, blocked = reasons })
end

-- A mod line naming a passive by id, named by the passive's name (checkLineForAllocates in ItemsTab).
local function checkLineForAllocates(line, nodes)
	if nodes and line:match("Allocates") then
		local nodeId = tonumber(line:match("%d+"))
		if nodes[nodeId] then
			return "Allocates " .. nodes[nodeId].name
		end
	end
	return line
end

-- Ids of Path of Building's mod tables, so an option can be named by a key that does not change.
local function modIds(build, item)
	local ids = { }
	for _, pool in ipairs({ item.affixes or { }, data.itemMods.Exclusive or { }, data.itemMods.Jewel or { }, build.data.itemMods.Desecrated or { } }) do
		for id, mod in pairs(pool) do
			if type(mod) == "table" and not ids[mod] then
				ids[mod] = id
			end
		end
	end
	return ids
end

-- "Add modifier...": its Source, its Modifier list (or the custom line), then Add.
function actions.modifier(build, args, item, proxy, slotName)
	if item.rarity ~= "MAGIC" and item.rarity ~= "RARE" then
		T.Fail("modifier: the editor offers 'Add modifier...' only for magic and rare items.")
	end
	local controls = openDialog(function()
		proxy:AddCustomModifierToDisplayItem()
	end)
	local sources = controls.source.list
	local labels = { }
	for _, entry in ipairs(sources) do
		t_insert(labels, entry.label)
	end
	local ref = args.source or (args.custom and "Custom")
	if ref then
		local index
		for i, entry in ipairs(sources) do
			if plain(entry.label) == plain(ref) or entry.sourceId:lower() == plain(ref) then
				index = i
			end
		end
		if not index then
			T.Fail("source: 'Add modifier...' offers no source '%s' for this item. It offers: %s.", tostring(ref), t_concat(labels, ", "))
		end
		choose(controls.source, index)
	end
	local source = sources[controls.source.selIndex]
	if source.sourceId == "CUSTOM" then
		if not args.custom then
			T.Fail("custom: give the modifier line to add with source Custom.")
		end
		controls.custom:SetText(args.custom)
		controls.save.onClick()
		return itemResult(proxy, proxy.displayItem, { added = args.custom, source = source.label })
	elseif args.custom then
		T.Fail("custom: a custom line goes with source Custom, not %s.", source.label)
	end
	local ids = modIds(build, item)
	local modList = controls.modSelect.list
	local function label(entry)
		return clean(entry.label)
	end
	local rules = T.ItemModifiers(item)
	local reasons = itemReasons(item, rules, source.sourceId)
	local loses = source.sourceId == "DESECRATED" and rules.count.all >= rules.limit.all and DESECRATE_NOTE
	if not args.modifier then
		local options = { }
		for _, entry in ipairs(modList) do
			t_insert(options, entry)
		end
		options = searched(options, args.search, label)
		return listOptions(build, args, options, function(entry)
			-- As the dialog's Sort by adds it
			return function(testItem)
				for _, line in ipairs(entry.mod) do
					t_insert(testItem.explicitModLines, { line = checkLineForAllocates(line, build.spec.nodes), modTags = entry.mod.modTags, [entry.type] = true })
				end
			end
		end, item, proxy:GetComparisonSlotNameForItem(item), function(list, sort, current, places)
			local page, paging = optionsPage(list, args, function(entry)
				return { label = label(entry), id = ids[entry.mod] }
			end, sort, current, places, function(entry)
				return optionReasons(item, rules, entry.mod, entry.essence)
			end)
			local note = "Give one of these labels or ids as 'modifier'."
			local lost = loses or source.sourceId == "ESSENCE" and item.rarity == "RARE" and PERFECT_NOTE
			return { source = source.label, sources = T.Array(labels), sort = sort, options = page, page = paging,
				blocked = reasons[1] and T.Array(reasons) or nil, note = lost and (note .. " " .. lost) or note }
		end)
	end
	local found = { }
	for index, entry in ipairs(modList) do
		if ids[entry.mod] == args.modifier or plain(entry.label) == plain(args.modifier) then
			t_insert(found, index)
		end
	end
	if #found > 1 then
		T.Fail("modifier: several %s modifiers are '%s'; give the id of the one meant.", source.label, args.modifier)
	elseif not found[1] then
		local all = { }
		for _, entry in ipairs(modList) do
			t_insert(all, label(entry))
		end
		local close = closeLabels(all, args.modifier)
		T.Fail("modifier: %s offers no '%s' for this item.%s", source.label, args.modifier,
			close[1] and s_format(" Close ones: %s.", t_concat(close, "; ")) or " Leave 'modifier' out to list what it offers.")
	end
	local chosen = modList[found[1]]
	for _, reason in ipairs(optionReasons(item, rules, chosen.mod, chosen.essence) or { }) do
		t_insert(reasons, reason)
	end
	local lineCount = #item.explicitModLines
	controls.modSelect.selIndex = found[1]
	controls.save.onClick()
	local made = proxy.displayItem
	markAdded(made, lineCount + 1, chosen.mod, source.sourceId)
	local rarity = chosen.essence and essenceRarity(chosen.essence)
	if rarity == "MAGIC" and item.rarity == "MAGIC" then
		-- As in the game, where it turns the item rare
		made.rarity, made.title = "RARE", "New Item"
		made:BuildAndParseRaw()
	end
	local lost = loses or rarity == "RARE" and item.rarity == "RARE" and PERFECT_NOTE
	return itemResult(proxy, made, { added = label(chosen), source = source.label, blocked = reasons, note = lost or nil })
end

-- Whether the editor offers Anoint... for an item (isAnointable in ItemsTab).
local function isAnointable(item)
	return item.canBeAnointed or item.base.type == "Amulet"
end

-- Whether the editor shows the button for an anoint slot (Anoint..., Anoint 2... to Anoint 4...).
local function anointSlotShown(item, slot)
	local count = #item.enchantModLines
	if slot == 1 then
		return true
	elseif slot == 2 then
		return item.canHaveTwoEnchants and count > 0
	elseif slot == 3 then
		return item.canHaveThreeEnchants and count > 1
	end
	return item.canHaveFourEnchants and count > 2
end

-- Run the anoint list's builder (NotableDBControl:ListBuilder) to the end, at once.
local function buildNotableList(list)
	local builder = coroutine.create(list.ListBuilder)
	while coroutine.status(builder) ~= "dead" do
		local resumed, err = coroutine.resume(builder, list)
		if not resumed then
			error(err, 0)
		end
	end
end

-- A notable as the anoint list describes it.
local function describeNotable(build, node)
	local stats = { }
	for _, line in ipairs(node.sd or { }) do
		local text = clean(line)
		if text ~= "" then
			t_insert(stats, text)
		end
	end
	return {
		id = node.id,
		name = clean(node.dn),
		stats = T.Array(stats),
		emotions = node.recipe and T.Array(copyTable(node.recipe, true)) or nil,
		allocated = build.spec.allocNodes[node.id] and true or nil,
	}
end

-- Anoint the dialog's item with a notable of its list, or remove the anoint (nil), as its buttons do.
local function anointWith(build, item, proxy, controls, slot, node)
	local before = proxy:getAnoint(item)
	controls.notableDB.selValue = node
	controls.save.onClick()
	local result = itemResult(proxy, proxy.displayItem, { anointSlot = slot })
	-- As the Anoint button's tooltip says
	if node and build.spec.allocNodes[node.id] then
		result.note = s_format("Anointing %s changes nothing because this node is already allocated on the tree.", node.dn)
	elseif node and isValueInArray(before, node.dn) then
		result.note = s_format("Anointing %s changes nothing because this node is already anointed.", node.dn)
	end
	return result
end

-- The notable a client names among those the anoint list offers; fails with close names.
local function findNotable(list, ref)
	buildNotableList(list)
	local names = { }
	for _, node in ipairs(list.list) do
		if plain(node.dn) == plain(ref) then
			return node
		end
		t_insert(names, clean(node.dn))
	end
	local close = closeLabels(names, ref)
	T.Fail("notable: no notable '%s' can be anointed.%s", ref,
		close[1] and s_format(" Close names: %s.", t_concat(close, ", ")) or " Leave 'notable' out to list them, with 'search'.")
end

-- Run the anoint list's builder a little every frame until it is done, then finish(values), values being the stat's change
-- for each notable. The list writes its values on the tree's notables, which the window's own anoint list shares: they hold
-- this list's values during its turns only.
local function sortNotables(build, list, finish)
	checkNoSortRunning()
	local builder = coroutine.create(list.ListBuilder)
	return T.Defer(function(resolve)
		runningSort, runningName = resolve, "A sort by a stat"
		local itemsTab, revision = build.itemsTab, build.outputRevision
		local values, theirs = { }, { }
		local NONE = { }
		return function()
			checkUnchanged(build, itemsTab, revision)
			for _, node in pairs(list.db) do
				local value = node.measuredPower
				theirs[node] = value == nil and NONE or value
				node.measuredPower = values[node]
			end
			local resumed, err = coroutine.resume(builder, list)
			for _, node in pairs(list.db) do
				values[node] = node.measuredPower
				local value = theirs[node]
				node.measuredPower = value ~= NONE and value or nil
			end
			if not resumed then
				error(err, 0)
			end
			if coroutine.status(builder) ~= "dead" then
				return
			end
			T.Settle(resolve, finish, values)
		end
	end, SORT_TIMEOUT_SECONDS)
end

-- "Anoint...": the anoint list (search and Sort by), then Anoint, or Remove.
function actions.anoint(build, args, item, proxy)
	if not isAnointable(item) then
		T.Fail("anoint: the editor offers Anoint... only for amulets and items that can be anointed.")
	end
	local slot = args.anoint_slot or 1
	if not anointSlotShown(item, slot) then
		T.Fail("anoint_slot: the editor shows no 'Anoint %d...' for this item (each further anoint needs the item to allow it and the one before it taken).", slot)
	end
	local controls = openDialog(function()
		proxy:AnointDisplayItem(slot)
	end)
	local list = controls.notableDB
	if args.remove then
		return anointWith(build, item, proxy, controls, slot, nil)
	end
	if args.notable then
		local node = findNotable(list, args.notable)
		local result = anointWith(build, item, proxy, controls, slot, node)
		result.anointed = clean(node.dn)
		return result
	end
	if args.search then
		list.controls.search:SetText(args.search)
	end
	local function listing(values, places)
		local entries = { }
		for _, node in ipairs(list.list) do
			local entry = describeNotable(build, node)
			if values then
				entry.change = rounded(values[node], places)
			end
			t_insert(entries, entry)
		end
		local page, paging = T.Page(entries, args, OPTIONS_PAGE, OPTIONS_MAX)
		return { anointSlot = slot, current = T.Array(proxy:getAnoint(item)), sort = values and list.sortDetail.label or nil,
			notables = page, page = paging, note = "Give one of these names as 'notable'." }
	end
	if not args.sort_by then
		buildNotableList(list)
		return listing()
	end
	local stat = findSortStat(args.sort_by)
	for index, entry in ipairs(list.controls.sort.list) do
		if entry.stat == stat.stat then
			choose(list.controls.sort, index)
		end
	end
	return sortNotables(build, list, function(values)
		return listing(values, statDecimals(build, stat.stat))
	end)
end

T.Tool {
	name = "items_craft",
	title = "Craft an item",
	description = "Crafts an item with the Items tab's own crafting and returns its text; nothing in the build or the Items tab "
		.. "changes (try the item with simulate, equip it with items_set 'text'). Every action but 'bases' and 'create' starts "
		.. "from an item: its text ('item', as a previous call returns it) or the item in a slot of the open build ('slot'); with "
		.. "a slot the item is compared in that slot, else where Path of Building compares it. Actions: 'bases' ('Craft item...' "
		.. "base types, or the bases of 'base_type' or matching 'search'); 'create' (a new item of 'base', 'rarity' Rare by "
		.. "default, optional 'name'; magic and rare ones are crafted items, with prefix and suffix dropdowns); 'affix' (a crafted "
		.. "item's prefix or suffix dropdown: 'affix_type', 'affix_index' (default the first empty), 'modifier' by label or mod "
		.. "id, 'tier' 1 the best, 'roll' 0 to 1, or 'remove'); 'modifier' ('Add modifier...' on a magic or rare item: 'source' "
		.. "Prefix, Suffix (items not crafted), Essence, Desecrated, Rune-Influenced, Bloodmarked, Emotion (jewels) as the dialog offers "
		.. "them for the item, then 'modifier' by label or id (Bloodmarked ones by label; they come fractured); or 'custom' with a line); 'anoint' ('Anoint...' on amulets and "
		.. "anointable items: 'notable' by name, 'anoint_slot', or 'remove'). Left without 'modifier' or 'notable', an action "
		.. "lists its options instead, in pages, narrowed by 'search'; 'sort_by' a stat (Full DPS, Life, Energy Shield, ...) "
		.. "orders them as the dialogs' Sort by does, calculating the build with each option, a little every frame (anoints "
		.. "and long lists take a few seconds), and gives each option's value and change; damage taken is negated so that "
		.. "less sorts first. One sort runs at a time; if the build changes meanwhile it stops and says to run it again. "
		.. "'blocked', on options and results, says what the game would not allow; options without it come first.",
	readOnly = true,
	idempotent = true,
	usesDialog = true,
	maxBytes = MAX_BYTES,
	input = {
		action = { type = "string", enum = { "bases", "create", "affix", "modifier", "anoint" }, description = "What to do." },
		item = { type = "string", maxLength = ITEM_TEXT_MAX, description = "The item to start from: its text, as 'create' or a previous call returns it, or as copied from the game or Path of Building." },
		slot = { type = "string", maxLength = 100, description = "A slot of the open build ('Amulet', 'Ring 2'): its item is the one to start from when 'item' is left out, and the item is compared there." },
		base_type = { type = "string", maxLength = 100, description = "bases: the type, as 'Craft item...' lists it ('Amulet', 'Body Armour: Armour')." },
		search = { type = "string", maxLength = 100, description = "bases: part of a base's name or implicit; affix, modifier: part of an option's label; anoint: the anoint list's search (names and stats)." },
		base = { type = "string", maxLength = 100, description = "create: the base ('Solar Amulet')." },
		rarity = { type = "string", maxLength = 20, description = "create: Normal, Magic, Rare (default), Unique or Relic." },
		name = { type = "string", maxLength = 100, description = "create: the name of a rare, unique or relic item." },
		affix_type = { type = "string", enum = { "prefix", "suffix" }, description = "affix: prefix (default) or suffix." },
		affix_index = { type = "integer", minimum = 1, maximum = 6, description = "affix: which prefix or suffix (default the first empty one)." },
		tier = { type = "integer", minimum = 1, maximum = 30, description = "affix: the tier, 1 the best (default 1)." },
		roll = { type = "number", minimum = 0, maximum = 1, description = "affix: the roll within the tier, 0 the lowest, 1 the highest (default Path of Building's affix quality option)." },
		remove = { type = "boolean", description = "affix: empty the prefix or suffix at affix_index; anoint: remove the anoint in anoint_slot." },
		source = { type = "string", maxLength = 30, description = "modifier: the dialog's Source (default its first)." },
		modifier = { type = "string", maxLength = 500, description = "affix, modifier: the option, by the label or id a listing gives." },
		custom = { type = "string", maxLength = 500, description = "modifier: a modifier line to add as Custom." },
		notable = { type = "string", maxLength = 100, description = "anoint: the notable to anoint, by name." },
		anoint_slot = { type = "integer", minimum = 1, maximum = 4, description = "anoint: which anoint (Anoint... is 1, the default; Anoint 2... to 4... where the item allows)." },
		sort_by = { type = "string", maxLength = 50, description = "affix, modifier, anoint listings: order by a stat, as the dialogs' Sort by ('Full DPS', 'Life')." },
		limit = T.PageArgs(OPTIONS_PAGE, OPTIONS_MAX).limit,
		offset = T.PageArgs(OPTIONS_PAGE, OPTIONS_MAX).offset,
	},
	required = { "action" },
	run = function(args)
		local build = T.Build()
		build:ProcessBuildFlag()
		local action = args.action
		if action == "bases" or action == "create" then
			return actions[action](build, args)
		end
		local item, slotName = startItem(build, args)
		local proxy = standIn(build.itemsTab, item, slotName)
		return actions[action](build, args, item, proxy, slotName)
	end,
}

------------------------------------------------------------------------------
-- Wished items
------------------------------------------------------------------------------

-- How many bases the search fills, those that do the most bare: the best one bare is often not the best one full.
local FILLED_BASES = 3
-- As it fills an item, at least this many of each list are measured again, and on until none left could win.
local REMEASURED = 3
-- How many other bases what was chosen is tried on, the best first, and how many times at most, as a better one is
-- filled up in turn.
local OTHER_BASES = 12
local ROUNDS = 3
-- A search of every slot starts no other one after this long, so that a heavy build gets an answer in time as well.
local LAST_SLOT_MS = 90 * 1000
-- An answer about every slot holds up to about 20 of them, each a few hundred bytes.
local WISH_MAX_BYTES = 32 * 1024

-- The gear slots besides the weapons, by their names without a number.
local GEAR = { ["Helmet"] = true, ["Body Armour"] = true, ["Gloves"] = true, ["Boots"] = true, ["Amulet"] = true,
	["Ring"] = true, ["Belt"] = true }

-- What a slot takes: a jewel, a weapon or off-hand, or its own name's base type ("Ring 2" takes a Ring); nil for
-- flasks, charms and the others, which nothing is looked for in.
local function slotType(build, slot)
	if slot.nodeId then
		local node = build.spec.nodes[slot.nodeId]
		return not (node and node.charmSocket) and "Jewel" or nil
	elseif slot.slotName:find("Jewel Socket") then
		return "Jewel"
	elseif slot.weaponSet then
		return "Weapon"
	end
	local name = slot.slotName:gsub(" %d$", "")
	return GEAR[name] and name or nil
end

-- Why nothing can be looked for in a slot, to follow "is"; nil when something can.
local function whyNot(build, slot, kind, base)
	if slot.weaponSet and slot.weaponSet ~= build.calcsTab.mainEnv.weaponSet then
		return "in the weapon set the calculation does not use"
	elseif kind == "Weapon" and not base and not build.itemsTab.items[slot.selItemId] then
		return "empty, so there is no type of weapon to look for without a 'base'"
	end
end

-- A new rare of a base as "Craft item..." makes one, without opening the dialog: its implicits with their tags, the
-- augment sockets of a martial weapon or armour (for runes to be copied into), its jewel sockets and variant, and no
-- prefix or suffix yet.
local function wishedRare(entry)
	local base = entry.base
	local lines = { "Rarity: RARE", "Wanted", entry.name }
	-- Some bases share a name (the Two-Stone Rings)
	if #(data.itemBasesByName[entry.name] or { }) > 1 then
		t_insert(lines, "Base Type Id: " .. base.id)
	end
	t_insert(lines, "Crafted: true")
	if base.socketLimit and (base.weapon or base.armour or base.tags.wand or base.tags.staff or base.tags.sceptre) then
		t_insert(lines, "Sockets: " .. ("S "):rep(base.socketLimit):sub(1, -2))
		for _ = 1, base.socketLimit do
			t_insert(lines, "Rune: None")
		end
	end
	if base.jewelSocketLimit then
		t_insert(lines, "Sockets: " .. ("J "):rep(base.jewelSocketLimit):sub(1, -2))
	end
	if base.variantList then
		for _, variant in ipairs(base.variantList) do
			t_insert(lines, "Variant: " .. variant)
		end
		t_insert(lines, "Selected Variant: 1")
	end
	local implicits = { }
	for line in (base.implicit or ""):gmatch("[^\n]+") do
		local tags = base.implicitModTypes and base.implicitModTypes[#implicits + 1]
		t_insert(implicits, tags and tags[1] and s_format("{tags:%s}%s", t_concat(tags, ","), line) or line)
	end
	t_insert(lines, "Implicits: " .. #implicits)
	for _, line in ipairs(implicits) do
		t_insert(lines, line)
	end
	local item = new("Item"):Item(t_concat(lines, "\n"))
	item:NormaliseQuality()
	item:BuildAndParseRaw()
	return item
end

-- The bases of a type worth measuring: of each kind (sub type, implicits, runeforged) the two of the highest level
-- up to maxLevel. Time-Lost jewels are left out.
local function basesOfType(build, baseType, maxLevel)
	local kinds, order = { }, { }
	for _, typeName in ipairs(build.data.itemBaseTypeList) do
		for _, entry in ipairs(build.data.itemBaseLists[typeName]) do
			local base = entry.base
			local level = base.req and base.req.level or 0
			if base.type == baseType and base.subType ~= "Radius" and not base.hidden and level <= maxLevel then
				local key = t_concat({ typeName, base.subType or "", ((base.implicit or ""):gsub("[%d%.]+", "#")),
					itemLib.getRuneforgedPrefix(entry.name) or "" }, "|")
				if not kinds[key] then
					kinds[key] = { }
					t_insert(order, key)
				end
				t_insert(kinds[key], { entry = entry, level = level })
			end
		end
	end
	local entries = { }
	for _, key in ipairs(order) do
		t_sort(kinds[key], function(a, b)
			if a.level ~= b.level then
				return a.level > b.level
			end
			return a.entry.name < b.entry.name
		end)
		for i = 1, m_min(2, #kinds[key]) do
			t_insert(entries, kinds[key][i].entry)
		end
	end
	return entries
end

-- The wished rares a slot's search measures, with the worn item's anoint and runes.
local function wishedBases(itemsTab, slot, entries)
	local bases = { }
	for _, entry in ipairs(entries) do
		local item = wishedRare(entry)
		if itemsTab:IsItemValidForSlot(item, slot.slotName) then
			itemsTab:CopyAnointsAndAugments(item, true, true, slot.slotName)
			t_insert(bases, { name = entry.name, item = item })
		end
	end
	return bases
end

-- The option of a prefix or suffix dropdown at a quality (0 to 1), as its slider sets it: the mod that far up its
-- tiers and the roll that far into the tier's range. A jewel's options are single mods.
local function atQuality(item, entry, quality)
	if entry.modId then
		return entry.modId, quality
	end
	local position = 1 + round((#entry.modList - 1) * quality)
	return entry.modList[position], verifyRange(item, entry, quality, position)
end

-- A copy of a crafted item with 'change' made to it, crafted again.
local function remake(item, change)
	local copy = new("Item"):Item(item:BuildRaw())
	change(copy)
	copy:Craft()
	copy:BuildAndParseRaw()
	return copy
end

-- visit(table, index, mod id or nil) for every prefix and suffix of a crafted item.
local function eachAffix(item, visit)
	for _, outputTable in ipairs({ "prefixes", "suffixes" }) do
		for index = 1, item[outputTable].limit or (item.affixLimit / 2) do
			local affix = item[outputTable][index]
			visit(outputTable, index, affix and affix.modId ~= "None" and affix.modId or nil)
		end
	end
end

-- The same modifiers on another base, or nil when one cannot be on it.
local function onBase(item, other)
	local fits = true
	local copy = remake(other, function(made)
		eachAffix(made, function(outputTable, index)
			local affix = item[outputTable][index]
			if affix and affix.modId ~= "None" then
				local mod = made.affixes[affix.modId]
				if not mod or made:GetModSpawnWeight(mod) <= 0 then
					fits = false
				else
					made[outputTable][index] = { modId = affix.modId, range = affix.range }
				end
			end
		end)
	end)
	return fits and copy or nil
end

local function byValue(a, b)
	if a.value ~= b.value then
		return a.value > b.value
	end
	return a.id < b.id
end

-- The rare the search reaches from one of the bases, with its score. The base is filled modifier by modifier, each the
-- one that gains most at the quality; then each place is tried once against the rest of its list, and what was chosen
-- is tried on the other bases. From a better one it goes on in the same way.
local function fillFrom(base, bases, proxy, quality, score)
	local item, itemScore = base.item, base.value
	-- Each modifier's gain when it was last measured on the way to a full item, and its roll at the quality
	local gains, rolls = { prefixes = { }, suffixes = { } }, { }
	-- The best of a place's list in it. A modifier's gain seldom grows as others are added, so those measured before
	-- are measured again from the best down: REMEASURED of the list, and on until none left could win.
	local function tryPlace(outputTable, index, swap)
		local current = item[outputTable][index] and item[outputTable][index].modId
		local list = { }
		for _, entry in ipairs(affixControl(proxy, item, outputTable, index).list) do
			if type(entry) == "table" then
				local modId, roll = atQuality(item, entry, quality)
				if modId ~= current then
					rolls[modId] = roll
					t_insert(list, { id = modId, value = gains[outputTable][modId] or m_huge })
				end
			end
		end
		t_sort(list, byValue)
		local best
		for i, option in ipairs(list) do
			if i > REMEASURED and option.value ~= m_huge and (swap or (best and best.gain or 0) >= option.value) then
				break
			end
			local made = remake(item, function(copy)
				copy[outputTable][index] = { modId = option.id, range = rolls[option.id] }
			end)
			local madeScore = score(made)
			local gain = madeScore - itemScore
			if not swap then
				gains[outputTable][option.id] = gain
			end
			if gain > 1e-6 and (not best or gain > best.gain) then
				best = { gain = gain, score = madeScore, item = made }
			end
		end
		return best
	end
	for _ = 1, ROUNDS do
		repeat
			local best, tried = nil, { }
			eachAffix(item, function(outputTable, index, modId)
				if not modId and not tried[outputTable] then
					tried[outputTable] = true
					local candidate = tryPlace(outputTable, index)
					if candidate and (not best or candidate.score > best.score) then
						best = candidate
					end
				end
			end)
			if best then
				item, itemScore = best.item, best.score
			end
		until not best
		eachAffix(item, function(outputTable, index, modId)
			local best = modId and tryPlace(outputTable, index, true)
			if best then
				item, itemScore = best.item, best.score
			end
		end)
		local from = base
		for i = 1, m_min(OTHER_BASES + 1, #bases) do
			local other = bases[i] ~= from and onBase(item, bases[i].item)
			local otherScore = other and score(other)
			if otherScore and otherScore > itemScore + 1e-6 then
				base, item, itemScore = bases[i], other, otherScore
			end
		end
		if base == from then
			break
		end
	end
	return { item = item, value = itemScore, base = base.name, gains = gains, rolls = rolls }
end

-- One slot's search: the best of what the bases that do most bare lead to, what each of its modifiers gives, and the
-- next best ones. measure(item) is the calculator's output with the item in the slot.
local function searchSlot(proxy, bases, quality, goals, measure)
	local function score(item)
		return goals.score(measure(item))
	end
	for order, base in ipairs(bases) do
		base.value, base.id = score(base.item), s_format("%s %03d", base.name, order)
	end
	t_sort(bases, byValue)
	local found
	for i = 1, m_min(FILLED_BASES, #bases) do
		local filled = fillFrom(bases[i], bases, proxy, quality, score)
		if not found or filled.value > found.value + 1e-6 then
			found = filled
		end
	end
	local item = found.item

	-- What each modifier gives: what the item loses without it
	local output = measure(item)
	local lost = goals.lost(output) or { }
	local parts = { }
	eachAffix(item, function(outputTable, index, modId)
		if modId then
			local without = measure(remake(item, function(copy)
				copy[outputTable][index] = { modId = "None" }
			end))
			local keeps
			for name, amount in pairs(goals.lost(without) or { }) do
				local more = round(amount - (lost[name] or 0), 1)
				if more > 0 then
					keeps = keeps or { }
					keeps[name] = more
				end
			end
			t_insert(parts, { table = outputTable, index = index, id = modId, value = found.value - goals.score(without),
				gives = goals.stats(output, without), keeps = keeps })
		end
	end)
	t_sort(parts, byValue)

	-- The next best of the lists as the item was filled: one of a group, none of a group on the item
	local groups = { }
	for _, part in ipairs(parts) do
		groups[item.affixes[part.id].group or part.id] = true
	end
	local others = { }
	for outputTable, measured in pairs(found.gains) do
		for modId, gain in pairs(measured) do
			local mod = item.affixes[modId]
			if gain > 1e-3 and mod and item:GetModSpawnWeight(mod) > 0 then
				t_insert(others, { type = outputTable == "prefixes" and "prefix" or "suffix", id = modId, value = gain })
			end
		end
	end
	t_sort(others, byValue)
	local alternatives = { }
	for _, other in ipairs(others) do
		local mod = item.affixes[other.id]
		if #alternatives < 3 and not groups[mod.group or other.id] then
			groups[mod.group or other.id] = true
			t_insert(alternatives, { type = other.type, id = other.id, text = t_concat(T.LinesAt(mod, found.rolls[other.id]), " / "),
				gain = round(100 * other.value, 1) })
		end
	end

	-- The same modifiers at their best tier and roll
	local top = remake(item, function(copy)
		eachAffix(copy, function(outputTable, index, modId)
			if modId then
				for _, entry in ipairs(affixControl(proxy, copy, outputTable, index).list) do
					if type(entry) == "table" and isValueInArray(entry.modList, modId) then
						local bestId, roll = atQuality(copy, entry, 1)
						copy[outputTable][index] = { modId = bestId, range = roll }
					end
				end
			end
		end)
	end)
	return { base = found.base, item = item, output = output, parts = parts, alternatives = alternatives, top = measure(top) }
end

-- What an output does beside the build as it is: the gain in the goals, each goal's change, and what is lost.
local function beside(goals, current, output)
	return { gain = round(100 * (goals.score(output) - goals.score(current)), 1), stats = goals.stats(output),
		lost = goals.lost(output) }
end

-- A wished item's modifiers, the most valuable first, each with its text and tier as its dropdown shows them.
local function wishedModifiers(proxy, found)
	local shown = { }
	for _, entry in ipairs(affixSlots(proxy, found.item)) do
		shown[entry.type .. entry.index] = entry
	end
	local list = { }
	for _, part in ipairs(found.parts) do
		local kind = part.table == "prefixes" and "prefix" or "suffix"
		local entry = shown[kind .. part.index]
		t_insert(list, { type = kind, id = part.id, text = t_concat(entry.lines, " / "), tier = entry.tier,
			tiers = entry.tiers, gives = part.gives, keeps = part.keeps })
	end
	return T.Array(list)
end

-- The answer about one slot, or about a list of them, a little of the search every frame.
local function searchInFrames(build, weights, quality, maxLevel, slots, skipped, single)
	return T.Defer(function(resolve)
		runningSort, runningName = resolve, "A search for wished items"
		local itemsTab, revision = build.itemsTab, build.outputRevision
		local frameStart
		local search = coroutine.create(function()
			local calcFunc = build.calcsTab:GetMiscCalculator()
			-- Gives way once this frame's time is used up
			local function calculate(override)
				local output = calcFunc(override, true)
				if GetTime() - frameStart >= FRAME_MS then
					coroutine.yield()
				end
				return output
			end
			local current = calculate({ })
			local goals = T.Goals(weights, current)
			local proxy = standIn(itemsTab, nil)
			local found, began = { }, GetTime()
			for _, wanted in ipairs(slots) do
				local slot = wanted.slot
				local worn = itemsTab.items[slot.selItemId]
				local entries = wanted.entries
					or basesOfType(build, wanted.kind == "Weapon" and worn.base.type or wanted.kind, maxLevel)
				local bases = wishedBases(itemsTab, slot, entries)
				local why = not bases[1] and s_format("no base of its type is usable at level %d", maxLevel)
					or GetTime() - began >= LAST_SLOT_MS and "not reached in time; ask for it with 'slot'"
				if not why then
					local searched = searchSlot(proxy, bases, quality, goals, function(item)
						return calculate({ repSlotName = slot.slotName, repItem = item })
					end)
					t_insert(found, { slot = slot.slotName, worn = worn and worn.name, searched = searched })
				elseif single then
					T.Fail("slot: %s: %s.", slot.slotName, why)
				else
					t_insert(skipped, { slot = slot.slotName, why = why })
				end
			end
			local note = "gain adds up each goal's change in percent times its weight, less the price of what 'lost' names (3 "
				.. "a point of resistance, 1 a percent of movement speed, 2 a point of an attribute requirement, Spirit, Mana "
				.. "or Life and 50 more for one the build meets today); "
			if single then
				local slot, searched = found[1], found[1].searched
				local result = beside(goals, current, searched.output)
				result.slot, result.worn, result.base = slot.slot, slot.worn, searched.base
				result.goals, result.quality = goals.describe(), quality
				result.item = searched.item:BuildRaw()
				result.modifiers = wishedModifiers(proxy, searched)
				result.alternatives = T.Array(searched.alternatives)
				result.bestRolls = beside(goals, current, searched.top)
				result.note = note .. "the item is a wish: try it with simulate, look for it with trade_search."
				return result
			end
			local list = { }
			for order, slot in ipairs(found) do
				local searched = slot.searched
				local entry = beside(goals, current, searched.output)
				entry.slot, entry.worn, entry.base = slot.slot, slot.worn, searched.base
				local texts = { }
				for _, modifier in ipairs(wishedModifiers(proxy, searched)) do
					t_insert(texts, modifier.text)
				end
				entry.modifiers = T.Array(texts)
				local best = beside(goals, current, searched.top)
				entry.bestRolls = { gain = best.gain, stats = best.stats }
				entry.order = order
				t_insert(list, entry)
			end
			t_sort(list, function(a, b)
				if a.gain ~= b.gain then
					return a.gain > b.gain
				end
				return a.order < b.order
			end)
			for _, entry in ipairs(list) do
				entry.order = nil
			end
			return { goals = goals.describe(), quality = quality, slots = T.Array(list), skipped = T.Array(skipped),
				note = note .. "each item is a wish: ask with 'slot' for its text, try it with simulate, look for it with "
					.. "trade_search." }
		end)
		return function()
			checkUnchanged(build, itemsTab, revision, "search")
			frameStart = GetTime()
			local resumed, result = coroutine.resume(search)
			if not resumed then
				error(result, 0)
			end
			if coroutine.status(search) == "dead" then
				T.Settle(resolve, function()
					return result
				end)
			end
		end
	end, SORT_TIMEOUT_SECONDS)
end

T.Tool {
	name = "items_wishlist",
	title = "What to look for in a slot",
	description = "What to look for in an item slot, and which slot to upgrade first: builds the rare item that would do "
		.. "most for the build, choosing its modifiers by calculating the build with each as the Items tab's crafting offers "
		.. "them, at a 'quality' (tier and roll). Goals are the weights given, else the build's saved Trader weights, else Full "
		.. "DPS 1 and Effective Hit Pool 0.5 (Combined DPS with no Full DPS skill). What the build has and needs is kept "
		.. "unless giving it up gains clearly more: attribute requirements, unreserved Spirit, Mana and Life, resistances up "
		.. "to their maximum and movement speed; what an item does not keep is named in 'lost'. With 'slot': the item, what "
		.. "each modifier gives, the next best ones, and the same ones at their best rolls; without it, every gear slot and "
		.. "jewel socket, the biggest gain first. The worn item's anoint and runes are kept; flasks and charms are left out; "
		.. "uniques are found with items_db_search. "
		.. "Takes 1 to 2 seconds a slot (20 to 30 for all), one search or sort at a time, and stops if the build changes.",
	readOnly = true,
	idempotent = true,
	maxBytes = WISH_MAX_BYTES,
	input = {
		slot = { type = "string", maxLength = 100, description = "The slot, as items_get names it ('Ring 1', 'Jewel 7960'); left out, every gear slot and jewel socket." },
		weights = T.WEIGHTS_INPUT,
		quality = { type = "number", minimum = 0, maximum = 1, description = "The tier and roll to wish for, 0 the lowest, 1 the best (default Path of Building's default affix quality)." },
		base = { type = "string", maxLength = 100, description = "With slot: the base to wish for ('Solar Amulet') rather than the best of its type." },
		maxLevel = { type = "integer", minimum = 1, maximum = 100, description = "Leave out bases above this level (default the character's)." },
	},
	run = function(args)
		local build = T.Build()
		build:ProcessBuildFlag()
		checkNoSortRunning()
		local itemsTab = build.itemsTab
		-- What every frame does before drawing the tab: tree sockets follow the allocated passives
		itemsTab:UpdateSockets()
		local weights = T.StatWeights(itemsTab.tradeQuery, args.weights)
		local quality = args.quality or main.defaultItemAffixQuality or 0.5
		local maxLevel = args.maxLevel or build.characterLevel
		if args.base and not args.slot then
			T.Fail("base: give the slot it is for ('slot').")
		end
		local slots, skipped = { }, { }
		if args.slot then
			local slot = findSlot(itemsTab, args.slot, "slot")
			if not slot:IsShown() then
				T.Fail("slot: the window hides %s; give a slot it shows.", slot.slotName)
			end
			local kind = slotType(build, slot)
			if not kind then
				T.Fail("slot: items_wishlist looks for gear and jewels, not %s.", slot.slotName)
			end
			local why = whyNot(build, slot, kind, args.base)
			if why then
				T.Fail("slot: %s is %s.", slot.slotName, why)
			end
			local entries
			if args.base then
				local typeIndex, baseIndex = findBase(build, args.base)
				local entry = build.data.itemBaseLists[build.data.itemBaseTypeList[typeIndex]][baseIndex]
				if entry.base.subType == "Radius" then
					T.Fail("base: Time-Lost jewels are not looked for.")
				end
				if not itemsTab:IsItemValidForSlot(wishedRare(entry), slot.slotName) then
					T.Fail("base: '%s' does not go in %s.", entry.name, slot.slotName)
				end
				entries = { entry }
			end
			slots[1] = { slot = slot, kind = kind, entries = entries }
		else
			for _, slot in ipairs(itemsTab.orderedSlots) do
				local kind = slot:IsShown() and slotType(build, slot)
				if kind then
					local why = whyNot(build, slot, kind)
					if why then
						t_insert(skipped, { slot = slot.slotName, why = why })
					else
						t_insert(slots, { slot = slot, kind = kind })
					end
				end
			end
		end
		return searchInFrames(build, weights, quality, maxLevel, slots, skipped, args.slot ~= nil)
	end,
}
