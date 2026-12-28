-- Path of Building
--
-- Module: MCP Tools - Rules
-- What the game would not allow, as far as it is certain: the tools say it under 'blocked', so that an agent does not
-- advise it. The item rules are the game's own help texts (Data/KeywordPopups). A miss is acceptable, a false alarm is
-- not, so what cannot be known for certain is left unsaid.
--
local T = ...

local t_insert = table.insert
local t_concat = table.concat
local s_format = string.format
local m_floor = math.floor
local m_max = math.max
local m_min = math.min

------------------------------------------------------------------------------
-- Modifiers
------------------------------------------------------------------------------

-- A line without its values: "+(6-10)% to Fire Resistance" and "+40% to Fire Resistance" read the same.
local function wording(line)
	return (line:gsub("%(%-?[%d%.]+%-%-?[%d%.]+%)", "#"):gsub("%d+%.?%d*", "#"):lower())
end

-- The lines of a modifier, one by one.
local function linesOf(mod)
	local lines = { }
	for _, line in ipairs(mod) do
		for part in line:gmatch("[^\n]+") do
			t_insert(lines, part)
		end
	end
	return lines
end

--- A modifier's lines at a roll (0 to 1, one for all its values or one per value).
function T.LinesAt(mod, range)
	local lines, lineRanges = { }, itemLib.getModLineRanges(mod, range)
	for i, line in ipairs(mod) do
		t_insert(lines, itemLib.applyRange(line, lineRanges[i]))
	end
	return lines
end

-- What an item's base can carry, by wording: alone[wording] holds Prefix or Suffix (or both) for the modifiers of one
-- line, several the modifiers of more lines, and groups[wording] the groups of the one-line modifiers that can be on
-- such an item. Kept by base, as several bases can share a name.
local pools = { }
local function poolOf(item)
	local pool = pools[item.base]
	if pool then
		return pool
	end
	pool = { alone = { }, groups = { }, several = { } }
	pools[item.base] = pool
	local seen = { }
	local essences = { }
	for _, essence in pairs(data.essences) do
		local modId = essence.mods[item.type]
		local mod = modId and (item.affixes and item.affixes[modId] or data.itemMods.Exclusive[modId])
		if mod then
			essences[mod] = true
		end
	end
	-- One that rolls on no item at all today can still be there: an essence's, or one from an older version of the game.
	-- Not one of a mutated unique ("Unique" in its id): such a modifier is never on a magic or rare item.
	local function possible(id, mod)
		for _, weight in ipairs(mod.weightVal or { }) do
			if weight > 0 then
				return item:GetModSpawnWeight(mod) > 0
			end
		end
		return not id:find("Unique", 1, true)
	end
	for _, list in ipairs({ item.affixes or { }, data.itemMods.Desecrated, data.itemMods.Bloodmarked, data.itemMods.Exclusive }) do
		for id, mod in pairs(list) do
			if type(mod) == "table" and (mod.type == "Prefix" or mod.type == "Suffix") and possible(id, mod) then
				local words = { }
				for _, line in ipairs(linesOf(mod)) do
					t_insert(words, wording(line))
				end
				if words[2] then
					local key = mod.type .. "|" .. t_concat(words, "|")
					if not seen[key] then
						seen[key] = true
						t_insert(pool.several, { kind = mod.type, words = words })
					end
				elseif words[1] then
					local word = words[1]
					pool.alone[word] = pool.alone[word] or { }
					pool.alone[word][mod.type] = true
					if essences[mod] or item:GetModSpawnWeight(mod) > 0 then
						pool.groups[word] = pool.groups[word] or { }
						pool.groups[word][mod.group] = true
					end
				end
			end
		end
	end
	return pool
end

