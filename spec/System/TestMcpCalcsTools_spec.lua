local McpTools = LoadModule("Modules/McpTools")
local McpProtocol = LoadModule("Modules/McpProtocol")
local dkjson = require "dkjson"

local registry

local function readFixture(name)
	local file = assert(io.open("../spec/System/fixtures/" .. name, "r"))
	local text = file:read("*a")
	file:close()
	return text
end

-- A real PoE2 build (a level 93 Blood Mage), as saved by Path of Building.
local GRIM_PILLARS = readFixture("McpTrade - Grim Pillars.xml")

-- Path of Building's own side bar comparison. TestItemsTab_spec replaces it on the build, a table every
-- spec shares, and leaves it replaced; the results here report what it writes.
local addStatComparesToTooltip = LoadModule("Modules/Build").AddStatComparesToTooltip

-- Items from real PoE2 builds.
local HELMET = [[Rarity: RARE
Onslaught Glance
Ancestral Tiara
Energy Shield: 349
Item Level: 81
Quality: 20
Sockets: S
Rune: Idol of Eeshta
LevelReq: 80
Implicits: 2
{enchant}{rune}15% increased Cost Efficiency
{enchant}{rune}Bonded: Meta Skills have 15% increased Reservation Efficiency
{desecrated}+61 to maximum Energy Shield
71% increased Energy Shield
+37 to maximum Life
+32 to maximum Mana
32% increased Critical Hit Chance
+35 to Intelligence
+23% to Lightning Resistance]]
local BELT = [[Rarity: RARE
Hypnotic Trap
Linen Belt
Charm Slots: 1
Item Level: 80
LevelReq: 0
Implicits: 2
25% increased Mana Recovery from Flasks
Has 1 Charm Slot
+110 to maximum Life]]
local RING = [[Rarity: RARE
Gale Loop
Ruby Ring
Item Level: 80
LevelReq: 0
Implicits: 1
+25% to Fire Resistance
+80 to maximum Life
+30% to Cold Resistance]]

