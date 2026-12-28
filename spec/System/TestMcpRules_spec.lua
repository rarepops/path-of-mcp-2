local McpTools = LoadModule("Modules/McpTools")
local dkjson = require "dkjson"

-- What the game would not allow (Modules/McpTools/Rules): held against real items, the game's own item text and the
-- rules the game states in its help texts.

local T

local function readFixture(name)
	local file = assert(io.open("../spec/System/fixtures/" .. name, "r"))
	local text = file:read("*a")
	file:close()
	return text
end

-- A real PoE2 build (a level 93 Blood Mage).
local GRIM_PILLARS = readFixture("McpTrade - Grim Pillars.xml")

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

local FOURTH_SUFFIX = "\n{ Suffix Modifier \"of the Lynx\" (Tier: 5) — Attribute }\n+11(9-12) to Dexterity"

local function parse(raw)
	return new("Item"):Item(raw)
end

-- The item's lines without any mark, as a client writes them and the trade site gives them
local function plainText(item)
	local lines = { "Rarity: " .. item.rarity, "Test Thing", item.baseName, "Item Level: " .. (item.itemLevel or 80),
		"Implicits: " .. #item.implicitModLines }
	for _, list in ipairs({ item.implicitModLines, item.explicitModLines }) do
		for _, modLine in ipairs(list) do
			if not modLine.disabled and item:CheckModLineVariant(modLine) then
				table.insert(lines, (modLine.line:gsub("\n", " ")))
			end
		end
	end
	return table.concat(lines, "\n")
end

local function countOf(item)
	local rules = T.ItemModifiers(item)
	return { rules.count.Prefix, rules.count.Suffix, rules.count.all, rules.count.crafted }
end

describe("MCP rules", function()
	before_each(function()
		local registry = McpTools.New({ })
		assert.is_true(registry:Load("Rules", function(helpers)
			T = helpers
			LoadModule("Modules/McpTools/Rules", helpers)
		end))
	end)

	it("calls no magic or rare item of a real build, and no rare template, impossible, as it is or as plain lines", function()
		loadBuildFromXML(GRIM_PILLARS, "Grim Pillars")
		local seen = 0
		for _, item in pairs(build.itemsTab.items) do
			if item.rarity == "MAGIC" or item.rarity == "RARE" then
				seen = seen + 1
				assert.are.same({ }, T.ItemBlocked(item), item.name)
				local plain = parse(plainText(item))
				assert.are.same({ }, T.ItemBlocked(plain), "plain lines of " .. item.name)
				-- Plain lines never count more of a kind than the item has
				if item.crafted then
					local known, written = T.ItemModifiers(item), T.ItemModifiers(plain)
					assert.is_true(written.count.Prefix <= known.count.Prefix, item.name)
					assert.is_true(written.count.Suffix <= known.count.Suffix, item.name)
				end
			end
		end
		assert.is_true(seen > 10, "items seen: " .. seen)
		local templates = 0
		for _, raw in pairs(data.rares) do
			local item = parse("Rarity: Rare\n" .. raw)
			if item.base then
				templates = templates + 1
				assert.are.same({ }, T.ItemBlocked(item), item.name)
			end
		end
		assert.is_true(templates > 100, "templates seen: " .. templates)
	end)

	it("counts no more prefixes or suffixes on a listing of the trade site than the site says it has", function()
		local listings = dkjson.decode(readFixture("McpTrade - ring listings.json")).result
		assert.are.equals(20, #listings)
		local function strip(text)
			return (text:gsub("%[([^%]|]+)|([^%]]+)%]", "%2"):gsub("%[([^%]]+)%]", "%1"))
		end
		for _, listing in ipairs(listings) do
			local truth, modifiers = { P = 0, S = 0 }, { }
			local lines = { "Rarity: " .. listing.item.rarity }
			if listing.item.name ~= "" then
				table.insert(lines, listing.item.name)
			end
			table.insert(lines, listing.item.typeLine)
			table.insert(lines, "Item Level: " .. listing.item.ilvl)
			table.insert(lines, "Implicits: " .. #(listing.item.implicitMods or { }))
			for _, name in ipairs({ "implicitMods", "explicitMods", "craftedMods", "desecratedMods", "fracturedMods" }) do
				for _, line in ipairs(listing.item[name] or { }) do
					table.insert(lines, strip(line.description))
					if name ~= "implicitMods" then
						for _, mod in ipairs(line.mods or { }) do
							local kind = (mod.tier or ""):match("^[PS]")
							if kind and not modifiers[mod.name .. kind] then
								modifiers[mod.name .. kind] = true
								truth[kind] = truth[kind] + 1
							end
						end
					end
				end
			end
			local item = parse(table.concat(lines, "\n"))
			local rules = T.ItemModifiers(item)
			local text = table.concat(lines, " / ")
			assert.are.same({ }, T.ItemBlocked(item), text)
			if rules then
				assert.is_true(rules.count.Prefix <= truth.P, text)
				assert.is_true(rules.count.Suffix <= truth.S, text)
			end
		end
	end)

	it("counts a plain line of added life as a prefix, though a mutated unique has a suffix that reads the same", function()
		local rules = T.ItemModifiers(parse("Rarity: RARE\nTest Thing\nRuby Ring\nImplicits: 0\n+80 to maximum Life"))
		assert.are.same({ 1, 0, 1, true }, { rules.count.Prefix, rules.count.Suffix, rules.count.all, rules.complete })
	end)

	it("counts a modifier of several lines once, whichever the item can have, with the game's marks or without", function()
		local tried = 0
		for _, name in ipairs({ "Solar Amulet", "Vile Robe", "Chieftain Bow", "Emerald" }) do
			local head = "Rarity: RARE\nTest Thing\n" .. name .. "\nImplicits: 0\n"
			local base = parse(head)
			for _, list in ipairs({ base.affixes, data.itemMods.Desecrated, data.itemMods.Bloodmarked }) do
				for id, mod in pairs(list) do
					if mod[2] and (mod.type == "Prefix" or mod.type == "Suffix") and base:GetModSpawnWeight(mod) > 0 then
						tried = tried + 1
						for _, mark in ipairs({ "", "{" .. mod.type:lower() .. "}" }) do
							local count = T.ItemModifiers(parse(head .. mark .. table.concat(mod, "\n" .. mark))).count
							assert.is_true(count.all <= 1 and count.Prefix + count.Suffix <= 1, id .. " on " .. name)
						end
					end
				end
			end
		end
		assert.is_true(tried > 40, "modifiers tried: " .. tried)
		-- Bloodmarked modifiers have a list of their own
		assert.are.equals(1, T.ItemModifiers(parse("Rarity: RARE\nTest Thing\nVile Robe\nImplicits: 0\n"
			.. "Gain 7% of maximum Life as Extra maximum Energy Shield")).count.Suffix)
	end)

	it("counts two crafted lines it does not know as one modifier: they can be of one", function()
		local rules = T.ItemModifiers(parse("Rarity: RARE\nTest Thing\nRuby Ring\nImplicits: 0\n"
			.. "{crafted}{prefix}Nearby enemies are confused\n{crafted}{prefix}Nearby allies are amused"))
		assert.are.same({ 1, 1, false }, { rules.count.all, rules.count.crafted, rules.complete })
	end)

	it("gives a mark to the modifier it belongs to when two share a wording, in either order", function()
		local function life(mark)
			return "{ " .. mark .. "Prefix Modifier \"Hale\" }\n+15 to maximum Life"
		end
		local function hybrid(mark)
			return "{ " .. mark .. "Prefix Modifier \"Monk's\" }\n10% increased Energy Shield\n+8 to maximum Life"
		end
		local function marked(mark, ...)
			local names = { }
			for _, modifier in ipairs(T.ItemModifiers(parse("Rarity: Rare\nTest Thing\nVile Robe\n--------\nItem Level: 80\n--------\n"
				.. table.concat({ ... }, "\n"))).known) do
				table.insert(names, modifier[mark] and modifier.mod.affix or nil)
			end
			return names
		end
		for word, mark in pairs({ ["Crafted "] = "crafted", ["Desecrated "] = "desecrated", ["Fractured "] = "fractured" }) do
			assert.are.same({ "Hale" }, marked(mark, life(word), hybrid("")), mark)
			assert.are.same({ "Hale" }, marked(mark, hybrid(""), life(word)), mark)
			assert.are.same({ "Monk's" }, marked(mark, life(""), hybrid(word)), mark)
			assert.are.same({ "Monk's" }, marked(mark, hybrid(word), life("")), mark)
		end
	end)

	it("says a rare item has a suffix too many however it is written: as copied, as Path of Building writes it, as plain lines, or as one line added", function()
		local bow = parse(BOW)
		assert.are.same({ }, T.ItemBlocked(bow))
		local four = parse(BOW .. FOURTH_SUFFIX)
		local written = {
			["the game's advanced copy"] = four,
			["Path of Building's text"] = parse(four:BuildRaw()),
			["plain lines"] = parse(plainText(four)),
			["a line added to a full item"] = parse(bow:BuildRaw() .. "\n+11 to Dexterity"),
		}
		for how, item in pairs(written) do
			local reasons = T.ItemBlocked(item)
			-- When the suffixes are over, the total is not said as well
			assert.are.equals(1, #reasons, how .. ": " .. table.concat(reasons, " | "))
			assert.is_truthy(reasons[1]:match("^4 suffixes, at most 3: "), how .. ": " .. reasons[1])
			assert.is_truthy(reasons[1]:find("'+11 to Dexterity'", 1, true), how .. ": " .. reasons[1])
			assert.is_truthy(reasons[1]:find("'Gain 77 Life per enemy killed'", 1, true), how .. ": " .. reasons[1])
		end
	end)

	it("says more modifiers than the item can have when no kind of them is over", function()
		-- Three prefixes, three suffixes and one crafted line of no known kind
		local item = parse(table.concat({ "Rarity: Rare", "Test Thing", "Chieftain Bow", "Item Level: 80", "Implicits: 0",
			"Adds 19 to 33 Physical Damage", "Adds 10 to 20 Fire Damage", "Adds 1 to 40 Lightning Damage", "+20 to Dexterity",
			"Gain 77 Life per enemy killed", "Gain 17 Mana per enemy killed", "{crafted}Nearby enemies are confused" }, "\n"))
		local reasons = T.ItemBlocked(item)
		assert.are.equals(1, #reasons, table.concat(reasons, " | "))
		assert.is_truthy(reasons[1]:match("^7 modifiers, at most 6: "), reasons[1])
	end)

	it("says a second crafted modifier is too many, unless a rune allows one more", function()
		local function withSecond(text)
			local item = parse(parse(text):BuildRaw())
			table.insert(item.explicitModLines, { line = "+2 to Level of all Attack Skills", modTags = { "attack" }, custom = true, crafted = true, suffix = true })
			item:BuildAndParseRaw()
			return parse(item:BuildRaw())
		end
		-- One suffix left free
		local text = BOW:gsub("{ Suffix Modifier \"of Consumption\"[^\n]*\n[^\n]*$", "")
		local reasons = T.ItemBlocked(withSecond(text))
		assert.are.equals(1, #reasons, table.concat(reasons, " | "))
		assert.are.equals("2 crafted modifiers, at most 1: 'Adds 19 to 33 Physical Damage', '+2 to Level of all Attack Skills'.", reasons[1])
		local runed = text:gsub("36%% increased Physical Damage %(rune%)", "18%% increased Physical Damage (rune)\nCan have 1 additional Crafted Modifier (rune)")
		assert.are.same({ }, T.ItemBlocked(withSecond(runed)))
	end)

	it("says two modifiers of one group, and one above the item level unless it is fractured, crafted or desecrated", function()
		local item = parse(BOW)
		item.prefixes[1] = { modId = "LocalIncreasedPhysicalDamagePercent6", range = 0.5 }
		item.prefixes[2] = { modId = "LocalIncreasedPhysicalDamagePercent7", range = 0.5 }
		item.prefixes[3] = { modId = "None" }
		item.itemLevel = 80
		item:Craft()
		local reasons = T.ItemBlocked(item)
		assert.are.equals(1, #reasons, table.concat(reasons, " | "))
		assert.is_truthy(reasons[1]:find("of the same group", 1, true), reasons[1])

		local function atLevel(flags)
			local low = parse(BOW)
			low.prefixes[1] = { modId = "LocalIncreasedPhysicalDamagePercent7", range = 0.5 }
			low.prefixes[2] = { modId = "None" }
			low.prefixes[3] = { modId = "None" }
			low.suffixes[1], low.suffixes[2], low.suffixes[3] = { modId = "None" }, { modId = "None" }, { modId = "None" }
			for flag in pairs(flags) do
				low.prefixes[1][flag] = true
			end
			low.itemLevel = 70
			low:Craft()
			return T.ItemBlocked(low)
		end
		local tooHigh = atLevel({ })
		assert.are.equals(1, #tooHigh, table.concat(tooHigh, " | "))
		assert.is_truthy(tooHigh[1]:find("level 75 modifier; the item level is 70", 1, true), tooHigh[1])
		assert.are.same({ }, atLevel({ fractured = true }))
		assert.are.same({ }, atLevel({ crafted = true }))
		assert.are.same({ }, atLevel({ desecrated = true }))
	end)

	it("counts the lines of the trade site's and the game's marks, and knows when every kind is known", function()
		assert.are.same({ 3, 3, 6, 1 }, countOf(parse(BOW)))
		assert.is_true(T.ItemModifiers(parse(BOW)).complete)
		assert.is_false(T.ItemModifiers(parse("Rarity: Rare\nTest Thing\nChieftain Bow\nImplicits: 0\n+2 to Level of all Attack Skills\nNot a modifier of anything")).complete)
		assert.is_nil(T.ItemModifiers(parse("Rarity: Normal\nChieftain Bow")))
	end)

	it("gives how many more supports of each attribute a character can take", function()
		loadBuildFromXML(GRIM_PILLARS, "Grim Pillars")
		runCallback("OnFrame")
		assert.are.same({ strength = 11, dexterity = 5, intelligence = 37 }, T.SupportRoom(build))
	end)

	it("frees the place of every support it is told will go, and of none that was not counted", function()
		loadBuildFromXML(GRIM_PILLARS, "Grim Pillars")
		runCallback("OnFrame")
		local spark = build.skillsTab.socketGroupList[2]
		local supports, expected = { }, T.SupportRoom(build)
		for place = 2, #spark.gemList do
			local gem = spark.gemList[place]
			local attribute = ({ "strength", "dexterity", "intelligence" })[gem.gemData.grantedEffect.color]
			table.insert(supports, gem)
			expected[attribute] = expected[attribute] + 1
		end
		assert.are.equals(5, #supports)
		assert.are.same(expected, T.SupportRoom(build, supports))
		assert.are.same(T.SupportRoom(build), T.SupportRoom(build, { }))
		-- A candidate is judged as if those places were free: the gem the skill has is no longer in the way
		assert.is_truthy((T.SupportRules(build, spark)(supports[1].gemData)))
		assert.is_nil((T.SupportRules(build, spark, supports)(supports[1].gemData)))
		-- A disabled support was not counted, so it frees nothing
		spark.gemList[2].enabled = false
		build.buildFlag = true
		runCallback("OnFrame")
		assert.are.same(T.SupportRoom(build), T.SupportRoom(build, { spark.gemList[2] }))
	end)

	it("tells what a change adds or makes worse from what was wrong before", function()
		local before = { { key = "Spirit", size = 91, text = "Spirit -91" }, { key = "gem", size = 1, text = "one gem" } }
		local after = { { key = "Spirit", size = 100, text = "Spirit -100" }, { key = "gem", size = 1, text = "one gem" },
			{ key = "gem", size = 1, text = "another gem" }, { key = "Str", size = 3, text = "Strength" } }
		local blocked, already = T.NewProblems(before, after)
		assert.are.same({ "Spirit -100", "another gem", "Strength" }, blocked)
		assert.are.same({ "one gem" }, already)
		blocked, already = T.NewProblems(after, before)
		assert.are.same({ }, blocked)
		assert.are.same({ "Spirit -91", "one gem" }, already)
		blocked, already = T.NewProblems({ }, { })
		assert.are.same({ }, blocked)
		assert.are.same({ }, already)
	end)
end)