-- The lines that are modifiers of their own for certain, of one kind (Prefix or Suffix) or of any: a line counts when
-- everything that could be it is of that kind, and no modifier of several lines could hold it together with another line
-- of the item. So each line counted is a modifier of its own, and there are never too many.
local function certain(pool, lines, kind)
	local present, shared, counted = { }, { }, { }
	for _, line in ipairs(lines) do
		present[line.word] = true
	end
	for _, mod in ipairs(pool.several) do
		local all = true
		for _, word in ipairs(mod.words) do
			all = all and present[word]
		end
		for _, word in ipairs(all and mod.words or { }) do
			shared[word] = true
		end
	end
	for _, line in ipairs(lines) do
		-- A line of no known wording can be one of several of its modifier, whatever its mark says
		local kinds = pool.alone[line.word]
		if kinds and line.kind then
			kinds = { [line.kind] = true }
		end
		if kinds and not shared[line.word] and (not kind or kinds[kind] and next(kinds, next(kinds)) == nil) then
			t_insert(counted, line)
		end
	end
	return counted
end

-- An item's explicit lines one by one, each with its wording, marks and text as the tooltip shows it.
local function explicitLines(item)
	local lines = { }
	for _, modLine in ipairs(item.explicitModLines) do
		if not modLine.disabled and item:CheckModLineVariant(modLine) then
			local formatted = itemLib.formatModLine(modLine, false, true)
			local texts = { }
			for text in (formatted and StripEscapes(formatted) or modLine.line):gmatch("[^\n]+") do
				t_insert(texts, text)
			end
			-- What it rolled, before a catalyst or another modifier changes it
			local rolled = linesOf({ modLine.range and itemLib.applyRange(modLine.line, modLine.range) or modLine.line })
			for index, part in ipairs(linesOf({ modLine.line })) do
				t_insert(lines, { word = wording(part), line = texts[index] or part, rolled = rolled[index],
					kind = modLine.prefix and "Prefix" or modLine.suffix and "Suffix" or nil,
					crafted = modLine.crafted, desecrated = modLine.desecrated, fractured = modLine.fractured })
			end
		end
	end
	return lines
end

-- An item's modifiers: those Path of Building knows by id, each with its lines and marks, and the other lines. A known
-- modifier counts only when the item shows all its lines, so that no line is ever counted twice.
local function modifiersOf(item)
	local lines, known, places = explicitLines(item), { }, { }
	local present = { }
	for _, line in ipairs(lines) do
		present[line.word] = true
	end
	for _, list in ipairs({ { kind = "Prefix", entries = item.prefixes }, { kind = "Suffix", entries = item.suffixes } }) do
		for _, entry in ipairs(list.entries or { }) do
			local mod = entry.modId ~= "None" and item.affixes and item.affixes[entry.modId]
			local words, complete = { }, mod and true
			for _, part in ipairs(mod and linesOf(mod) or { }) do
				local word = wording(part)
				t_insert(words, word)
				complete = complete and present[word]
			end
			if complete and words[1] then
				local modifier = { kind = list.kind, mod = mod, entry = entry, lines = { },
					crafted = entry.crafted, desecrated = entry.desecrated, fractured = entry.fractured }
				t_insert(known, modifier)
				for index, rolled in ipairs(linesOf(T.LinesAt(mod, entry.range or 0.5))) do
					local word = words[index]
					places[word] = places[word] or { }
					t_insert(places[word], { modifier = modifier, index = index, rolled = rolled })
				end
			end
		end
	end
	-- Each line to its modifier. Of two that read the same, first the one that rolled the line's values, then in order
	local taken = { }
	for _, exact in ipairs({ true, false }) do
		for _, line in ipairs(lines) do
			for _, place in ipairs(not taken[line] and places[line.word] or { }) do
				if not place.line and (place.rolled == line.rolled or not exact) then
					place.line, taken[line] = line, true
					local modifier = place.modifier
					modifier.crafted = modifier.crafted or line.crafted
					modifier.desecrated = modifier.desecrated or line.desecrated
					modifier.fractured = modifier.fractured or line.fractured
					break
				end
			end
		end
	end
	for _, list in pairs(places) do
		local shown
		for _, place in ipairs(list) do
			shown = shown or place.line
		end
		-- Craft() adds up lines that read the same: the item shows one for both
		for _, place in ipairs(list) do
			place.modifier.lines[place.index] = (place.line or shown).line
		end
	end
	local rest = { }
	for _, line in ipairs(lines) do
		if not taken[line] then
			t_insert(rest, line)
		end
	end
	return known, rest