-- Call a tool the way the protocol does; returns result, message.
local function call(name, args)
	local def = registry.tools.find(name)
	assert.is_truthy(def, "no tool " .. name)
	local invalid = McpProtocol.ValidateArguments(def.inputSchema, args or McpProtocol.Object())
	assert.is_nil(invalid)
	local answers = { }
	registry.tools.call(def, args or { }, function(result, message)
		table.insert(answers, { result = result, message = message })
	end)
	assert.are.equals(1, #answers, "expected one answer from " .. name)
	return answers[1].result, answers[1].message
end

local function ok(name, args)
	local result, message = call(name, args)
	assert.is_truthy(result, tostring(message))
	return result
end

local function fails(name, args)
	local result, message = call(name, args)
	assert.is_nil(result)
	assert.is_string(message)
	return message
end

-- Let the build recalculate as a frame does.
local function frame()
	build.buildFlag = true
	runCallback("OnFrame")
end

-- Add an item from its text and put it in a slot, as choosing it in the slot's list does.
local function equip(text, slotName)
	local item = new("Item"):Item(text)
	build.itemsTab:AddItem(item, true)
	if slotName then
		build.itemsTab.slots[slotName]:SetSelItemId(item.id)
	end
	build.itemsTab:PopulateSlots()
	frame()
	return item
end

-- Clear the unsaved flags, as saving the build does.
local function markSaved()
	build.modFlag = false
	build.itemsTab.modFlag = false
end

-- What a simulation must leave as it was: the build's items, slots and flags, and its numbers.
local function snapshot()
	local slots = { }
	for _, slot in ipairs(build.itemsTab.orderedSlots) do
		slots[slot.slotName] = { slot.selItemId, slot.active and true or false }
	end
	local items = { }
	for id, item in pairs(build.itemsTab.items) do
		items[id] = item.raw
	end
	return {
		slots = slots,
		items = items,
		order = copyTable(build.itemsTab.itemOrderList),
		modFlag = build.modFlag or false,
		itemsModFlag = build.itemsTab.modFlag or false,
		buildFlag = build.buildFlag or false,
		life = build.calcsTab.mainOutput.Life,
		es = build.calcsTab.mainOutput.EnergyShield,
	}
end

local function contains(list, value)
	for _, entry in ipairs(list or { }) do
		if entry == value then
			return true
		end
	end
	return false
end

-- Whether some line contains the text.
local function anyLine(lines, text)
	for _, line in ipairs(lines or { }) do
		if line:find(text, 1, true) then
			return true
		end
	end
	return false
end

-- The unallocated node of the main tree nearest the allocated one that passes wanted(node), with the
-- lowest id among the nearest: the tests' stand-in for a passive a user picks.
local function nearest(wanted, minPoints)
	local best
	for _, node in pairs(build.spec.nodes) do
		local points = node.path and #node.path
		if not node.alloc and points and points >= (minPoints or 1) and not node.ascendancyName and node.type ~= "OnlyImage"
			and not node.unlockConstraint and wanted(node) then
			if not best or points < #best.path or (points == #best.path and node.id < best.id) then
				best = node
			end
		end
	end
	assert.is_truthy(best, "no such node")
	return best
end

local function isAttribute(node)
	return build.spec.tree.nodes[node.id].isAttribute and true or false
end

local function ofType(nodeType)
	return function(node)
		return node.type == nodeType and not isAttribute(node)
	end
end

local function ascendancyNode(name)
	local best
	for _, node in pairs(build.spec.nodes) do
		if node.ascendancyName == name and node.type == "Notable" and not node.isMultipleChoiceOption and (not best or node.id < best.id) then
			best = node
		end
	end
	return best
end

-- What a simulation must leave as it was on the tree: the allocated passives with their weapon set and
-- attribute, the ascendancy, the undo steps, the search highlight.
local function treeSnapshot()
	local spec = build.spec
	local allocated = { }
	for id, node in pairs(spec.allocNodes) do
		allocated[id] = { node.allocMode or 0, node.dn }
	end
	return {
		allocated = allocated,
		ascendancy = spec.curAscendClassId,
		undo = #spec.undo,
		searchStrCached = build.treeTab.viewer.searchStrCached,
		modFlag = build.modFlag or false,
	}
end

-- The output fields compared with what the real change gives.
local TREE_FIELDS = { "Life", "Mana", "EnergyShield", "Str", "Dex", "Int", "Evasion", "Armour", "FireResist", "Spirit", "TotalEHP" }

-- After the same change was made for real: the simulation gave its numbers and what it added and removed.
local function sameAsTreeSet(simulated, done)
	for _, field in ipairs(TREE_FIELDS) do
		assert.are.equals(build.calcsTab.mainOutput[field], simulated.values[field] and simulated.values[field].after, field)
	end
	assert.are.same(done.statChanges, simulated.statChanges)
	local passives = simulated.simulated.passives
	assert.are.same(done.added, passives.added)
	assert.are.same(done.removed, passives.removed)
	assert.are.same(done.jewelsLeft, passives.jewelsLeft)
	assert.are.same(done.ascendancySwitched, passives.ascendancySwitched)
	-- The top bar's counter as the window shows it once the change is made
	for _, name in ipairs({ "passives", "weaponSet1", "weaponSet2", "ascendancy" }) do
		assert.are.same(done.points[name], passives.points[name], name)
	end
end

describe("MCP calcs tools", function()
	before_each(function()
		if build then
			build.abortSave = true
		end
		while main.popups[1] do
			main:ClosePopup()
		end
		newBuild()
		build.AddStatComparesToTooltip = addStatComparesToTooltip
		registry = McpTools.New({ })
		for _, name in ipairs({ "Rules", "Items", "Tree", "Config", "Skills", "Calcs" }) do
			assert.is_true(registry:Load(name, function(T)
				LoadModule("Modules/McpTools/" .. name, T)
			end))
		end
	end)

	after_each(function()
		build.abortSave = true
		while main.popups[1] do
			main:ClosePopup()
		end
	end)

	describe("simulate", function()
		it("works out what a new item in a slot would change, as equipping it then calculates, leaving the build as it was", function()
			frame()
			markSaved()
			local before = snapshot()
			local result = ok("simulate", { equip = { text = HELMET, slot = "Helmet" }, fields = { "Life", "EnergyShield" } })
			assert.are.same(before, snapshot())
			assert.are.equals("Helmet", result.simulated.equip.slot)
			assert.are.equals("Onslaught Glance, Ancestral Tiara", result.simulated.equip.name)
			assert.is_nil(result.simulated.equip.replaced)
			assert.is_true(anyLine(result.statChanges, "Life"))
			assert.is_true(anyLine(result.statChanges, "Energy Shield"))
			assert.are.equals(before.life, result.values.Life.before)
			assert.are.equals(before.es, result.values.EnergyShield.before)

			-- Equipping it for real gives the numbers the simulation gave
			equip(HELMET, "Helmet")
			assert.are.equals(build.calcsTab.mainOutput.Life, result.values.Life.after)
			assert.are.equals(build.calcsTab.mainOutput.EnergyShield, result.values.EnergyShield.after)
		end)

		it("simulates a build item in place of the one in the slot, naming the one it replaces", function()
			local equipped = equip(RING, "Ring 1")
			local spare = equip(RING:gsub("%+80 to maximum Life", "+20 to maximum Life"), nil)
			frame()
			local before = snapshot()
			local result = ok("simulate", { equip = { item = spare.id, slot = "Ring 1" }, fields = { "Life" } })
			assert.are.same(before, snapshot())
			assert.are.same({ slot = "Ring 1", id = spare.id, name = spare.name, replaced = { id = equipped.id, name = equipped.name } }, result.simulated.equip)
			assert.is_true(result.values.Life.after < before.life)
			build.itemsTab.slots["Ring 1"]:SetSelItemId(spare.id)
			frame()
			assert.are.equals(build.calcsTab.mainOutput.Life, result.values.Life.after)
		end)

		it("simulates a unique with its variants chosen, as items_set would equip it", function()
			frame()
			-- The user's item open in the editor, and the database's entry, stay as they were
			local open = new("Item"):Item(HELMET)
			build.itemsTab:SetDisplayItem(open)
			local anvil
			for name, item in pairs(main.uniqueDB.list) do
				if name:match("^The Anvil") then
					anvil = item
				end
			end
			local anvilRaw = anvil.raw
			local fields = { "Life", "Mana", "Str", "Dex", "Int", "FireResist", "ColdResist", "LightningResist", "ChaosResist" }
			local request = { unique = "The Anvil", variants = { { dropdown = 1, choice = "Pre 0.2.0" } } }
			local result = ok("simulate", { equip = request, fields = fields })
			assert.are.equals("Amulet", result.simulated.equip.slot)
			assert.are.equals(0, #build.itemsTab.itemOrderList)
			assert.are.equals(open, build.itemsTab.displayItem)
			assert.are.equals(anvilRaw, anvil.raw)
			build.itemsTab:SetDisplayItem()
			request.action = "equip"
			ok("items_set", { changes = { request } })
			frame()
			for _, field in ipairs(fields) do
				assert.are.equals(build.calcsTab.mainOutput[field], result.values[field] and result.values[field].after, field)
			end
		end)

		it("simulates taking an item out of its slot", function()
			local helmet = equip(HELMET, "Helmet")
			local before = snapshot()
			local result = ok("simulate", { unequip = "helmet", fields = { "EnergyShield" } })
			assert.are.same(before, snapshot())
			assert.are.same({ slot = "Helmet", id = helmet.id, name = helmet.name }, result.simulated.unequip)
			build.itemsTab.slots["Helmet"]:SetSelItemId(0)
			frame()
			assert.are.equals(build.calcsTab.mainOutput.EnergyShield, result.values.EnergyShield.after)
			local message = fails("simulate", { unequip = "Helmet" })
			assert.is_truthy(message:find("no item in Helmet", 1, true), message)
		end)

		it("puts an item without a slot in the first empty slot that takes it, as items_set does", function()
			equip(RING, "Ring 1")
			local result = ok("simulate", { equip = { text = RING } })
			assert.are.equals("Ring 2", result.simulated.equip.slot)
			equip(RING, "Ring 2")
			local message = fails("simulate", { equip = { text = RING } })
			assert.is_truthy(message:find("Ring 1, Ring 2", 1, true), message)
		end)

		it("refuses a slot that does not take the item, naming the slots it goes in", function()
			local message = fails("simulate", { equip = { text = HELMET, slot = "Ring 1" } })
			assert.is_truthy(message:find("does not go in Ring 1", 1, true), message)
			assert.is_truthy(message:find("It goes in: Helmet", 1, true), message)
		end)

		it("simulates one change of slot per call", function()
			equip(HELMET, "Helmet")
			local message = fails("simulate", { equip = { text = RING }, unequip = "Helmet" })
			assert.is_truthy(message:find("one slot at a time", 1, true), message)
			message = fails("simulate", { fields = { "Life" } })
			assert.is_truthy(message:find("Nothing to simulate", 1, true), message)
		end)

		-- Runes on the character count once its own modifiers say so. An amulet that says it is not enough: the window shows
		-- the slots, and the calculator leaves the runes out.
		local function tattooRunes()
			build.configTab.input.customMods = "Can tattoo Runes onto your body, gaining"
			build.configTab:BuildModList()
			frame()
		end

		it("simulates a character rune, as choosing it in the slot's list then calculates", function()
			tattooRunes()
			local control = build.itemsTab.runeSlots["Helmet Rune #1"]
			control:SelByValue("Body Rune", "name")
			local index = control.selIndex
			local rune = control.list[index]
			control:SetSel(1)
			frame()
			local fields = { "Life", "Mana", "EnergyShield", "Str", "Dex", "Int", "FireResist", "ColdResist", "LightningResist", "ChaosResist", "Armour", "Evasion", "Spirit" }
			local before = snapshot()
			local result = ok("simulate", { characterRune = { slot = "Helmet Rune #1", rune = rune.name }, fields = fields })
			assert.are.same(before, snapshot())
			-- An empty rune slot holds "None": nothing is replaced
			assert.are.same({ slot = "Helmet Rune #1", rune = rune.name }, result.simulated.characterRune)
			control:SetSel(index)
			frame()
			for _, field in ipairs(fields) do
				assert.are.equals(build.calcsTab.mainOutput[field], result.values[field] and result.values[field].after, field)
			end
			assert.are_not.equals(result.values.Life.before, result.values.Life.after)
		end)

		it("turns flasks and charms on or off for the calculation, as their check boxes then calculate", function()
			equip(BELT, "Belt")
			equip("New Item\nLesser Life Flask", "Flask 1")
			equip("New Item\nRuby Charm", "Charm 1")
			local before = snapshot()
			local result = ok("simulate", { toggle = { "Flask 1", "charm 1" }, fields = { "FireResist" } })
			assert.are.same(before, snapshot())
			assert.are.same({ { slot = "Flask 1", name = "New Item, Lesser Life Flask", active = true }, { slot = "Charm 1", name = "New Item, Ruby Charm", active = true } },
				result.simulated.toggle)
			build.itemsTab.slots["Flask 1"].controls.activate.changeFunc(true)
			build.itemsTab.slots["Charm 1"].controls.activate.changeFunc(true)
			frame()
			assert.are.equals(build.calcsTab.mainOutput.FireResist, result.values.FireResist.after)
			assert.are_not.equals(result.values.FireResist.before, result.values.FireResist.after)
			-- Now on: turning it off
			result = ok("simulate", { toggle = { "Charm 1" } })
			assert.is_false(result.simulated.toggle[1].active)
			assert.is_truthy(fails("simulate", { toggle = { "Flask 2" } }):find("no item", 1, true))
			assert.is_truthy(fails("simulate", { toggle = { "Helmet" } }):find("flask or charm", 1, true))
			assert.is_truthy(fails("simulate", { toggle = { "Charm 1", "Charm 1" } }):find("twice", 1, true))
		end)

		it("says when the belt has no room for a charm turned on", function()
			equip(BELT, "Belt")
			equip("New Item\nRuby Charm", "Charm 1")
			equip("New Item\nSapphire Charm", "Charm 2")
			build.itemsTab.slots["Charm 1"].controls.activate.changeFunc(true)
			frame()
			local result = ok("simulate", { toggle = { "Charm 2" } })
			assert.is_true(anyLine(result.notes, "leaves out the one in Charm 2"))
		end)

		it("says when the belt has no room for a new charm turned on in its slot", function()
			equip(BELT, "Belt")
			equip("New Item\nRuby Charm", "Charm 1")
			build.itemsTab.slots["Charm 1"].controls.activate.changeFunc(true)
			frame()
			local result = ok("simulate", { equip = { text = "New Item\nSapphire Charm", slot = "Charm 2" }, toggle = { "Charm 2" } })
			assert.is_true(anyLine(result.notes, "leaves out the one in Charm 2"))
		end)

		it("turns on the item given for a flask or charm slot when the slot is toggled", function()
			equip(BELT, "Belt")
			local result = ok("simulate", { equip = { text = "New Item\nRuby Charm", slot = "Charm 1" }, toggle = { "Charm 1" }, fields = { "FireResist" } })
			assert.are.equals("New Item, Ruby Charm", result.simulated.toggle[1].name)
			assert.is_true(result.simulated.toggle[1].active)
			equip("New Item\nRuby Charm", "Charm 1")
			build.itemsTab.slots["Charm 1"].controls.activate.changeFunc(true)
			frame()
			assert.are.equals(build.calcsTab.mainOutput.FireResist, result.values.FireResist.after)
		end)

		it("says what the character would lack after the change, and the fields it does not have", function()
			local result = ok("simulate", { equip = { text = "Rarity: NORMAL\nExpert Dualstring Bow\nLevelReq: 78" }, fields = { "Life", "NoSuchField" } })
			assert.is_true(anyLine(result.blocked, "Dexterity requirement"))
			assert.are.same({ "NoSuchField" }, result.missing)
		end)

		it("says when the item goes in the weapon set Path of Building does not calculate with", function()
			-- The main skill in Weapon Set I only, the window showing Weapon Set II
			build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
			local group = build.skillsTab.socketGroupList[1]
			group.set1, group.set2 = true, false
			build.mainSocketGroup = 1
			build.itemsTab.activeItemSet.weaponSet = 2
			frame()
			assert.are.equals(1, build.calcsTab.mainEnv.weaponSet)
			local result = ok("simulate", { equip = { text = "New Item\nCrude Bow", slot = "Weapon 1 Swap" } })
			assert.is_true(anyLine(result.notes, "calculates with weapon set 1"))
			assert.are.same({ }, result.statChanges)
		end)

		it("says that equipping the item already in the slot changes nothing", function()
			local ring = equip(RING, "Ring 1")
			local result = ok("simulate", { equip = { item = ring.id, slot = "Ring 1" } })
			assert.are.same({ slot = "Ring 1", id = ring.id, name = ring.name }, result.simulated.equip)
			assert.are.same({ "'" .. ring.name .. "' is already in Ring 1, so equipping it changes nothing." }, result.notes)
			assert.are.same({ }, result.statChanges)
		end)

		it("says what a new item takes over from the item in its slot, as items_set does", function()
			equip(HELMET, "Helmet")
			local plain = "Rarity: RARE\nGrim Visage\nAncestral Tiara\nSockets: S\nImplicits: 0\n+20 to maximum Life"
			local result = ok("simulate", { equip = { text = plain, slot = "Helmet" } })
			assert.are.same({ runes = { "Idol of Eeshta" } }, result.simulated.equip.copied)
			result = ok("simulate", { equip = { text = plain, slot = "Helmet", copyAugments = false } })
			assert.is_nil(result.simulated.equip.copied)
		end)

		it("names the character rune another one replaces, and says that choosing the one already there changes nothing", function()
			tattooRunes()
			local control = build.itemsTab.runeSlots["Helmet Rune #1"]
			local first, second = control.list[2].name, control.list[3].name
			control:SetSel(2)
			frame()
			local result = ok("simulate", { characterRune = { slot = "Helmet Rune #1", rune = second } })
			assert.are.same({ slot = "Helmet Rune #1", rune = second, replaced = first }, result.simulated.characterRune)
			assert.is_nil(result.notes)
			result = ok("simulate", { characterRune = { slot = "Helmet Rune #1", rune = first } })
			assert.are.same({ slot = "Helmet Rune #1", rune = first }, result.simulated.characterRune)
			assert.are.same({ "Helmet Rune #1 already has " .. first .. ", so choosing it changes nothing." }, result.notes)
		end)

		it("puts the check boxes of flasks and charms back when the calculation fails, and passes the failure on", function()
			equip(BELT, "Belt")
			equip("New Item\nRuby Charm", "Charm 1")
			equip("New Item\nLesser Life Flask", "Flask 1")
			build.itemsTab.slots["Charm 1"].controls.activate.changeFunc(true)
			frame()
			local calcsTab, slots = build.calcsTab, build.itemsTab.slots
			local before = snapshot()
			local during
			calcsTab.GetMiscCalculator = function()
				return function()
					during = { slots["Charm 1"].active, slots["Flask 1"].active }
					error("the calculation broke")
				end, calcsTab.mainOutput
			end
			finally(function()
				calcsTab.GetMiscCalculator = nil
			end)
			local message = fails("simulate", { toggle = { "Charm 1", "Flask 1" } })
			assert.is_truthy(message:find("the calculation broke", 1, true), message)
			assert.are.same({ false, true }, during)
			assert.are.same(before, snapshot())
		end)

		it("does not hold the old belt's room against a charm when the belt changes in the same call", function()
			equip(BELT, "Belt")
			equip("New Item\nRuby Charm", "Charm 1")
			equip("New Item\nSapphire Charm", "Charm 2")
			build.itemsTab.slots["Charm 1"].controls.activate.changeFunc(true)
			frame()
			local belt = BELT:gsub("Hypnotic", "Another")
			assert.is_nil(ok("simulate", { equip = { text = belt, slot = "Belt" }, toggle = { "Charm 2" } }).notes)
		end)

		it("refuses to turn on a flask or charm the same call takes out", function()
			equip(BELT, "Belt")
			equip("New Item\nRuby Charm", "Charm 1")
			local message = fails("simulate", { unequip = "Charm 1", toggle = { "Charm 1" } })
			assert.is_truthy(message:find("no item in Charm 1", 1, true), message)
		end)

		it("says so too for a weapon taken out of that weapon set, and a jewel put in one of its weapons", function()
			build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
			local group = build.skillsTab.socketGroupList[1]
			group.set1, group.set2 = true, false
			build.mainSocketGroup = 1
			build.itemsTab.activeItemSet.weaponSet = 2
			frame()
			equip("New Item\nCrude Bow\nSockets: J", "Weapon 1 Swap")
			local result = ok("simulate", { unequip = "Weapon 1 Swap" })
			assert.is_true(anyLine(result.notes, "calculates with weapon set 1"))
			result = ok("simulate", { equip = { text = "Rarity: NORMAL\nEmerald", slot = "Weapon 1 Swap Jewel Socket 1" } })
			assert.is_true(anyLine(result.notes, "so Weapon 1 Swap Jewel Socket 1 changes nothing there"))
		end)

		it("answers while the user has a dialog open, the dialog left open", function()
			main:OpenMessagePopup("Title", "A dialog of the user's")
			local popup = main.popups[1]
			ok("simulate", { equip = { text = HELMET, slot = "Helmet" } })
			assert.are.equals(popup, main.popups[1])
		end)
	end)

	describe("simulate, what the game would not allow", function()
		-- A level 1 character with 7 Strength, 15 Dexterity and 7 Intelligence: room for 1, 3 and 1 supports
		local function fireball(...)
			local text = "Fireball 1/0  1"
			for _, name in ipairs({ ... }) do
				text = text .. "\n" .. name .. " 1/0  1"
			end
			build.skillsTab:PasteSocketGroup(text)
			frame()
		end

		local function support(name)
			return { action = "add_gem", group = 1, name = name }
		end

		local function supportsNeed(attribute, needed, there)
			return string.format("You do not meet the %s requirement of your total %s support gems (%d needed, %d there).",
				attribute, attribute, needed, there)
		end

		local HELM = "Rarity: RARE\nTest Helm\nSoldier Greathelm\nImplicits: 0\n+20 to maximum Life"

		it("keeps what the build lacks already under alreadyBlocked, and under blocked when the change makes it worse", function()
			fireball("Fire Penetration II", "Fire Attunement")
			local result = ok("simulate", { equip = { text = RING, slot = "Ring 1" } })
			assert.is_nil(result.blocked)
			assert.are.same({ supportsNeed("Strength", 10, 7) }, result.alreadyBlocked)
			result = ok("simulate", { groups = { support("Ignite III") } })
			assert.are.same({ supportsNeed("Strength", 15, 7) }, result.blocked)
			assert.is_nil(result.alreadyBlocked)
		end)

		it("blocks supports that only fail together, and takes as many of an attribute as skills_get's supportRoom says", function()
			fireball()
			local three = { support("Elemental Focus"), support("Unleash"), support("Controlled Destruction") }
			for _, one in ipairs(three) do
				assert.is_nil(ok("simulate", { groups = { one } }).blocked)
			end
			assert.are.same({ supportsNeed("Intelligence", 15, 7) }, ok("simulate", { groups = three }).blocked)
			local room = ok("skills_get").supportRoom.dexterity
			assert.are.equals(3, room)
			local names = { "Ballistics", "Deliberation", "Amplification", "Swift Affliction II" }
			local function trying(count)
				local list = { }
				for i = 1, count do
					list[i] = support(names[i])
				end
				return ok("simulate", { groups = list })
			end
			assert.is_nil(trying(room).blocked)
			assert.are.same({ supportsNeed("Dexterity", 20, 15) }, trying(room + 1).blocked)
		end)

		it("names a support the skill has twice", function()
			fireball("Elemental Focus")
			assert.is_true(contains(ok("simulate", { groups = { support("Elemental Focus") } }).blocked,
				"Fireball has Elemental Focus twice; a skill can have it once."))
			assert.is_true(contains(ok("simulate", { groups = { support("Magnified Area I"), support("Magnified Area II") } }).blocked,
				"Fireball has two supports of one category, Magnified Area I and Magnified Area II."))
		end)

		it("counts the skill groups an anoint makes room for", function()
			local groups = { }
			for i = 1, 11 do
				groups[i] = { action = "add", gems = { { name = "Fireball", level = 1 } } }
			end
			local amulet = "Rarity: RARE\nTest Charm\nSolar Amulet\nImplicits: 1\n{enchant}Allocates Augmented Flesh\n+10 to maximum Life"
			assert.is_true(contains(ok("simulate", { groups = groups }).blocked, "11 skill gem groups; the character can have 9."))
			local anointed = ok("simulate", { groups = groups, equip = { text = amulet, slot = "Amulet" } })
			assert.is_nil(tostring(table.concat(anointed.blocked or { }, " ")):match("skill gem groups"))
			table.insert(groups, groups[1])
			assert.is_true(contains(ok("simulate", { groups = groups, equip = { text = amulet, slot = "Amulet" } }).blocked,
				"12 skill gem groups; the character can have 11."))
		end)

		it("blocks an item and a gem above the character's level, and counts what the item itself brings", function()
			local result = ok("simulate", { equip = { text = HELM, slot = "Helmet" },
				groups = { { action = "add", gems = { { name = "Fireball", level = 20 } } } } })
			assert.is_true(contains(result.blocked, "Test Helm, Soldier Greathelm in Helmet needs character level 12; the character is level 1."))
			assert.is_true(contains(result.blocked, "Fireball needs character level 90 at gem level 20; the character is level 1."))
			build.characterLevelAutoMode = false
			build.characterLevel = 90
			frame()
			assert.are.same({ "You do not meet the Strength requirement of Test Helm, Soldier Greathelm (19 needed, 7 there)." },
				ok("simulate", { equip = { text = HELM, slot = "Helmet" } }).blocked)
			local strong = ok("simulate", { equip = { text = HELM .. "\n+20 to Strength", slot = "Helmet" } })
			assert.is_nil(strong.blocked)
			assert.is_nil(strong.alreadyBlocked)
		end)

		it("blocks a second jewel or rune limited to one, leaving the open build's own warnings", function()
			build.spec:AllocNode(build.spec.nodes[60735])
			build.spec:AllocNode(build.spec.nodes[7960])
			local jewel = "Rarity: UNIQUE\nTest Stone\nSapphire\nLimited to: 1\nImplicits: 0\n+5 to maximum Life"
			equip(jewel, "Jewel 60735")
			local result = ok("simulate", { equip = { text = jewel, slot = "Jewel 7960" } })
			assert.are.same({ "2 Test Stone jewels are socketed; at most 1." }, result.blocked)
			local function runed(name, base)
				return "Rarity: RARE\n" .. name .. "\n" .. base .. "\nSockets: S\nRune: Astrid's Creativity\nImplicits: 0\n+10 to maximum Life"
			end
			equip(runed("Test Helm", "Rusted Greathelm"), "Helmet")
			local warnings = copyTable(build.calcsTab.mainEnv.itemWarnings)
			result = ok("simulate", { equip = { text = runed("Test Plate", "Rusted Cuirass"), slot = "Body Armour" } })
			assert.are.same({ "2 of the limited rune Astrid's Creativity are socketed; at most 1." }, result.blocked)
			assert.are.same(warnings, build.calcsTab.mainEnv.itemWarnings)
		end)

		it("says why the game would not have the item put in, naming it", function()
			local ring = "Rarity: RARE\nTest Loop\nRuby Ring\nImplicits: 0\n+80 to maximum Life\n+100 to maximum Mana\n"
				.. "+10 to Strength\n+10 to Dexterity\n+10 to Intelligence\n+20% to Cold Resistance"
			local result = ok("simulate", { equip = { text = ring, slot = "Ring 1" } })
			assert.are.equals(2, #result.blocked)
			assert.are.equals("Test Loop, Ruby Ring in Ring 1 needs character level 8; the character is level 1.", result.blocked[1])
			assert.is_truthy(result.blocked[2]:find("Test Loop, Ruby Ring: 4 suffixes, at most 3: ", 1, true), result.blocked[2])
		end)

		it("leaves the build as it was, also after the tools that only read", function()
			fireball("Elemental Focus")
			equip(RING, "Ring 1")
			markSaved()
			local function trace()
				local skills, items = build.skillsTab, build.itemsTab
				return { build:SaveDB("code"), build.outputRevision, #skills.undo, #skills.redo, #items.undo, #items.redo, build.modFlag or false }
			end
			local before = trace()
			ok("items_get")
			ok("skills_get")
			ok("items_db_search", { slot = "Ring", search = "the" })
			ok("simulate", { equip = { text = HELM, slot = "Helmet" }, groups = { support("Unleash") } })
			local answer
			registry.tools.call(registry.tools.find("skills_rank_supports"), { group = 1, search = "fire" }, function(result)
				answer = result
			end)
			while not answer do
				registry:OnFrame()
			end
			assert.are.same(before, trace())
		end)

		it("blocks a charm the belt has no room for when it is turned on", function()
			equip(BELT, "Belt")
			equip("New Item\nRuby Charm", "Charm 1")
			equip("New Item\nSapphire Charm", "Charm 2")
			build.itemsTab.slots["Charm 1"].controls.activate.changeFunc(true)
			frame()
			assert.are.same({ "2 charms are active; the belt has room for 1." }, ok("simulate", { toggle = { "Charm 2" } }).blocked)
		end)
	end)

	describe("simulate with passives", function()
		before_each(function()
			-- A level set by hand, as real builds have: the automatic level follows the points used
			build.characterLevelAutoMode = false
			frame()
			build.spec:ResetUndo()
			markSaved()
		end)

		it("works out a notable with its path as tree_set would allocate it, leaving the tree as it was", function()
			local notable = nearest(ofType("Notable"), 3)
			local before = treeSnapshot()
			local result = ok("simulate", { allocate = { { node = notable.id } }, fields = TREE_FIELDS })
			assert.are.same(before, treeSnapshot())
			assert.is_falsy(notable.alloc)
			assert.is_nil(result.notes)
			assert.are.equals(#notable.path, #result.simulated.passives.added)
			assert.are.equals(#notable.path, result.simulated.passives.points.passives.used)
			sameAsTreeSet(result, ok("tree_set", { allocate = { { node = notable.id } } }))
		end)

		it("works out a passive in a weapon set and an attribute node with its attribute", function()
			local small = nearest(ofType("Normal"), 2)
			local attribute = nearest(isAttribute, 1)
			local request = { { node = small.id, weaponSet = 2 }, { node = attribute.id, attribute = "Dexterity" } }
			local result = ok("simulate", { allocate = request, fields = TREE_FIELDS })
			local passives = result.simulated.passives
			assert.is_true(passives.points.weaponSet2.used > 0)
			local found
			for _, entry in ipairs(passives.added) do
				if entry.id == attribute.id then
					found = entry
				end
			end
			assert.are.equals("Dexterity", found.attribute)
			assert.is_nil(build.spec.hashOverrides[attribute.id])
			sameAsTreeSet(result, ok("tree_set", { allocate = request }))
		end)

		it("works out a quest reward with its choice, and a choice changed, as tree_set would make them", function()
			local reward
			for _, node in pairs(build.spec.nodes) do
				if node.isQuestReward and node.isMultipleChoiceVariant and (not reward or node.id < reward.id) then
					reward = node
				end
			end
			build.treeTab:ModifyVariantPopup(reward)
			local choices = copyTable(main.popups[1].controls.variantSelect.list)
			main:ClosePopup()
			local request = { { node = reward.id, choice = choices[2] } }
			local before = treeSnapshot()
			local result = ok("simulate", { allocate = request, fields = TREE_FIELDS })
			assert.are.same(before, treeSnapshot())
			assert.are.equals(choices[2], result.simulated.passives.added[1].choice)
			sameAsTreeSet(result, ok("tree_set", { allocate = request }))
			frame()
			request = { { node = reward.id, choice = choices[1] } }
			result = ok("simulate", { allocate = request, fields = TREE_FIELDS })
			local done = ok("tree_set", { allocate = request })
			assert.are.same({ { id = reward.id, from = choices[2], to = choices[1] } }, result.simulated.passives.choicesChanged)
			assert.are.same(done.choicesChanged, result.simulated.passives.choicesChanged)
			sameAsTreeSet(result, done)
		end)

		it("works out a removal with the passives that depend on it", function()
			local notable = nearest(ofType("Notable"), 3)
			ok("tree_set", { allocate = { { node = notable.id } } })
			frame()
			build.spec:ResetUndo()
			-- The allocated passive the most others depend on
			local first
			for _, node in pairs(build.spec.allocNodes) do
				if node.type ~= "ClassStart" and (not first or #node.depends > #first.depends) then
					first = node
				end
			end
			local before = treeSnapshot()
			local result = ok("simulate", { remove = { first.id }, fields = TREE_FIELDS })
			assert.are.same(before, treeSnapshot())
			assert.is_true(#result.simulated.passives.removed > 1)
			sameAsTreeSet(result, ok("tree_set", { remove = { first.id } }))
		end)

		it("switches to another ascendancy of the class for the calculation only, as a click would", function()
			local deadeye = ascendancyNode("Deadeye")
			local before = treeSnapshot()
			local result = ok("simulate", { allocate = { { node = deadeye.id } }, fields = TREE_FIELDS })
			assert.are.same(before, treeSnapshot())
			assert.are.equals("Deadeye", result.simulated.passives.ascendancySwitched)
			assert.are.equals(0, build.spec.curAscendClassId)
			assert.is_true(result.simulated.passives.points.ascendancy.used > 0)
			sameAsTreeSet(result, ok("tree_set", { allocate = { { node = deadeye.id } } }))
		end)

		it("works out an item and passives together", function()
			local notable = nearest(ofType("Notable"), 3)
			local result = ok("simulate", { equip = { text = HELMET, slot = "Helmet" }, allocate = { { node = notable.id } }, fields = TREE_FIELDS })
			assert.are.equals("Helmet", result.simulated.equip.slot)
			assert.are.equals(#notable.path, #result.simulated.passives.added)
			equip(HELMET, "Helmet")
			ok("tree_set", { allocate = { { node = notable.id } } })
			for _, field in ipairs(TREE_FIELDS) do
				assert.are.equals(build.calcsTab.mainOutput[field], result.values[field] and result.values[field].after, field)
			end
		end)

		it("checks a jewel against the sockets the passives allocate or take off in the same call", function()
			local socket = nearest(function(node)
				return node.type == "Socket"
			end)
			local slotName = "Jewel " .. socket.id
			local request = { allocate = { { node = socket.id } }, equip = { text = "New Item\nRuby", slot = slotName }, fields = TREE_FIELDS }
			local result = ok("simulate", request)
			assert.are.equals(slotName, result.simulated.equip.slot)
			-- Without the passives the window hides the socket
			local message = fails("simulate", { equip = { text = "New Item\nRuby", slot = slotName } })
			assert.is_truthy(message:find("not allocated", 1, true), message)
			-- A jewel in a socket taken off is left there, doing nothing, as tree_set says
			ok("tree_set", { allocate = { { node = socket.id } } })
			local ruby = equip("New Item\nRuby", slotName)
			result = ok("simulate", { remove = { socket.id }, fields = TREE_FIELDS })
			assert.are.same({ { socket = socket.id, jewel = { id = ruby.id, name = ruby.name } } }, result.simulated.passives.jewelsLeft)
			sameAsTreeSet(result, ok("tree_set", { remove = { socket.id } }))
		end)

		it("says the automatic level is kept as it is, as Path of Building's tooltips keep it", function()
			build.characterLevelAutoMode = true
			frame()
			local result = ok("simulate", { allocate = { { node = nearest(ofType("Notable"), 3).id } } })
			assert.is_true(anyLine(result.notes, "automatic"))
		end)

		it("refuses the whole call when one passive cannot be allocated, as tree_set does", function()
			local notable = nearest(ofType("Notable"), 3)
			local before = treeSnapshot()
			local message = fails("simulate", { allocate = { { node = notable.id }, { node = ascendancyNode("Blood Mage").id } } })
			assert.is_truthy(message:find("build_edit", 1, true), message)
			message = fails("simulate", { remove = { notable.id } })
			assert.is_truthy(message:find("is not allocated", 1, true), message)
			assert.are.same(before, treeSnapshot())
		end)
	end)

	describe("simulate with Configuration options", function()
		local RESIST_FIELDS = { "FireResist", "ColdResist", "LightningResist", "ChaosResist", "Life", "EnergyShield" }

		-- What a simulation must leave as it was in the Configuration tab.
		local function configSnapshot()
			local tab = build.configTab
			return {
				input = copyTable(tab.configSets[tab.activeConfigSetId].input),
				placeholder = copyTable(tab.configSets[tab.activeConfigSetId].placeholder),
				enemyLevel = tab.enemyLevel,
				bossChoice = tab.varControls.enemyIsBoss.selIndex,
				undo = #tab.undo,
				modFlag = tab.modFlag or false,
				buildFlag = build.buildFlag or false,
				fireResist = build.calcsTab.mainOutput.FireResist,
			}
		end

		before_each(function()
			frame()
			build.configTab:ResetUndo()
			markSaved()
		end)

		it("works out a list option for the calculation only, as config_set would set it", function()
			local before = configSnapshot()
			local result = ok("simulate", { config = McpProtocol.Object({ resistancePenalty = "Act 2 (-10%)" }), fields = RESIST_FIELDS })
			assert.are.same(before, configSnapshot())
			local option = result.simulated.config[1]
			assert.are.equals("resistancePenalty", option.var)
			assert.are.equals("Act 2 (-10%)", option.value)
			assert.are_not.equals(option.value, option.previous)
			assert.are_not.equals(result.values.FireResist.before, result.values.FireResist.after)
			local done = ok("config_set", { options = McpProtocol.Object({ resistancePenalty = "Act 2 (-10%)" }) })
			assert.are.same(done.statChanges, result.statChanges)
			for _, field in ipairs(RESIST_FIELDS) do
				assert.are.equals(build.calcsTab.mainOutput[field], result.values[field].after, field)
			end
		end)

		it("works out check boxes and numbers, as config_set would set them", function()
			local options = { buffOnslaught = true, enemyFireResist = 40, conditionLowLife = true }
			local before = configSnapshot()
			local result = ok("simulate", { config = McpProtocol.Object(options), fields = { "Life", "LifeUnreserved" } })
			assert.are.same(before, configSnapshot())
			assert.are.equals(3, #result.simulated.config)
			local done = ok("config_set", { options = McpProtocol.Object(options) })
			assert.are.same(done.statChanges, result.statChanges)
		end)

		it("puts back what an option makes Path of Building fill in by itself, as the enemy's level and resistances", function()
			local tab = build.configTab
			local before = configSnapshot()
			local options = McpProtocol.Object({ enemyIsBoss = "Uber", enemyLevel = 90 })
			local result = ok("simulate", { config = options })
			assert.are.same(before, configSnapshot())
			assert.are.equals(2, #result.simulated.config)
			local done = ok("config_set", { options = options })
			assert.are.same(done.statChanges, result.statChanges)
			assert.are_not.equals(before.enemyLevel, tab.enemyLevel)
		end)

		it("refuses a value the window would not take, with the reason", function()
			local before = configSnapshot()
			local message = fails("simulate", { config = McpProtocol.Object({ resistancePenalty = "Act 9", buffOnslaught = 1 }) })
			assert.is_truthy(message:find("'resistancePenalty': is not one of the choices", 1, true), message)
			assert.is_truthy(message:find("'buffOnslaught': needs true or false", 1, true), message)
			assert.are.same(before, configSnapshot())
		end)

		it("says which options already have the value, and works out the others", function()
			local message = fails("simulate", { config = McpProtocol.Object({ buffOnslaught = false }) })
			assert.is_truthy(message:find("Nothing to simulate", 1, true), message)
			assert.is_truthy(message:find("Already so, so not simulated: buffOnslaught", 1, true), message)
			local result = ok("simulate", { config = McpProtocol.Object({ buffOnslaught = false, conditionLowLife = true }) })
			assert.are.equals(1, #result.simulated.config)
			assert.is_true(anyLine(result.notes, "Already so, so not simulated: buffOnslaught"))
		end)

		it("works out an item and options together", function()
			local options = McpProtocol.Object({ resistancePenalty = "Act 2 (-10%)" })
			local result = ok("simulate", { equip = { text = HELMET, slot = "Helmet" }, config = options, fields = RESIST_FIELDS })
			equip(HELMET, "Helmet")
			ok("config_set", { options = options })
			for _, field in ipairs(RESIST_FIELDS) do
				assert.are.equals(build.calcsTab.mainOutput[field], result.values[field].after, field)
			end
		end)
	end)

	describe("simulate with skill groups and gems", function()
		-- A level 93 Blood Mage: groups 1 Comet (the main one, with 5 supports), 2 Spark, 3 Orb of Storms, 4 Frost Bomb, 5
		-- Siphon Elements, 6 Life Remnants (a passive's), 7 Mana Remnants, 8 Archmage, 9 Freezing Shards (the staff's).
		local FIELDS = { "FullDPS", "AverageDamage", "TotalDPS", "CombinedDPS", "Speed", "CritChance", "ManaCost",
			"AreaOfEffectRadius", "Life", "Mana", "SpiritUnreserved", "ReqStr", "ReqDex", "ReqInt" }

		before_each(function()
			loadBuildFromXML(GRIM_PILLARS, "Grim Pillars")
			build.AddStatComparesToTooltip = addStatComparesToTooltip
			frame()
			markSaved()
		end)

		-- Everything a trial could leave behind: the saved build, its flags and undo steps, what the Skills tab and the side
		-- bar show, what the calculation writes and the program's own caches.
		local function trace()
			local tab = build.skillsTab
			local texts, nodes, cache = { }, { }, { }
			for index, slot in ipairs(tab.gemSlots) do
				texts[index] = slot.nameSpec.buf .. "/" .. slot.level.buf .. "/" .. slot.quality.buf
			end
			for id, node in pairs(build.spec.allocNodes) do
				nodes[id] = node.finalModList and #node.finalModList or -1
			end
			for mode, entries in pairs(GlobalCache.cachedData) do
				cache[mode] = { }
				for uuid, entry in pairs(entries) do
					cache[mode][uuid] = tostring(entry)
				end
			end
			return {
				xml = build:SaveDB("x"), revision = build.outputRevision, main = build.mainSocketGroup,
				calcsGroup = build.calcsTab.input.skill_number, buildFlag = build.buildFlag or false, modFlag = build.modFlag or false,
				tabModFlag = tab.modFlag or false, undo = #tab.undo, redo = #tab.redo, shown = tostring(tab.displayGroup),
				selected = tostring(tab.controls.groupList.selIndex), texts = texts, nodes = nodes, cache = cache,
				counts = copyTable(GlobalGemAssignments), warnings = copyTable(build.calcsTab.mainEnv.itemWarnings),
				mainEnv = tostring(build.calcsTab.mainEnv), weaponFlags = tostring(build.itemsTab.lastWeaponFlagState),
				exports = tostring(build.partyTab.buffExports), popup = tostring(main.popups[1]), popups = #main.popups,
				sideBar = { build.controls.mainSocketGroup.selIndex, build.controls.mainSkill.selIndex, #build.controls.mainSkill.list },
				skillLabel = build.controls.mainSkillLabel.label, calcsLabel = build.calcsTab.socketGroupRow.label,
				powerFlag = build.calcsTab.powerBuildFlag,
			}
		end

		-- The numbers of the build's own calculator, which a simulation's stand for.
		local function base()
			local _, output = build.calcsTab:GetMiscCalculator()
			return output
		end

		local function assertValues(result, side, output)
			for _, field in ipairs(FIELDS) do
				local number = output[field]
				if type(number) ~= "number" or number ~= number or math.abs(number) == math.huge then
					number = nil
				end
				assert.are.equals(number, result.values[field] and result.values[field][side], side .. " " .. field)
			end
		end

		local function moved(result)
			for _, value in pairs(result.values) do
				if value.before ~= value.after then
					return true
				end
			end
			return false
		end

		-- Simulate a change and check that it left nothing behind, then make it for real and compare: the numbers with the
		-- build's calculator, the groups, warnings, stat changes and main skill with what skills_set answers. measured: the
		-- skill "before" is measured by when that is not the build's main skill, chosen for real first.
		local function trial(args, measured)
			frame()
			local untouched = trace()
			args.fields = FIELDS
			local result = ok("simulate", args)
			assert.are.same(untouched, trace())
			while main.popups[1] do
				main:ClosePopup()
			end
			if measured then
				ok("skills_set", { mainSkill = measured })
				frame()
			end
			assertValues(result, "before", base())
			local done
			if args.groups then
				done = ok("skills_set", { groups = args.groups, mainSkill = not measured and args.mainSkill or nil })
				assert.are.same(done.changedGroups, result.simulated.changedGroups)
				assert.are.same(done.deletedGroups, result.simulated.deletedGroups)
				assert.are.same(done.warnings, result.simulated.warnings)
				assert.are.same(done.statChanges, result.statChanges)
			end
			if args.mainSkill then
				assert.are.same(ok("skills_get").mainSkill, result.simulated.mainSkill)
			end
			assertValues(result, "after", base())
			return result, done
		end

		for _, case in ipairs({
			{ "a support added to a skill", { action = "add_gem", group = 1, name = "Magnified Area I" } },
			{ "a support added with a quality", { action = "add_gem", group = 1, name = "Fire Attunement", quality = 13 } },
			{ "another skill gem in a gem's place, with its level and quality", { action = "edit_gem", group = 1, gem = 1, name = "Fireball", level = 17, quality = 20 } },
			{ "a support turned off", { action = "edit_gem", group = 1, gem = "Elemental Focus", enabled = false } },
			{ "a support deleted", { action = "delete_gem", group = 1, gem = "Concentrated Area" } },
		}) do
			it("works out " .. case[1] .. " as skills_set then makes it, leaving the build as it was", function()
				assert.is_true(moved(trial({ groups = { case[2] } })))
			end)
		end

		it("gives a new gem the level the Skills tab's default gives it, the character's level's too", function()
			build.characterLevel = 60
			build.skillsTab.defaultGemLevel = "characterLevel"
			local result = trial({ groups = { { action = "edit_gem", group = 1, gem = 1, name = "Fireball" },
				{ action = "add_gem", group = 1, name = "Fire Attunement" } } })
			assert.is_true(result.simulated.changedGroups[1].gems[1].level < 20)
		end)

		it("measures a group it adds by that group, its before being the build as its main skill has it", function()
			local groups = { { action = "add", label = "Trial",
				gems = { { name = "Fireball", level = 15, quality = 10 }, { name = "Magnified Area I" } } } }
			local byLabel = ok("simulate", { groups = groups, mainSkill = { group = "Trial" }, fields = FIELDS })
			local result = trial({ groups = groups, mainSkill = { group = 10 } })
			assert.are.same(result.values, byLabel.values)
			assert.are.equals("Trial", result.simulated.mainSkill.groupLabel)
			assert.is_true(anyLine(result.notes, "\"before\" is the build as it is, measured by its own main skill"))
		end)

		it("reports a minion skill's minion and skills as the side bar does", function()
			local result = trial({ groups = { { action = "add", gems = { { name = "Raging Spirits" } } } }, mainSkill = { group = 10 } })
			assert.is_truthy(result.simulated.mainSkill.minion)
			assert.is_truthy(result.simulated.mainSkill.minionSkill)
		end)

		it("works out groups edited: one turned off, one moved, renamed and counted in Full DPS", function()
			local result = trial({ groups = { { action = "edit", group = 2, groupEnabled = false },
				{ action = "edit", group = 3, moveTo = 1, label = "Moved", includeInFullDPS = true } } })
			assert.is_nil(result.values.FullDPS.before)
			assert.is_true(result.values.FullDPS.after > 0)
		end)

		for _, case in ipairs({ { "another group", 2 }, { "the main group", 1 } }) do
			it("works out " .. case[1] .. " deleted", function()
				local result = trial({ groups = { { action = "delete", group = case[2] } } })
				assert.are.equals(1, #result.simulated.deletedGroups)
			end)
		end

		it("deletes on its copy while the user is asked about deleting a group of theirs, which stays asked", function()
			local list = build.skillsTab.controls.groupList
			list.selIndex, list.selValue = 2, build.skillsTab.socketGroupList[2]
			list:OnSelDelete(2, list.selValue)
			assert.are.equals("Delete Socket Group", main.popups[1].title)
			-- A group with gems, and an empty one, which the group list deletes without asking
			trial({ groups = { { action = "delete", group = 3 }, { action = "add" }, { action = "delete", group = 9 } } })
		end)

		it("counts only the groups left against Path of Building's limit after deleting one", function()
			local spark = { action = "add", gems = { { name = "Spark" } } }
			ok("skills_set", { groups = { spark, spark, spark } })
			-- Count them as the window does once it draws the tab: 10 groups, where 9 are allowed
			build.skillsTab:SetDisplayGroup()
			assert.are.equals(10, GlobalGemAssignments.GemGroupCount)
			local result = trial({ groups = { { action = "delete", group = 2 } } })
			assert.is_nil(result.simulated.warnings)
		end)

		it("puts a Spirit skill it adds in both weapon sets, with skills_set's note", function()
			local result, done = trial({ groups = { { action = "add", weaponSets = { 1 }, gems = { { name = "Herald of Thunder" } } } } })
			assert.are.same({ 1, 2 }, result.simulated.changedGroups[1].weaponSets)
			assert.is_true(anyLine(result.notes, done.note))
		end)

		for _, case in ipairs({
			{ "another group", { group = 2 } },
			{ "another active skill", { group = 2, activeSkill = "Comet" }, add = { action = "add_gem", group = 2, name = "Comet" } },
			{ "another stat set", { statSet = "Fire-Infused" } },
			{ "another skill part", { group = 2, part = "Two" }, parts = true },
		}) do
			it("measures by " .. case[1] .. " before and after a passive, as choosing it in the side bar would", function()
				if case.add then
					ok("skills_set", { groups = { case.add } })
				end
				if case.parts then
					-- No skill in the data has two parts, which is what shows the list: give Spark two for the test
					local spark = build.data.skills.SparkPlayer
					finally(function()
						spark.parts = nil
					end)
					spark.parts = { { name = "One" }, { name = "Two" } }
				end
				local allocate = { { node = nearest(isAttribute, 1).id, attribute = "Intelligence" } }
				frame()
				local untouched = trace()
				local result = ok("simulate", { mainSkill = case[2], allocate = allocate, fields = FIELDS })
				assert.are.same(untouched, trace())
				local switched = ok("skills_set", { mainSkill = case[2] })
				assert.are.same(switched.mainSkill, result.simulated.mainSkill)
				assert.are.equals(case[2].part, result.simulated.mainSkill.part)
				assertValues(result, "before", base())
				local done = ok("tree_set", { allocate = allocate })
				assertValues(result, "after", base())
				assert.are.same(done.statChanges, result.statChanges)
				assert.is_true(result.values.Mana.after > result.values.Mana.before)
			end)
		end

		it("reads another skill's numbers with mainSkill alone, changing nothing", function()
			local result = trial({ mainSkill = { group = "Spark" } }, { group = 2 })
			assert.are.same({ }, result.statChanges)
			assert.is_nil(result.simulated.changedGroups)
		end)

		it("measures a change to a group by that group, before being the group without the change", function()
			local result = trial({ groups = { { action = "edit_gem", group = 2, gem = 1, level = 10 } }, mainSkill = { group = 2 } },
				{ group = 2 })
			assert.is_true(result.values.TotalDPS.after < result.values.TotalDPS.before)
		end)

		it("measures before by the same group as after, though the change moved it", function()
			trial({ groups = { { action = "delete", group = 2 } }, mainSkill = { group = 2 } }, { group = 3 })
		end)

		it("measures before as the group has it, and says so, for a skill the change adds", function()
			local groups = { { action = "add_gem", group = 2, name = "Comet" } }
			local result = ok("simulate", { groups = groups, mainSkill = { group = 2, activeSkill = "Comet" }, fields = FIELDS })
			assert.is_true(anyLine(result.notes, "does not offer the activeSkill asked for"))
			ok("skills_set", { mainSkill = { group = 2 } })
			assertValues(result, "before", base())
			ok("skills_set", { groups = groups })
			ok("skills_set", { mainSkill = { activeSkill = "Comet" } })
			assertValues(result, "after", base())
		end)

		it("measures before by the same skill as after, though the change moved its place in the list", function()
			ok("skills_set", { groups = { { action = "add_gem", group = 2, name = "Comet" } } })
			local groups = { { action = "delete_gem", group = 2, gem = "Spark" } }
			local result = ok("simulate", { groups = groups, mainSkill = { group = 2, activeSkill = 1 }, fields = FIELDS })
			ok("skills_set", { mainSkill = { group = 2, activeSkill = "Comet" } })
			assertValues(result, "before", base())
			ok("skills_set", { groups = groups })
			assertValues(result, "after", base())
		end)

		it("says which weapon set it calculates in by the skill it measures by, not the main skill", function()
			local wand = "New Item\nAttuned Wand\n100% increased Spell Damage"
			local function measured()
				return ok("simulate", { mainSkill = { group = 2 }, equip = { text = wand, slot = "Weapon 1 Swap" }, fields = FIELDS })
			end
			local function weaponSets(comet, spark)
				ok("skills_set", { groups = { { action = "edit", group = 1, weaponSets = { comet } }, { action = "edit", group = 2, weaponSets = { spark } } } })
				frame()
			end
			ok("items_set", { weaponSet = 2 })
			-- Comet, the main skill, in weapon set 2, the slot's; Spark, measured by, is not
			weaponSets(2, 1)
			assert.is_true(anyLine(measured().notes, "weapon set 1, the measured skill's, so Weapon 1 Swap changes nothing there"))
			-- The other way round the item counts for Spark, and there is nothing to say
			weaponSets(1, 2)
			local result = measured()
			assert.is_false(anyLine(result.notes, "weapon set"))
			ok("skills_set", { mainSkill = { group = 2 } })
			assertValues(result, "before", base())
			equip(wand, "Weapon 1 Swap")
			assertValues(result, "after", base())
			assert.are_not.equals(result.values.TotalDPS.before, result.values.TotalDPS.after)
		end)

		it("works out gems with an item, a passive and an option, as making all of them does", function()
			local request = {
				groups = { { action = "add_gem", group = 1, name = "Magnified Area I" } },
				-- The main skill's group, so "before" is calculated apart, on a stand-in without the gem
				mainSkill = { group = 1 },
				equip = { text = HELMET, slot = "Helmet" },
				allocate = { { node = nearest(isAttribute, 1).id, attribute = "Intelligence" } },
				config = McpProtocol.Object({ buffOnslaught = true }),
				fields = FIELDS,
			}
			frame()
			local untouched = trace()
			local before = base()
			local result = ok("simulate", request)
			assert.are.same(untouched, trace())
			assertValues(result, "before", before)
			ok("skills_set", { groups = request.groups })
			equip(HELMET, "Helmet")
			ok("tree_set", { allocate = request.allocate })
			ok("config_set", { options = request.config })
			assertValues(result, "after", base())
		end)

		it("refuses what skills_set would, in its words, before working anything out", function()
			local full, quick = spy.on(build.calcsTab.calcs, "buildOutput"), spy.on(build.calcsTab.calcs, "getMiscCalculator")
			finally(function()
				full:revert()
				quick:revert()
			end)
			for _, args in ipairs({
				{ groups = { { action = "add_gem", group = 1, name = "Nonsense Gem" } } },
				{ groups = { { action = "edit", group = 12, label = "X" } } },
				{ groups = { { action = "edit_gem", group = 9, gem = 1, level = 5 } } },
				{ mainSkill = { group = "Nonsense" } },
			}) do
				assert.are.equals(fails("skills_set", args), fails("simulate", args))
			end
			assert.spy(full).was_not_called()
			assert.spy(quick).was_not_called()
			-- The lists a stat set comes from are filled by a calculation; skills_set recalculates the build as it refuses
			local untouched = trace()
			local args = { mainSkill = { statSet = "Nonsense" } }
			local message = fails("simulate", args)
			assert.are.same(untouched, trace())
			assert.are.equals(fails("skills_set", args), message)
		end)

		it("warns of more than 5 supports in its answer, leaving the build's own warnings", function()
			local before = copyTable(build.calcsTab.mainEnv.itemWarnings)
			local result = ok("simulate", { groups = { { action = "add_gem", group = 1, name = "Magnified Area I" } } })
			assert.are.same({ "Comet" }, result.simulated.warnings.tooManySupports)
			assert.are.same(before, build.calcsTab.mainEnv.itemWarnings)
		end)

		it("says when no group changed is the main skill or counted in Full DPS, unless it measures by one", function()
			local NOTE = "None of the groups changed is the main skill or counted in Full DPS"
			local function noted(args)
				return anyLine(ok("simulate", args).notes, NOTE)
			end
			local aside = { { action = "add_gem", group = 3, name = "Magnified Area I" } }
			assert.is_true(noted({ groups = aside }))
			assert.is_false(noted({ groups = aside, mainSkill = { group = 3 } }))
			assert.is_false(noted({ groups = { { action = "add_gem", group = 1, name = "Magnified Area I" } } }))
			assert.is_false(noted({ groups = { { action = "delete", group = 1 } } }))
			assert.is_false(noted({ groups = { { action = "edit", group = 3, includeInFullDPS = true } } }))
			ok("skills_set", { groups = { { action = "edit", group = 3, includeInFullDPS = true } } })
			assert.is_false(noted({ groups = { { action = "edit", group = 3, includeInFullDPS = false } } }))
		end)

		it("leaves nothing behind, a half typed gem name included, also when the calculation fails", function()
			build.partyTab.enableExportBuffs = true
			frame()
			local tab = build.skillsTab
			tab.controls.groupList.selIndex = 1
			tab:SetDisplayGroup(tab.socketGroupList[1])
			tab.gemSlots[7].nameSpec:SetText("Magni")
			local untouched = trace()
			ok("simulate", { groups = { { action = "add_gem", group = 1, name = "Magnified Area I" }, { action = "delete", group = 2 } } })
			assert.are.same(untouched, trace())
			ok("simulate", { mainSkill = { group = 1, statSet = "Fire-Infused" }, fields = FIELDS })
			assert.are.same(untouched, trace())
			local broken = stub(build.calcsTab.calcs, "getMiscCalculator", function()
				error("no calculator today")
			end)
			finally(function()
				broken:revert()
			end)
			local message = fails("simulate", { groups = { { action = "add_gem", group = 1, name = "Magnified Area I" } } })
			assert.is_truthy(message:find("no calculator today", 1, true), message)
			assert.are.same(untouched, trace())
		end)

		it("works out other changes without a copy of the Skills tab, and names both arguments when given none", function()
			local made = spy.on(common.classes.SkillsTab, "SkillsTab")
			finally(function()
				made:revert()
			end)
			ok("simulate", { equip = { text = HELMET, slot = "Helmet" }, config = McpProtocol.Object({ buffOnslaught = true }) })
			local message = fails("simulate", { groups = McpProtocol.Array({ }), mainSkill = McpProtocol.Object({ }) })
			assert.is_truthy(message:find("'groups' or 'mainSkill'", 1, true), message)
			assert.spy(made).was_not_called()
			ok("simulate", { mainSkill = { group = 2 } })
			assert.spy(made).was_called()
		end)
	end)

	describe("items_compare", function()
		-- What the goals are made of
		local FIELDS = { "CombinedDPS", "TotalEHP", "Life", "Mana", "Evasion", "Str", "Dex", "Int", "ReqStr", "ReqDex", "ReqInt",
			"SpiritUnreserved", "ManaUnreserved", "LifeUnreserved", "FireResist", "ColdResist", "LightningResist", "EffectiveMovementSpeedMod" }

		before_each(function()
			loadBuildFromXML(GRIM_PILLARS, "Grim Pillars")
			build.AddStatComparesToTooltip = addStatComparesToTooltip
			frame()
			markSaved()
		end)

		-- Items to compare: twenty rare rings of the trade site, as text
		local function listedRings()
			local rings = { }
			for index, listing in ipairs(dkjson.decode(readFixture("McpTrade - ring listings.json")).result) do
				local item = listing.item
				-- One is not identified, and has no name
				local lines = { "Rarity: " .. item.rarity, item.name ~= "" and item.name or "Unidentified", item.typeLine,
					"Item Level: " .. item.ilvl, "Implicits: " .. #(item.implicitMods or { }) }
				for _, name in ipairs({ "implicitMods", "explicitMods", "craftedMods", "desecratedMods", "fracturedMods" }) do
					for _, mod in ipairs(item[name] or { }) do
						table.insert(lines, (mod.description:gsub("%[([^%]|]+)|([^%]]+)%]", "%2"):gsub("%[([^%]]+)%]", "%1")))
					end
				end
				rings[index] = { text = table.concat(lines, "\n") }
			end
			return rings
		end

		-- A rare ring written by hand in Path of Building's form
		local function ring(name, ...)
			return { text = "Rarity: RARE\n" .. name .. "\nRuby Ring\nItem Level: 80\nImplicits: 0\n" .. table.concat({ ... }, "\n") }
		end

		-- items_compare's answer, frame by frame: eachFrame(n) runs before the nth. Returns the result, or nil and why, and
		-- how many frames it took.
		local function compared(args, eachFrame)
			local def = registry.tools.find("items_compare")
			assert.is_truthy(def, "no tool items_compare")
			assert.is_nil(McpProtocol.ValidateArguments(def.inputSchema, args))
			local answer
			registry.tools.call(def, args, function(result, message)
				assert.is_nil(answer, "answered twice")
				answer = { result = result, message = message }
			end)
			local frames = 0
			while not answer and frames < 5000 do
				frames = frames + 1
				if eachFrame then
					eachFrame(frames)
				end
				registry:OnFrame()
			end
			assert.is_truthy(answer, "no answer")
			return answer.result, answer.message, frames
		end

		local function compare(args)
			local result, message = compared(args)
			assert.is_truthy(result, tostring(message))
			return result
		end

		-- What it should say of an item in a slot: what simulate says of it alone, and what that gains on the goals. Also
		-- the numbers of the build as it is.
		local function alone(item, slot, weights)
			local equip = copyTable(item)
			equip.slot = slot
			local result = ok("simulate", { equip = equip, fields = FIELDS })
			local now, new = { }, { }
			for field, value in pairs(result.values) do
				now[field], new[field] = value.before, value.after
			end
			local goals = registry.T.Goals(registry.T.StatWeights(build.itemsTab.tradeQuery, weights), now)
			local entry = result.simulated.equip
			entry.gain, entry.stats, entry.lost = round(100 * (goals.score(new) - goals.score(now)), 1), goals.stats(new), goals.lost(new)
			entry.statChanges, entry.blocked, entry.notes, entry.values = result.statChanges, result.blocked, result.notes, new
			return entry, now
		end

		-- Whether an entry comes before another: what the game allows first, then what gains more
		local function ahead(a, b)
			if (a.blocked == nil) ~= (b.blocked == nil) then
				return a.blocked == nil
			end
			return a.gain > b.gain
		end

		-- What it should say of an item without a slot: the best of these, the first of those that are as good
		local function inBestSlot(item, slots, weights)
			local best
			for _, slot in ipairs(slots) do
				local entry = alone(item, slot, weights)
				if not best or ahead(entry, best) then
					best = entry
				end
			end
			return best
		end

		-- The places in the list given, in the order of the answer
		local function places(entries)
			local list = { }
			for _, entry in ipairs(entries) do
				table.insert(list, entry.index)
			end
			return list
		end

		-- A clock that moves on by so many milliseconds at every reading
		local function clock(step)
			local now = 0
			_G.GetTime = function()
				now = now + step
				return now
			end
		end
		local realGetTime = _G.GetTime
		after_each(function()
			_G.GetTime = realGetTime
		end)

		it("lists the trade site's rings best first, each in the better slot, with simulate's numbers for it alone", function()
			local rings, slots = listedRings(), { }
			assert.are.equals(20, #rings)
			-- With the build's own goals the weaker ring worn, the first, always goes; for Evasion alone not always
			for _, weights in ipairs({ false, { { stat = "Evasion", weight = 1 } } }) do
				weights = weights or nil
				local result, seen = compare({ items = rings, fields = FIELDS, weights = weights }), { }
				assert.is_nil(result.skipped)
				for position, entry in ipairs(result.items) do
					local expected = inBestSlot(rings[entry.index], { "Ring 1", "Ring 2" }, weights)
					expected.index = entry.index
					assert.are.same(expected, entry)
					assert.is_false(position > 1 and ahead(entry, result.items[position - 1]))
					slots[entry.slot], seen[entry.index] = true, true
				end
				assert.are.same({ 20, 20 }, { #result.items, #seen })
				local _, now = alone(rings[1], "Ring 1")
				assert.are.same(now, result.current)
				assert.is_truthy(result.note:find("gain adds up each goal's change in percent times its weight", 1, true))
			end
			assert.are.same({ ["Ring 1"] = true, ["Ring 2"] = true }, slots)
		end)

		it("takes a slot for all items and for one, and every item 'equip' takes", function()
			local spare = equip(RING)
			local items = {
				listedRings()[1],
				{ item = spare.id, slot = "Ring 2" },
				{ unique = "Blackheart" },
				{ rare = "Mana Ring, Lazuli Ring" },
				ring("By Hand", "+80 to maximum Life"),
			}
			local result = compare({ items = items, slot = "Ring 1", fields = FIELDS })
			assert.are.equals(#items, #result.items)
			for _, entry in ipairs(result.items) do
				local expected = alone(items[entry.index], items[entry.index].slot or "Ring 1")
				expected.index = entry.index
				assert.are.same(expected, entry)
			end
		end)

		it("ranks by the weights given, else by the build's saved ones, else by damage and Effective Hit Pool", function()
			local life, mana = ring("Life Loop", "+100 to maximum Life"), ring("Mana Loop", "+150 to maximum Mana")
			local function ranked(weights)
				local result = compare({ items = { life, mana }, slot = "Ring 1", weights = weights })
				return places(result.items), result.goals
			end
			local order, goals = ranked({ { stat = "Life", weight = 1 } })
			assert.are.same({ 1, 2 }, order)
			assert.are.same({ { stat = "Life", label = "Life", weight = 1, value = build.calcsTab.mainOutput.Life } }, goals)
			assert.are.same({ 2, 1 }, (ranked({ { stat = "Mana", weight = 1 } })))
			build.itemsTab.tradeQuery.statSortSelectionList = { { label = "Mana", stat = "Mana", weightMult = 0.7 } }
			order, goals = ranked()
			assert.are.same({ 2, 1 }, order)
			assert.are.equals(0.7, goals[1].weight)
			build.itemsTab.tradeQuery.statSortSelectionList = nil
			order, goals = ranked()
			assert.are.same({ "CombinedDPS", "TotalEHP" }, { goals[1].stat, goals[2].stat })
		end)

		it("leaves out what it cannot read or put anywhere, saying why, and compares the others", function()
			local rings = listedRings()
			local unreadable = { text = "A ring the user describes" }
			local quiver = { text = "Rarity: RARE\nTest Flight\nBroadhead Quiver\nImplicits: 0\n+30 to maximum Life" }
			local result = compare({ items = { rings[1], unreadable, rings[2], quiver, { text = RING, slot = "Helmet" } } })
			assert.are.equals(2, #result.items)
			assert.are.same({ 2, 4, 5 }, places(result.skipped))
			local reasons = { "Path of Building does not recognise this item's base type.", "'Test Flight, Broadhead Quiver' goes in no slot",
				"'Gale Loop, Ruby Ring' does not go in Helmet. It goes in: Ring 1, Ring 2." }
			for position, reason in ipairs(reasons) do
				assert.are.equals(1, (result.skipped[position].why:find(reason, 1, true)), result.skipped[position].why)
			end
			local none, message = compared({ items = { unreadable, quiver } })
			assert.is_nil(none)
			for position, reason in ipairs({ "1: " .. reasons[1], "2: " .. reasons[2] }) do
				assert.is_truthy(message:find(reason, 1, true), message)
			end
		end)

		it("puts what the game would not allow last, whatever it gains, and says why", function()
			local items = {
				ring("Too Many", "+100 to maximum Life", "+40% to Fire Resistance", "+40% to Cold Resistance", "+40% to Lightning Resistance", "+30 to Strength"),
				ring("Too Early", "+190 to maximum Life"),
				ring("Just Right", "+10 to maximum Life"),
			}
			items[2].text = items[2].text:gsub("Item Level", "LevelReq: 95\nItem Level")
			local result = compare({ items = items, slot = "Ring 1", weights = { { stat = "Life", weight = 1 } } })
			assert.are.same({ 3, 1, 2 }, places(result.items))
			local right, many, early = unpack(result.items)
			assert.is_nil(right.blocked)
			assert.is_true(many.gain > early.gain and early.gain > right.gain)
			assert.are.same({ "Too Early, Ruby Ring in Ring 1 needs character level 95; the character is level 93." }, early.blocked)
			assert.are.equals(1, (many.blocked[1]:find("Too Many, Ruby Ring: 4 suffixes, at most 3: ", 1, true)))
		end)

		it("tries a jewel in every allocated socket", function()
			local calculator, tried = build.calcsTab.GetMiscCalculator, { }
			build.calcsTab.GetMiscCalculator = function(...)
				local calcFunc, base = calculator(...)
				return function(override, ...)
					table.insert(tried, override.repSlotName)
					return calcFunc(override, ...)
				end, base
			end
			local jewel = { text = "Rarity: RARE\nTest Eye\nSapphire\nImplicits: 0\n15% increased Cold Damage" }
			local result = compare({ items = { jewel }, fields = FIELDS })
			build.calcsTab.GetMiscCalculator = nil
			local sockets = { "Jewel 7960", "Jewel 21984", "Jewel 26196", "Jewel 32763", "Jewel 61419", "Jewel 61834" }
			assert.are.same(sockets, tried)
			local expected = inBestSlot(jewel, sockets)
			expected.index = 1
			assert.are.same(expected, result.items[1])
			assert.are_not.equals(sockets[1], expected.slot)
		end)

		it("takes a slot the game allows an item in before one where it gains more", function()
			-- Ring 1 holds the Strength the build needs: another ring there gains more life and leaves a requirement unmet
			equip(ring("Strong Loop", "+10 to Strength").text, "Ring 1")
			equip(ring("Long Loop", "900% increased maximum Life", "-58 to Strength").text, "Ring 2")
			local longer, weights = ring("Longer Loop", "1000% increased maximum Life"), { { stat = "Life", weight = 1 } }
			local entry = compare({ items = { longer }, weights = weights }).items[1]
			assert.are.equals("Ring 2", entry.slot)
			assert.is_nil(entry.blocked)
			local instead = alone(longer, "Ring 1", weights)
			assert.is_true(instead.gain > entry.gain)
			assert.is_true(anyLine(instead.blocked, "Strength requirement"))
		end)

		it("measures an item the build wears where it is, not worn twice", function()
			-- A good ring beside a weak one: a second copy of it in the other slot would gain
			equip(ring("Good Loop", "+100 to maximum Life").text, "Ring 1")
			equip(ring("Poor Loop", "+1 to maximum Life").text, "Ring 2")
			local worn = build.itemsTab.items[build.itemsTab.slots["Ring 1"].selItemId]
			local weights = { { stat = "Life", weight = 1 } }
			assert.is_true(alone({ item = worn.id }, "Ring 2", weights).gain > 0)
			local entry = compare({ items = { { item = worn.id }, ring("Weak Loop", "+10 to maximum Life") }, weights = weights }).items[2]
			assert.are.same({ index = 1, slot = "Ring 1", id = worn.id, name = worn.name, gain = 0, stats = { Life = 0 },
				statChanges = { }, notes = { "'" .. worn.name .. "' is already in Ring 1, so equipping it changes nothing." } }, entry)
		end)

		it("tries no slot of a weapon set Path of Building does not calculate with", function()
			-- The main skill in Weapon Set I only, the window showing Weapon Set II
			local group = build.skillsTab.socketGroupList[build.mainSocketGroup]
			group.set1, group.set2 = true, false
			build.itemsTab.activeItemSet.weaponSet = 2
			frame()
			assert.are.equals(1, build.calcsTab.mainEnv.weaponSet)
			local none, message = compared({ items = { { text = "New Item\nCrude Bow" } } })
			assert.is_nil(none)
			assert.is_truthy(message:find("Path of Building calculates with weapon set 1", 1, true), message)
		end)

		it("refuses a slot the build does not have, and names the fields nothing has", function()
			local none, message = compared({ items = listedRings(), slot = "Rign 1" })
			assert.is_nil(none)
			assert.are.equals(1, (message:find("slot: no slot is 'Rign 1'.", 1, true)), message)
			assert.are.same({ "NoSuchField" }, compare({ items = { listedRings()[1] }, fields = { "Life", "NoSuchField" } }).missing)
		end)

		it("works a little every frame, says the same as at once, and leaves the build as it was", function()
			-- A limited rune: a second one is a warning of the open build when a trial leaves it there
			local function runed(name, base)
				return "Rarity: RARE\n" .. name .. "\n" .. base .. "\nSockets: S\nRune: Astrid's Creativity\nImplicits: 0\n+10 to maximum Life"
			end
			equip(runed("Test Helm", "Rusted Greathelm"), "Helmet")
			markSaved()
			local rings = listedRings()
			local args = { items = { rings[1], rings[2], { text = runed("Test Plate", "Rusted Cuirass"), copyAugments = false } }, fields = FIELDS }
			local function trace()
				local tab = build.itemsTab
				return { build:SaveDB("code"), build.outputRevision, #tab.undo, #tab.redo, tab.modFlag, build.modFlag, build.buildFlag or false,
					copyTable(build.calcsTab.mainEnv.itemWarnings), tostring(tab.displayItem) }
			end
			local before = trace()
			clock(0)
			local atOnce, _, frames = compared(args)
			assert.are.equals(1, frames)
			assert.are.same({ "2 of the limited rune Astrid's Creativity are socketed; at most 1." }, atOnce.items[3].blocked)
			clock(60)
			local slowly, _, many = compared(args)
			assert.are.equals(6, many)
			assert.are.same(atOnce, slowly)
			assert.are.same(before, trace())
		end)

		it("stops when the build changes", function()
			clock(60)
			local none, message, frames = compared({ items = listedRings() }, function(count)
				if count == 3 then
					build.buildFlag = true
				end
			end)
			assert.is_nil(none)
			assert.are.equals(3, frames)
			assert.are.equals("The build changed while the items were compared; run it again.", message)
		end)
	end)

	describe("calcs_breakdown", function()
		-- The "...Calcs" choices an object holds, as the build saves them (not the skill lists shown).
		local function calcsFields(object)
			local fields = { }
			for key, value in pairs(object) do
				if type(key) == "string" and key:match("Calcs$") and key ~= "displaySkillListCalcs" then
					fields[key] = type(value) == "table" and copyTable(value) or value
				end
			end
			return fields
		end

		-- The Calcs tab's selection and the choices on the skill groups and gems, as saved with the build, and
		-- the tab's numbers.
		local function calcsSnapshot()
			local groups = { }
			for i, group in ipairs(build.skillsTab.socketGroupList) do
				local gems = { }
				for j, gem in ipairs(group.gemList) do
					gems[j] = calcsFields(gem)
				end
				groups[i] = { group = calcsFields(group), gems = gems }
			end
			return {
				input = copyTable(build.calcsTab.input),
				groups = groups,
				life = build.calcsTab.calcsOutput.Life,
				modFlag = build.modFlag or false,
				buildFlag = build.buildFlag or false,
			}
		end

		-- A cell by its output name among a result's cells.
		local function cellFor(cells, output)
			for _, cell in ipairs(cells) do
				if cell.output == output then
					return cell
				end
			end
		end

		-- A number as the tab writes it (thousands separators).
		local function number(text)
			return tonumber((tostring(text):gsub(",", "")))
		end

		-- The values the Calcs tab shows now, as listed without choosing a view.
		local function shownValues(filter)
			local values = { }
			for _, cell in ipairs(ok("calcs_breakdown", { filter = filter, limit = 200 }).cells) do
				values[cell.id] = cell.value
			end
			return values
		end

		local function valuesOf(cells)
			local values = { }
			for _, cell in ipairs(cells) do
				values[cell.id] = cell.value
			end
			return values
		end

		before_each(function()
			build.skillsTab:PasteSocketGroup("Fireball 20/0  1")
			equip(HELMET, "Helmet")
			frame()
			markSaved()
		end)

		it("lists the cells the tab shows, with the value it shows, in pages", function()
			local before = calcsSnapshot()
			local result = ok("calcs_breakdown", { filter = "life" })
			assert.are.same(before, calcsSnapshot())
			local life = cellFor(result.cells, "Life")
			assert.is_truthy(life, "no Life cell")
			assert.are.equals("Life", life.section)
			assert.is_true(life.hasBreakdown)
			assert.are.equals(math.floor(build.calcsTab.calcsOutput.Life + 0.5), number(life.value))
			assert.is_true(contains(result.sections, "Life"))
			assert.are.equals("EFFECTIVE", result.view.mode)
			assert.are.equals("player", result.view.actor)
			assert.are.equals("Fireball", result.view.activeSkill)
			-- A subsection's title shows a value too: Life's unreserved and total
			local title = result.cells[1]
			assert.are.equals("Life/1/title", title.id)
			assert.is_nil(title.row)
			assert.is_truthy(title.value:find(tostring(math.floor(build.calcsTab.calcsOutput.Life + 0.5)), 1, true), title.value)

			local all = ok("calcs_breakdown", { })
			assert.are.equals(50, #all.cells)
			assert.are.equals(50, all.page.next_offset)
			local nextPage = ok("calcs_breakdown", { offset = 50 })
			assert.are_not.equals(all.cells[1].id, nextPage.cells[1].id)
		end)

		it("narrows the cells to a section, and lists the hidden ones on request, without a value", function()
			local result = ok("calcs_breakdown", { section = "resist", limit = 200 })
			assert.is_true(#result.cells > 0)
			for _, cell in ipairs(result.cells) do
				assert.are.equals("Resist", cell.section)
			end
			local shown = ok("calcs_breakdown", { limit = 200 }).page.total
			local hidden, offset, total = 0, 0, nil
			repeat
				local everything = ok("calcs_breakdown", { includeHidden = true, limit = 200, offset = offset })
				total = everything.page.total
				for _, cell in ipairs(everything.cells) do
					if cell.shown == false then
						hidden = hidden + 1
						assert.is_nil(cell.value)
					end
				end
				offset = everything.page.next_offset
			until not offset
			assert.are.equals(total - shown, hidden)
			assert.is_true(hidden > 0)
		end)

		it("shows another calculation mode for the call, as choosing it in the tab would, putting the tab's back", function()
			local before = calcsSnapshot()
			local result = ok("calcs_breakdown", { mode = "UNBUFFED", limit = 200 })
			assert.are.equals("UNBUFFED", result.view.mode)
			assert.are.same(before, calcsSnapshot())
			-- Chosen in the tab for real, it shows the same
			local control = build.calcsTab.sectionList[1].controls.mode
			control:SelByValue("UNBUFFED", "buffMode")
			control.selFunc(control.selIndex, control.list[control.selIndex])
			frame()
			assert.are.same(shownValues(nil), valuesOf(result.cells))
		end)

		it("shows another skill group and its stat set for the call, as the tab's dropdowns would", function()
			build.skillsTab:PasteSocketGroup("Raise Zombie 20/0  1")
			frame()
			local before = calcsSnapshot()
			local result = ok("calcs_breakdown", { group = 2, limit = 200 })
			assert.are.equals(2, result.view.group)
			assert.are.same({ "Fireball", "Raise Zombie" }, result.view.groups)
			-- Calculating the zombies fills in their choices; the build keeps the ones it had
			assert.are.same(before, calcsSnapshot())
			assert.is_true(result.view.hasMinion)
			local minion = ok("calcs_breakdown", { group = 2, minion = true, limit = 200 })
			assert.are.equals("minion", minion.view.actor)
			-- Chosen in the tab for real, it shows the same
			local controls = build.calcsTab.sectionList[1].controls
			build.calcsTab.sectionList[1]:updateFunc()
			controls.mainSocketGroup.selFunc(2, controls.mainSocketGroup.list[2])
			frame()
			assert.are.same(shownValues(nil), valuesOf(result.cells))
			build.calcsTab.input.showMinion = true
			frame()
			assert.are.same(shownValues(nil), valuesOf(minion.cells))
		end)

		it("shows another stat set of the skill, as the Stat Set list would", function()
			local fireball = ok("calcs_breakdown", { limit = 1 }).view
			assert.are.same({ "Projectile", "Explosion", "Firebolts" }, fireball.statSets)
			assert.are.equals("Projectile", fireball.statSet)
			local before = calcsSnapshot()
			local result = ok("calcs_breakdown", { statSet = "explosion", limit = 200 })
			assert.are.equals("Explosion", result.view.statSet)
			assert.are.same(before, calcsSnapshot())
			-- Chosen in the tab for real, it shows the same
			local controls = build.calcsTab.sectionList[1].controls
			build.calcsTab.sectionList[1]:updateFunc()
			controls.statSet.selFunc(2, controls.statSet.list[2])
			frame()
			assert.are.same(shownValues(nil), valuesOf(result.cells))
		end)

		it("leaves the breakdown the user pinned in the tab as it is", function()
			local tab = build.calcsTab
			local life
			for _, section in ipairs(tab.sectionList) do
				if section.id == "Life" then
					life = section.subSection[1].data[1][1]
				end
			end
			tab:SetDisplayStat(life, true)
			build.skillsTab:PasteSocketGroup("Raise Zombie 20/0  1")
			frame()
			ok("calcs_breakdown", { group = 2, mode = "UNBUFFED" })
			assert.are.equals(life, tab.displayData)
			assert.is_true(tab.displayPinned)
			assert.is_true(#tab.controls.breakdown.sectionList > 0)
		end)

		-- The first row of a breakdown's tables in which some value holds text, and its table.
		local function rowWith(breakdown, text)
			for _, section in ipairs(breakdown) do
				for _, row in ipairs(section.rows or { }) do
					for _, value in ipairs(row) do
						if value:find(text, 1, true) then
							return row, section
						end
					end
				end
			end
		end

		it("breaks a cell down as hovering it does: the lines, and the modifiers with their source", function()
			-- Increased Life, so the Life total has a formula to show
			ok("config_set", { modifiers = { { action = "add", text = "10% increased maximum Life" } } })
			local tab = build.calcsTab
			local before = calcsSnapshot()
			local pinned = #(tab.controls.breakdown.sectionList or { })
			-- The Life total: its formula's lines
			local total = ok("calcs_breakdown", { stat = "Life" })
			assert.are.same(before, calcsSnapshot())
			assert.are.equals(pinned, #(tab.controls.breakdown.sectionList or { }))
			assert.are.equals("Total", total.cell.row)
			assert.are.equals("lines", total.breakdown[1].type)
			assert.is_truthy(total.breakdown[1].lines[#total.breakdown[1].lines]:find(total.cell.value, 1, true))
			-- Its base: the modifiers, with their source
			local result = ok("calcs_breakdown", { stat = "Life Total Base" })
			assert.are.equals("Total Base", result.cell.row)
			local row, section = rowWith(result.breakdown, "Onslaught Glance")
			assert.is_truthy(row, "no row for the helmet")
			assert.is_true(contains(section.columns, "Source Name"))
			assert.is_true(contains(row, "37"))
			-- By id, the same cell
			assert.are.equals(result.cell.id, ok("calcs_breakdown", { stat = result.cell.id }).cell.id)
		end)

		it("breaks a cell down into its lines, then its modifiers, as hovering it shows them", function()
			local result = ok("calcs_breakdown", { stat = "Lightning Resist" })
			assert.are.equals("Resist", result.cell.section)
			assert.are.equals("lines", result.breakdown[1].type)
			local row = rowWith(result.breakdown, "Onslaught Glance")
			assert.is_truthy(row, "no row for the helmet's resistance")
			assert.are.equals("+23 base", row[1])
			-- A subsection's title, by its name; an output name means the row that shows it
			assert.are.equals("Resist/1/title", ok("calcs_breakdown", { stat = "resists" }).cell.id)
			assert.are.equals("Total", ok("calcs_breakdown", { stat = "energy shield" }).cell.row)
		end)

		it("leaves the order of a slots table pinned in the tab as it is", function()
			local tab = build.calcsTab
			local armours
			for _, section in ipairs(tab.sectionList) do
				if section.id == "EnergyShield" then
					for _, rowData in ipairs(section.subSection[1].data) do
						if rowData.label == "Total" then
							armours = rowData[1]
						end
					end
				end
			end
			equip(BELT, "Belt")
			equip("Rarity: NORMAL\nVile Robe", "Body Armour")
			tab:SetDisplayStat(armours, true)
			local slots = tab.calcsEnv.player.breakdown.EnergyShield.slots
			assert.is_true(#slots > 1)
			-- An order and labels the breakdown pane would not leave: the smallest base first, marked rows
			table.sort(slots, function(a, b)
				return a.base < b.base
			end)
			local order = { }
			for i, row in ipairs(slots) do
				row.sourceLabel = "pinned " .. i
				order[i] = { row, row.sourceLabel }
			end
			ok("calcs_breakdown", { stat = "EnergyShield" })
			for i, row in ipairs(slots) do
				assert.are.equals(order[i][1], row)
				assert.are.equals(order[i][2], row.sourceLabel)
			end
		end)

		it("breaks a total down by the items it comes from", function()
			local message = fails("calcs_breakdown", { stat = "Base from Armours" })
			assert.is_truthy(message:find("EnergyShield/1/1/1", 1, true), message)
			local result = ok("calcs_breakdown", { stat = "Base from Armours", section = "energy shield" })
			local row, section = rowWith(result.breakdown, "Onslaught Glance")
			assert.is_truthy(row, "no row for the helmet")
			assert.are.same({ "Value", "Source", "Name" }, section.columns)
			assert.are.equals("Helmet", row[2])
		end)

		it("says when the tab hides a cell for the skill or shows no breakdown for it", function()
			local hidden
			for _, cell in ipairs(ok("calcs_breakdown", { includeHidden = true, section = "Bleed", limit = 200 }).cells) do
				if cell.shown == false and cell.row then
					hidden = cell
					break
				end
			end
			assert.is_truthy(hidden, "no hidden cell")
			local result = ok("calcs_breakdown", { stat = hidden.id })
			assert.are.same({ }, result.breakdown)
			assert.is_truthy(result.note:find("does not show this cell", 1, true), result.note)
			result = ok("calcs_breakdown", { stat = "Life/1/title" })
			assert.is_truthy(result.note:find("no breakdown", 1, true), result.note)
		end)

		it("refuses a name several cells or none answer to, with their ids", function()
			-- A row label several sections share
			local byRow, shared = { }, nil
			for _, cell in ipairs(ok("calcs_breakdown", { limit = 200 }).cells) do
				if cell.row and not cell.column then
					if byRow[cell.row] and byRow[cell.row] ~= cell.section then
						shared = cell.row
						break
					end
					byRow[cell.row] = cell.section
				end
			end
			assert.is_truthy(shared, "no shared row label")
			local message = fails("calcs_breakdown", { stat = shared })
			assert.is_truthy(message:find("is several Calcs tab cells", 1, true), message)
			message = fails("calcs_breakdown", { stat = "Nothing Like This" })
			assert.is_truthy(message:find("No Calcs tab cell is 'Nothing Like This'", 1, true), message)
			message = fails("calcs_breakdown", { stat = "Life", limit = 10 })
			assert.is_truthy(message:find("'limit' is for listing cells", 1, true), message)
		end)

		it("cuts a long table, saying how many rows were left out", function()
			local lines = { }
			for i = 1, 120 do
				lines[i] = "+1 to maximum Life"
			end
			build.configTab.configSets[build.configTab.activeConfigSetId].customModsList[1] = { title = "Many", text = table.concat(lines, "\n"), enabled = true }
			build.configTab:BuildModList()
			frame()
			local result = ok("calcs_breakdown", { stat = "Life Total Base" })
			local _, section = rowWith(result.breakdown, "Custom")
			assert.is_truthy(section, "no row for the custom modifiers")
			assert.are.equals(100, #section.rows)
			assert.is_true(section.rowsLeftOut >= 20)
		end)

		it("breaks the minion's stats down", function()
			build.skillsTab:PasteSocketGroup("Raise Zombie 20/0  1")
			frame()
			local result = ok("calcs_breakdown", { group = 2, minion = true, stat = "Life Total Base" })
			assert.are.equals("minion", result.view.actor)
			-- The minion's own modifiers: a table, without the player's helmet
			assert.are.equals("table", result.breakdown[1].type)
			assert.is_true(#result.breakdown[1].rows > 0)
			assert.is_nil(rowWith(result.breakdown, "Onslaught Glance"))
			-- The minion's Life total has no breakdown in the tab
			result = ok("calcs_breakdown", { group = 2, minion = true, stat = "Life" })
			assert.are.same({ }, result.breakdown)
			assert.is_truthy(result.note:find("no breakdown", 1, true), result.note)
		end)

		it("refuses a skill group, skill or minion the tab does not offer, with the choices", function()
			local message = fails("calcs_breakdown", { group = 5 })
			assert.is_truthy(message:find("group: No skill group is '5'", 1, true), message)
			assert.is_truthy(message:find("Fireball", 1, true), message)
			message = fails("calcs_breakdown", { activeSkill = "Frostbolt" })
			assert.is_truthy(message:find("activeSkill: No active skill is 'Frostbolt'", 1, true), message)
			message = fails("calcs_breakdown", { minion = true })
			assert.is_truthy(message:find("no minion", 1, true), message)
		end)
	end)
end)