end

-- How many crafted modifiers the item may have: one, and what its own lines allow (a rune, Astrid's Creativity).
local function craftedAllowed(item)
	local allowed = 1
	for _, name in ipairs({ "enchantModLines", "runeModLines", "implicitModLines", "explicitModLines" }) do
		for _, modLine in ipairs(item[name] or { }) do
			if not modLine.disabled and item:CheckModLineVariant(modLine) then
				local line = modLine.line:lower()
				allowed = allowed + (tonumber(line:match("can have (%d+) additional crafted modifier")) or 0)
				allowed = m_max(allowed, tonumber(line:match("can have up to (%d+) crafted modifiers")) or 0)
			end
		end
	end
	return allowed
end

-- How many prefixes and suffixes the item can have, as the parser works it out for the items whose affixes it knows
-- (Classes/Item.lua); for the others the lists hold only what lines such as "+1 Suffix Modifier allowed" change.
local function limitsOf(item)
	local prefix, suffix = item.prefixes.limit, item.suffixes.limit
	if item.crafted then
		return prefix or item.affixLimit / 2, suffix or item.affixLimit / 2
	end
	local total = item.rarity == "MAGIC" and 2
		or ((item.type == "Jewel" and not (item.base.subType == "Abyss" and item.corrupted)) and 4 or 6)
	if not (prefix or suffix) then
		return total / 2, total / 2
	end
	local most = item.rarity == "MAGIC" and 2 or total
	return m_max(m_min((prefix or 0) + total / 2, most), 0), m_max(m_min((suffix or 0) + total / 2, most), 0)
end

-- The unrevealed modifier desecrating leaves, as the game's item text says it; it takes a place nothing else counts.
local function unrevealed(item)
	for _, line in ipairs(item.rawLines or { }) do
		if line == "Desecrated Prefix" or line == "Desecrated Suffix" then
			return true
		end
	end
	return false
end

--- A magic or rare item's modifiers, as far as they are certain: count and lines per kind ("Prefix", "Suffix", "all",
--- "crafted", "desecrated"), limit (Prefix, Suffix, all), craftedAllowed, those Path of Building knows by id (known),
--- the other lines (rest), complete (whether every line's kind is known) and unrevealed. nil for other items.
function T.ItemModifiers(item)
	if (item.rarity ~= "MAGIC" and item.rarity ~= "RARE") or not item.base then
		return nil
	end
	local known, rest = modifiersOf(item)
	local pool = poolOf(item)
	local lines = { Prefix = { }, Suffix = { }, all = { }, crafted = { }, desecrated = { } }
	for _, modifier in ipairs(known) do
		local text = t_concat(modifier.lines, " / ")
		t_insert(lines.all, text)
		t_insert(lines[modifier.kind], text)
		if modifier.crafted then
			t_insert(lines.crafted, text)
		end
		if modifier.desecrated then
			t_insert(lines.desecrated, text)
		end
	end
	local kinds, counted = 0, { }
	for _, kind in ipairs({ "all", "Prefix", "Suffix" }) do
		for _, line in ipairs(certain(pool, rest, kind ~= "all" and kind or nil)) do
			t_insert(lines[kind], line.line)
			counted[line] = true
			kinds = kinds + (kind ~= "all" and 1 or 0)
		end
	end
	for _, mark in ipairs({ "crafted", "desecrated" }) do
		local marked, any = { }, false
		for _, line in ipairs(rest) do
			if line[mark] then
				t_insert(marked, line)
				any = any or counted[line]
			end
		end
		-- A marked line is a marked modifier, also when it cannot be told how many there are
		local sure = certain(pool, marked)
		for _, line in ipairs(sure[1] and sure or { marked[1] }) do
			t_insert(lines[mark], line.line)
		end
		if marked[1] and not any then
			t_insert(lines.all, marked[1].line)
			counted[marked[1]] = true
		end
	end
	local count = { }
	for kind, list in pairs(lines) do
		count[kind] = #list
	end
	local prefixes, suffixes = limitsOf(item)
	local hidden = unrevealed(item)
	return {
		count = count,
		lines = lines,
		limit = { Prefix = prefixes, Suffix = suffixes, all = prefixes + suffixes },
		craftedAllowed = craftedAllowed(item),
		known = known,
		rest = rest,
		unrevealed = hidden,
		complete = kinds == #rest and not hidden,
	}
end

-- Lines as a sentence names them: 'a', 'b'.
local function named(lines)
	return "'" .. t_concat(lines, "', '") .. "'"
end

--- How many more prefixes and suffixes a magic or rare item takes, when every line's kind is known; nil otherwise.
function T.FreeModifiers(item)
	local rules = T.ItemModifiers(item)
	if not (rules and rules.complete) then
		return nil
	end
	return m_max(0, rules.limit.Prefix - rules.count.Prefix), m_max(0, rules.limit.Suffix - rules.count.Suffix)
end

local ATTRIBUTE_NAMES = { Str = "Strength", Strength = "Strength", Dex = "Dexterity", Dexterity = "Dexterity",
	Int = "Intelligence", Intelligence = "Intelligence", Omni = "Omni" }

--- The level and attributes the character lacks now to use an item, as sentences: those its tooltip's "Requires" line
--- marks in red (ItemsTab:AddItemTooltip through buildMode:AddRequirementsToTooltip); nil when none.
function T.ItemLacks(build, item)
	local lines = { }
	local tooltip = { }
	function tooltip:AddLine(_, text)
		t_insert(lines, text)
	end
	function tooltip:AddSeparator() end
	local req = item.requirements
	build:AddRequirementsToTooltip(tooltip, req.level, req.strMod, req.dexMod, req.intMod, req.str or 0, req.dex or 0, req.int or 0)
	local lacks = { }
	for _, line in ipairs(lines) do
		local list = line:match("^%^x7F7F7FRequires (.*)$")
		for part in (list and list .. "^x7F7F7F, " or ""):gmatch("(.-)%^x7F7F7F, ") do
			if part:find(colorCodes.NEGATIVE, 1, true) then
				local text = StripEscapes(part)
				local level = text:match("^Level (%d+)$")
				local value, attribute = text:match("^(%d+) (%a+)$")
				if level then
					t_insert(lacks, s_format("Needs character level %s; the character is level %d.", level, build.characterLevel))
				elseif attribute and ATTRIBUTE_NAMES[attribute] then
					local key = attribute == "Omni" and "Omni" or ATTRIBUTE_NAMES[attribute]:sub(1, 3)
					t_insert(lacks, s_format("Needs %s %s; the character has %d.", value, ATTRIBUTE_NAMES[attribute], build.calcsTab.mainOutput[key]))
				end
			end
		end
	end
	return lacks[1] and T.Array(lacks) or nil
end

--- Why the game would not have this item, for magic and rare ones: a list of sentences, empty when nothing is certain.
function T.ItemBlocked(item)
	local reasons = { }
	local rules = T.ItemModifiers(item)
	if not rules then
		return reasons
	end
	local function over(key, what, most)
		if rules.count[key] <= most then
			return false
		end
		t_insert(reasons, s_format("%d %s, at most %d: %s.", rules.count[key], what, most, named(rules.lines[key])))
		return true
	end
	local prefixesOver = over("Prefix", "prefixes", rules.limit.Prefix)
	local suffixesOver = over("Suffix", "suffixes", rules.limit.Suffix)
	if not (prefixesOver or suffixesOver) then
		over("all", "modifiers", rules.limit.all)
	end
	over("crafted", "crafted modifiers", rules.craftedAllowed)
	local groups = { }
	for _, modifier in ipairs(rules.known) do
		local mod = modifier.mod
		local text = named({ t_concat(modifier.lines, " / ") })
		if groups[mod.group] then
			t_insert(reasons, s_format("%s and %s are of the same group; an item has only one modifier of a group.", groups[mod.group], text))
		else
			groups[mod.group] = text
		end
		if item.itemLevel and mod.level > item.itemLevel and not (modifier.fractured or modifier.crafted or modifier.desecrated) then
			t_insert(reasons, s_format("%s is a level %d modifier; the item level is %d.", text, mod.level, item.itemLevel))
		end
	end
	return reasons
end

--- The line of the item that a modifier would repeat: one of a modifier of its group, or, for lines without an id, one
--- of its wording, when every modifier of that wording is of its group; nil when none. without: an affix entry whose
--- place the modifier takes.
function T.SameModifier(item, rules, mod, without)
	for _, modifier in ipairs(rules.known) do
		if modifier.entry ~= without and modifier.mod.group == mod.group then
			return t_concat(modifier.lines, " / ")
		end
	end
	local lines = linesOf(mod)
	if #lines ~= 1 then
		return nil
	end
	local pool, word = poolOf(item), wording(lines[1])
	local groups = pool.groups[word]
	if not (groups and groups[mod.group] and next(groups, next(groups)) == nil) then
		return nil
	end
	-- Only a line that can be nothing but a modifier of its own
	for _, line in ipairs(certain(pool, rules.rest)) do
		if line.word == word then
			return line.line
		end
	end
	return nil
end

------------------------------------------------------------------------------
-- A build as calculated
------------------------------------------------------------------------------

local ATTRIBUTES = { { short = "Str", name = "strength", label = "Strength" }, { short = "Dex", name = "dexterity", label = "Dexterity" },
	{ short = "Int", name = "intelligence", label = "Intelligence" } }

-- A support gem as the calculation counts it (CalcSetup, the "Support Gems" requirements): its granted effect.
local function supportOf(gem)
	local effect = gem.supportEffect and gem.supportEffect.grantedEffect
	return effect and not effect.hidden and effect or nil
end

-- Whether two supports are of one category, so that a skill cannot have both (the test of CalcSetup's addBestSupport).
function T.SameCategory(a, b)
	if a.id == b.id or a.plusVersionOf == b.id or b.plusVersionOf == a.id then
		return true
	end
	for _, family in ipairs(a.gemFamily or { }) do
		if isValueInArray(b.gemFamily or { }, family) then
			return true
		end
	end
	return false
end

--- How many more supports of each attribute the character can take: each needs 5 of its attribute, added up over the
--- whole character (KeywordPopups). replaced: a list of gems whose places free up. Also what supports need of each
--- already, by "Str", "Dex" and "Int". nil when the character ignores attribute requirements.
function T.SupportRoom(build, replaced)
	local env = build.calcsTab.mainEnv
	if env.modDB:Flag(nil, "IgnoreAttributeRequirements") or env.modDB:Flag(nil, "OmniscienceRequirements") then
		return nil
	end
	local row
	for _, entry in ipairs(env.requirementsTableGems or { }) do
		if entry.source == "Support Gems" then
			row = entry
		end
	end
	if not row then
		return nil
	end
	-- A support that goes gives its 5 back when it was counted
	local freed = { 0, 0, 0 }
	for _, group in ipairs(build.skillsTab.socketGroupList) do
		for _, gem in ipairs(group.enabled and replaced and group.gemList or { }) do
			local effect = isValueInArray(replaced, gem) and supportOf(gem)
			if effect and freed[effect.color] then
				freed[effect.color] = freed[effect.color] + 5
			end
		end
	end
	local room, needed, output = { }, { }, build.calcsTab.mainOutput
	for color, attribute in ipairs(ATTRIBUTES) do
		needed[attribute.short] = row[attribute.short] - freed[color]
		room[attribute.name] = m_max(0, m_floor(((output[attribute.short] or 0) - needed[attribute.short]) / 5))
	end
	return room, needed
end

--- Why the game would not let a group take one more support, or others in place of the gems replaced (a list): a
--- function of a candidate's gem data and the Spirit left unreserved with it that gives the reasons (nil: none) and, for
--- a support, the attribute it needs 5 of. Also the room (T.SupportRoom) and the names of the supports the group has,
--- apart from those replaced.
function T.SupportRules(build, group, replaced)
	replaced = replaced or { }
	local room, needed = T.SupportRoom(build, replaced)
	local supports, names, uses = { }, { }, { }
	for _, gem in ipairs(group.gemList) do
		local effect = not isValueInArray(replaced, gem) and gem.enabled and gem.gemData and gem.gemData.grantedEffect
		if effect and effect.support then
			t_insert(supports, { name = gem.nameSpec, effect = effect })
			t_insert(names, gem.nameSpec)
		end
	end
	for _, other in ipairs(build.skillsTab.socketGroupList) do
		for _, gem in ipairs(other.enabled and other.gemList or { }) do
			if not isValueInArray(replaced, gem) and gem.enabled and gem.gemData then
				uses[gem.gemData.name] = (uses[gem.gemData.name] or 0) + 1
			end
		end
	end
	local copies = build.calcsTab.mainEnv.modDB:Sum("BASE", nil, "MaxLineageCount")
	local output, characterLevel = build.calcsTab.mainOutput, build.characterLevel
	return function(gemData, spirit)
		local effect = gemData.grantedEffect
		local attribute = effect.support and ATTRIBUTES[effect.color]
		local reasons = { }
		if attribute and room and room[attribute.name] < 1 then
			t_insert(reasons, s_format("Not enough %s: supports already need %d of %d, and this one needs 5 more.",
				attribute.label, needed[attribute.short], output[attribute.short]))
		end
		local spiritNow = output.SpiritUnreserved or 0
		if spirit and spirit < 0 and spirit < spiritNow then
			t_insert(reasons, s_format("Not enough Spirit: %d unreserved with it, %d now.", spirit, spiritNow))
		end
		local level = effect.levels[1] and effect.levels[1].levelRequirement or 0
		if level > characterLevel then
			t_insert(reasons, s_format("Needs character level %d; the character is level %d.", level, characterLevel))
		end
		if effect.support then
			for _, support in ipairs(supports) do
				if T.SameCategory(effect, support.effect) then
					t_insert(reasons, effect.id == support.effect.id and "The skill has this gem already."
						or s_format("The skill has %s already, of the same category.", support.name))
					break
				end
			end
			if effect.isLineage and (uses[gemData.name] or 0) >= copies then
				t_insert(reasons, s_format("A lineage support in use already: %d of the %d the character can have.", uses[gemData.name], copies))
			end
		end
		return reasons[1] and T.Array(reasons) or nil, attribute and attribute.name or nil
	end, room, names
end

-- Skill groups as Path of Building counts them (SkillsTab:UpdateGlobalGemCountAssignments): those with a skill gem
-- that no item or passive grants.
local function countedGroup(group)
	if not group.enabled then
		return false
	end
	for _, gem in ipairs(group.gemList) do
		local effect = gem.grantedEffect or gem.gemData and gem.gemData.grantedEffect
		if gem.enabled and not (effect and effect.support) and not (gem.fromItem or gem.fromTree or effect and (effect.fromItem or effect.fromTree)) then
			return true
		end
	end
	return false
end

-- What an item, or a passive it allocates (an anoint), adds to a limit of the calculation, such as "additional copy of
-- each Lineage Support Gem".
local function added(spec, source, name)
	local sum = 0
	for _, mod in ipairs(source.modList or source.slotModList and source.slotModList[1] or source.baseModList or { }) do
		if mod.name == name and type(mod.value) == "number" then
			sum = sum + mod.value
		elseif mod.name == "GrantedPassive" then
			for _, node in ipairs(spec:ResolveGrantedPassiveNodes(mod.value)) do
				sum = sum + added(spec, node, name)
			end
		end
	end
	return sum
end

local UNRESERVED = { "SpiritUnreserved", "ManaUnreserved", "LifeUnreserved" }

--- What a build as calculated does not meet, in a fixed order, as { key, size, text }. at.output: the calculation's
--- output; at.build: the build or stand-in whose skills count; at.itemIn(slot): the item in a slot; at.spec: the passive
--- tree; at.warnings: the warnings the calculation wrote (its itemWarnings).
function T.Problems(at)
	local build, output, spec = at.build, at.output, at.spec
	local problems = { }
	local function add(key, size, text)
		t_insert(problems, { key = key, size = size, text = text })
	end
	local function statData(name)
		for _, entry in ipairs(build.displayStats) do
			if entry.stat == name and entry.warnFunc and entry.condFunc then
				return entry
			end
		end
	end
	for _, attribute in ipairs(ATTRIBUTES) do
		local name = "Req" .. attribute.short
		local entry, value = statData(name), output[name]
		if entry and value and entry.condFunc(value, output) then
			add(name, value - output[attribute.short], s_format("%s (%d needed, %d there).",
				(entry.warnFunc(value, output):gsub("%.$", "")), value, output[attribute.short]))
		end
	end
	for _, name in ipairs(UNRESERVED) do
		local entry, value = statData(name), output[name]
		local text = entry and value and entry.condFunc(value, output) and entry.warnFunc(value, output)
		if text then
			-- Life below 1 is as bad at 0 as Spirit or Mana are at -1
			add(name, name == "LifeUnreserved" and 1 - value or -value, s_format("%s (%d).", text, value))
		end
	end

	local level = build.characterLevel
	for _, group in ipairs(build.skillsTab.socketGroupList) do
		for _, gem in ipairs(group.enabled and not group.source and group.gemList or { }) do
			if gem.enabled and gem.reqLevel and gem.reqLevel > level and not (gem.fromItem or gem.fromTree or gem.fromNode) then
				add("gemLevel|" .. gem.nameSpec, gem.reqLevel - level,
					s_format("%s needs character level %d at gem level %d; the character is level %d.", gem.nameSpec, gem.reqLevel, gem.level, level))
			end
		end
	end
	local tab = build.itemsTab
	-- The slots the window shows, and the jewel sockets the tree allocates
	local function counted(slot)
		if slot.nodeId then
			return spec.allocNodes[slot.nodeId] ~= nil
		end
		return slot:IsShown()
	end
	local worn = { }
	for _, slot in ipairs(tab.orderedSlots) do
		local item = counted(slot) and at.itemIn(slot)
		if item then
			t_insert(worn, { slot = slot, item = item })
		end
	end
	for _, entry in ipairs(worn) do
		local required = entry.item.requirements and entry.item.requirements.level
		if required and required > level then
			add("itemLevel|" .. entry.slot.slotName .. "|" .. entry.item.name, required - level,
				s_format("%s in %s needs character level %d; the character is level %d.", entry.item.name, entry.slot.slotName, required, level))
		end
	end

	-- What an item put in adds to a limit counts on top, so that it is never fewer than the game allows
	local function limit(name)
		local sum = build.calcsTab.mainEnv.modDB:Sum("BASE", nil, name)
		for _, entry in ipairs(worn) do
			if entry.item ~= tab.items[entry.slot.selItemId] then
				sum = sum + added(spec, entry.item, name)
			end
		end
		return sum
	end
	local lineage, lineageNames, groups = { }, { }, 0
	local supportedGroups = { }
	for _, group in ipairs(build.skillsTab.socketGroupList) do
		if countedGroup(group) then
			groups = groups + 1
		end
		local supports, first = { }
		for _, gem in ipairs(group.enabled and group.gemList or { }) do
			local effect = gem.enabled and supportOf(gem)
			if effect then
				t_insert(supports, { name = gem.nameSpec, effect = effect })
			elseif gem.enabled then
				first = first or gem.nameSpec
			end
			if gem.enabled and gem.gemData and gem.gemData.grantedEffect.support and gem.gemData.grantedEffect.isLineage then
				local name = gem.gemData.name
				if not lineage[name] then
					t_insert(lineageNames, name)
				end
				lineage[name] = (lineage[name] or 0) + 1
			end
		end
		if supports[1] then
			t_insert(supportedGroups, { supports = supports, key = first or group.displayLabel or "", label = group.displayLabel or first or "A skill" })
		end
	end
	for _, group in ipairs(supportedGroups) do
		if #group.supports > 5 then
			add("supports|" .. group.key, #group.supports - 5, s_format("%s has %d support gems; a skill takes at most 5.", group.label, #group.supports))
		end
	end
	for _, group in ipairs(supportedGroups) do
		for i, a in ipairs(group.supports) do
			for j = i + 1, #group.supports do
				local b = group.supports[j]
				if T.SameCategory(a.effect, b.effect) then
					local pair = a.name < b.name and a.name .. "|" .. b.name or b.name .. "|" .. a.name
					add("category|" .. group.key .. "|" .. pair, 1, a.effect.id == b.effect.id
						and s_format("%s has %s twice; a skill can have it once.", group.label, a.name)
						or s_format("%s has two supports of one category, %s and %s.", group.label, a.name, b.name))
				end
			end
		end
	end
	local lineages = limit("MaxLineageCount")
	for _, name in ipairs(lineageNames) do
		if lineage[name] > lineages then
			add("lineage|" .. name, lineage[name] - lineages,
				s_format("%s is a lineage support used %d times; the character can use it %d.", name, lineage[name], lineages))
		end
	end
	local skillSlots = limit("SkillSlots")
	if groups > skillSlots then
		add("groups", groups - skillSlots, s_format("%d skill gem groups; the character can have %d.", groups, skillSlots))
	end

	local charms = 0
	for _, slot in ipairs(tab.orderedSlots) do
		local item = slot.active and at.itemIn(slot)
		if item and item.type == "Charm" then
			charms = charms + 1
		end
	end
	if output.CharmLimit and charms > output.CharmLimit then
		add("charms", charms - output.CharmLimit, s_format("%d charms are active; the belt has room for %d.", charms, output.CharmLimit))
	end

	if not build.configTab.input.ignoreJewelLimits then
		local jewels, most, keys = { }, { }, { }
		for _, entry in ipairs(worn) do
			local item = entry.item
			if item.limit then
				local key = item.base.subType == "Timeless" and "Historic" or item.title
				if not jewels[key] then
					t_insert(keys, key)
				end
				jewels[key], most[key] = (jewels[key] or 0) + 1, m_max(most[key] or 0, item.limit)
			end
		end
		for _, key in ipairs(keys) do
			if jewels[key] > most[key] then
				add("jewel|" .. key, jewels[key] - most[key],
					s_format("%d %s jewels are socketed; at most %d.", jewels[key], key, most[key]))
			end
		end
	end

	local runesSeen = { }
	for _, names in ipairs(at.warnings and at.warnings.augmentLimitWarning or { }) do
		if not runesSeen[names] then
			runesSeen[names] = true
			local limited, first = { }, nil
			for name in names:gmatch("[^,]+") do
				name = name:match("^%s*(.-)%s*$")
				first = first or name
				limited[name] = true
			end
			local _, mod = next(data.itemMods.Runes[first] or { })
			local most = mod and mod.limit or 1
			local count = 0
			for _, entry in ipairs(worn) do
				for i = 1, entry.item.itemSocketCount or 0 do
					count = count + (limited[entry.item.runes and entry.item.runes[i]] and 1 or 0)
				end
			end
			add("rune|" .. names, m_max(count - most, 1), count > most
				and s_format("%d of the limited rune %s are socketed; at most %d.", count, names, most)
				or s_format("More of the limited rune %s are socketed than the %d allowed.", names, most))
		end
	end
	return problems
end

--- T.Problems of the open build as it is calculated now.
function T.BuildProblems(build)
	return T.Problems({
		build = build,
		output = build.calcsTab.mainOutput,
		spec = build.spec,
		warnings = build.calcsTab.mainEnv.itemWarnings,
		itemIn = function(slot)
			return build.itemsTab.items[slot.selItemId]
		end,
	})
end

--- What after has that before did not, or has bigger (blocked), and what before had and after still has
--- (alreadyBlocked), as texts.
function T.NewProblems(before, after)
	local sizes = { }
	for _, problem in ipairs(before) do
		sizes[problem.key] = sizes[problem.key] or { }
		t_insert(sizes[problem.key], problem.size)
	end
	local blocked, already = { }, { }
	for _, problem in ipairs(after) do
		local was = sizes[problem.key] and table.remove(sizes[problem.key], 1)
		t_insert(was and problem.size <= was and already or blocked, problem.text)
	end
	return blocked, already
end
