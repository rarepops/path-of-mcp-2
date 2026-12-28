local McpTools = LoadModule("Modules/McpTools")
local McpProtocol = LoadModule("Modules/McpProtocol")

-- A real PoE2 build (a level 93 Blood Mage); Spark is a group of it that is not the main skill.
local function readFixture(name)
	local file = assert(io.open("../spec/System/fixtures/" .. name, "r"))
	local text = file:read("*a")
	file:close()
	return text
end
local GRIM_PILLARS = readFixture("McpTrade - Grim Pillars.xml")

local registry

-- Call a tool as the client does, letting frames pass until it answers; returns result, message.
local function call(name, args, beforeFrame)
	local def = registry.tools.find(name)
	assert.is_truthy(def, "no tool " .. name)
	local input = McpProtocol.Object(args or { })
	assert.is_nil(McpProtocol.ValidateArguments(def.inputSchema, input))
	local answers = { }
	registry.tools.call(def, input, function(result, message)
		table.insert(answers, { result = result, message = message })
	end)
	local frames = 0
	while not answers[1] and frames < 100000 do
		if beforeFrame then
			beforeFrame(frames)
		end
		registry:OnFrame()
		frames = frames + 1
	end
	assert.are.equals(1, #answers, "expected one answer from " .. name .. " after " .. frames .. " frames")
	return answers[1].result, answers[1].message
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

local function recalculate()
	build.buildFlag = true
	runCallback("OnFrame")
end

-- Add a group the way the Skills tab's paste does, and let the build recalculate as a frame does.
local function paste(text)
	build.skillsTab:PasteSocketGroup(text)
	recalculate()
end

-- A new build in place of the one open, without asking whether to save it
local function fresh()
	if build then
		build.abortSave = true
	end
	while main.popups[1] do
		main:ClosePopup()
	end
	newBuild()
end

local function open(xml)
	loadBuildFromXML(xml, "Grim Pillars")
	runCallback("OnFrame")
end

local function custom(text)
	build.configTab.input.customMods = text
	build.configTab:BuildModList()
	recalculate()
end

-- A clock that moves 60 ms on every reading, so a calculation spread over frames stops after each step.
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

-- The names of a result's supports, sorted
local function names(list)
	local found = { }
	for _, support in ipairs(list or { }) do
		table.insert(found, support.name)
	end
	table.sort(found)
	return found
end

local function named(list, name)
	for _, support in ipairs(list or { }) do
		if support.name == name then
			return support
		end
	end
end

-- A result's changes as a client sends them on, for simulate or skills_set, with one more step if given
local function sent(groups, step)
	local list = { }
	for i, change in ipairs(groups or { }) do
		list[i] = McpProtocol.Object(copyTable(change))
	end
	if step then
		table.insert(list, McpProtocol.Object(step))
	end
	return list
end

local FIELDS = { "CombinedDPS", "ManaCost", "ESCost", "EnergyShield", "ManaUnreserved" }

-- simulate measures the main skill unless told which group's
local function tried(groups, group)
	return ok("simulate", { groups = groups, fields = FIELDS, mainSkill = group and McpProtocol.Object({ group = group }) })
end

-- Every gem by its name
local function gemsByName()
	local found = { }
	for _, gemData in pairs(build.data.gems) do
		found[gemData.name] = gemData
	end
	return found
end

local function round1(x)
	return math.floor(x * 10 + 0.5) / 10
end

local function percentOf(after, before)
	return round1(100 * (after / before - 1))
end

describe("MCP best supports", function()
	before_each(function()
		fresh()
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

	it("gives a new character's Ice Nova a set its attributes carry, which simulate confirms", function()
		paste("Ice Nova 1/0  1")
		local output = build.calcsTab.mainOutput
		local dps, mana = output.CombinedDPS, output.ManaCost
		local result = ok("skills_best_supports", { group = 1 })
		-- Escalating Poison pays only beside Poison III
		assert.are.same({ "Deliberation", "Escalating Poison", "Extraction", "Poison III" }, names(result.supports))
		for _, support in ipairs(result.supports) do
			assert.is_true(support.new, support.name)
			assert.is_truthy(support.text:find("Supports", 1, true), support.text)
		end
		assert.are.equals(1, result.group)
		assert.are.equals("Ice Nova", result.groupLabel)
		assert.are.equals("Combined DPS", result.stat.label)
		assert.are.equals("CombinedDPS", result.stat.field)
		assert.are.equals(dps, result.stat.current)
		assert.are.equals(percentOf(result.stat.best, result.stat.current), result.stat.percent)
		assert.are.equals(round1(mana), result.cost.current.mana)
		assert.is_nil(result.remove)
		assert.is_nil(result.blocked)
		assert.is_nil(result.oneMore)

		local after = tried(sent(result.groups))
		assert.are.equals(after.values.CombinedDPS.after, result.stat.best)
		assert.are.equals(round1(after.values.ManaCost.after), result.cost.best.mana)
		assert.is_nil(after.blocked)
		-- One more support of an attribute that is used up is blocked; Strength still has a place, but no support of it adds
		for _, more in ipairs({ "Controlled Destruction", "Pierce I" }) do
			assert.is_truthy(tried(sent(result.groups, { action = "add_gem", group = 1, name = more })).blocked, more)
		end
		local knocked = tried(sent(result.groups, { action = "add_gem", group = 1, name = "Knockback" }))
		assert.is_nil(knocked.blocked)
		assert.are.equals(result.stat.best, knocked.values.CombinedDPS.after)
	end)

	it("looks at a group that is switched off like at any other", function()
		paste("Fireball 1/0  1")
		paste("Ice Nova 1/0  1")
		build.skillsTab.socketGroupList[2].enabled = false
		recalculate()
		local result = ok("skills_best_supports", { group = 2 })
		assert.are.same({ "Deliberation", "Escalating Poison", "Extraction", "Poison III" }, names(result.supports))
		assert.is_true(result.stat.best > result.stat.current and result.stat.current > 0)
	end)

	it("finds the best supports of a skill that is not the main skill, and making them gives those numbers", function()
		open(GRIM_PILLARS)
		local result = ok("skills_best_supports", { group = "Spark" })
		assert.are.equals(2, result.group)
		assert.are.equals("Spark", result.groupLabel)
		assert.are.same({ "Bleed III", "Concoct II", "Considered Casting", "Deep Cuts II", "Elemental Focus" }, names(result.supports))
		assert.is_nil(named(result.supports, "Bleed III").new)
		assert.is_true(named(result.supports, "Concoct II").new)
		assert.are.same({ "Ballistics", "Efficiency II", "Rapid Casting II", "Zenith II" }, names(result.remove))
		assert.is_truthy(named(result.remove, "Zenith II").text:find("Supports", 1, true))
		assert.are.equals(154.6, result.stat.percent)
		assert.are.equals(181, result.cost.current.mana)
		assert.are.equals(336, result.cost.best.mana)
		assert.is_nil(result.blocked)
		for _, support in ipairs(result.supports) do
			assert.is_true(support.percent > 0, support.name)
			-- Taking the other one in its place is no better
			assert.is_true(support.instead == nil or support.instead.percent <= 0, support.name)
		end

		-- What one support adds, and what the other one in its place changes, as simulate says
		local concoct = named(result.supports, "Concoct II")
		local slot = 1
		for index, gem in ipairs(build.skillsTab.socketGroupList[2].gemList) do
			if gem.nameSpec == "Zenith II" then
				slot = index
			end
		end
		local groups = sent(result.groups)
		for _, change in ipairs(groups) do
			if change.name == "Concoct II" then
				slot = change.gem
			end
		end
		local without = tried(sent(result.groups, { action = "delete_gem", group = 2, gem = slot }), 2)
		assert.are.equals(concoct.percent, percentOf(result.stat.best, without.values.CombinedDPS.after))
		local other = tried(sent(result.groups, { action = "edit_gem", group = 2, gem = slot, name = concoct.instead.name }), 2)
		assert.are.equals(concoct.instead.percent, percentOf(other.values.CombinedDPS.after, result.stat.best))

		ok("skills_set", { groups = sent(result.groups) })
		ok("skills_set", { mainSkill = McpProtocol.Object({ group = 2 }) })
		assert.are.equals(result.stat.best, build.calcsTab.mainOutput.CombinedDPS)
		assert.are.equals(result.cost.best.mana, round1(build.calcsTab.mainOutput.ManaCost))
		local again = ok("skills_best_supports", { group = 2 })
		assert.are.same(names(result.supports), names(again.supports))
		assert.is_nil(again.groups)
		assert.is_nil(again.remove)
		assert.are.equals(again.stat.current, again.stat.best)
		assert.is_truthy(again.note:find("The supports it has are the best found.", 1, true), again.note)
	end)

	it("leaves no single change that does better", function()
		paste("Ice Nova 1/0  1")
		local result = ok("skills_best_supports", { group = 1, lineage = true })
		ok("skills_set", { groups = sent(result.groups) })
		local gems = build.skillsTab.socketGroupList[1].gemList
		assert.are.equals(1 + #result.supports, #gems)
		for place = 2, #gems do
			local ranked = ok("skills_rank_supports", { group = 1, gem = place, limit = 200 })
			assert.are.equals(result.stat.best, ranked.stat.current)
			for _, gem in ipairs(ranked.gems) do
				if not gem.blocked then
					assert.is_true(gem.value <= result.stat.best * (1 + 1e-9), gems[place].nameSpec .. " -> " .. gem.name .. " " .. gem.value)
				end
			end
		end
	end)

	it("leaves the supports the skill has where new ones would add next to nothing, and says which those are", function()
		open(GRIM_PILLARS)
		ok("skills_set", { groups = sent({
			{ action = "edit_gem", group = "Spark", gem = "Ballistics", name = "Concoct II" },
			{ action = "edit_gem", group = "Spark", gem = "Bleed III", name = "Bleed II" },
			{ action = "edit_gem", group = "Spark", gem = "Efficiency II", name = "Considered Casting" },
			{ action = "edit_gem", group = "Spark", gem = "Rapid Casting II", name = "Deep Cuts II" },
			{ action = "edit_gem", group = "Spark", gem = "Zenith II", name = "Swift Affliction II" },
		}) })
		local result = ok("skills_best_supports", { group = "Spark" })
		assert.is_nil(result.groups)
		assert.are.equals("The supports it has are the best found.", result.note)
		assert.are.equals("Elemental Focus", named(result.supports, "Swift Affliction II").instead.name)
		assert.are.equals("Bleed III", named(result.supports, "Bleed II").instead.name)
		-- The two do give a little more, together: less than new gems are worth
		local values = tried(sent({
			{ action = "edit_gem", group = "Spark", gem = "Swift Affliction II", name = "Elemental Focus" },
			{ action = "edit_gem", group = "Spark", gem = "Bleed II", name = "Bleed III" },
		}), "Spark").values.CombinedDPS
		assert.is_true(values.after > values.before and values.after < values.before / 0.99, values.before .. " -> " .. values.after)
	end)

	it("takes as many supports as asked for and says what one more would add", function()
		paste("Comet 1/0  1")
		local two = ok("skills_best_supports", { group = 1, count = 2 })
		assert.are.same({ "Extraction", "Poison III" }, names(two.supports))
		assert.is_true(two.oneMore.percent > 0)
		local three = tried(sent(two.groups, { action = "add_gem", group = 1, name = two.oneMore.name }))
		assert.are.equals(two.oneMore.percent, percentOf(three.values.CombinedDPS.after, two.stat.best))
		assert.is_nil(three.blocked)
		-- A support that changes nothing stays while there is a place for it
		paste("Ice Nova 1/0  1\nKnockback 1/0  1")
		local five = ok("skills_best_supports", { group = 2, count = 5 })
		assert.are.same({ "Deliberation", "Escalating Poison", "Extraction", "Knockback", "Poison III" }, names(five.supports))
		assert.is_nil(named(five.supports, "Knockback").new)
		assert.is_nil(five.oneMore)
		assert.is_truthy(five.note:find("4 more support sockets", 1, true), five.note)
	end)

	it("keeps the supports it is told to and leaves out every tier of those it must not have", function()
		open(GRIM_PILLARS)
		local free = ok("skills_best_supports", { group = "Spark" })
		assert.is_truthy(named(free.supports, "Concoct II"))
		local without = ok("skills_best_supports", { group = "Spark", avoid = { "Concoct II" } })
		for _, support in ipairs(without.supports) do
			assert.is_nil(support.name:find("Concoct", 1, true), support.name)
		end
		assert.is_true(without.stat.best < free.stat.best)
		local byName = ok("skills_best_supports", { group = "Spark", keep = { "Efficiency II" } })
		assert.is_truthy(named(byName.supports, "Efficiency II"))
		assert.is_nil(named(byName.supports, "Efficiency II").new)
		assert.is_true(byName.stat.best < free.stat.best)
		local byPlace = ok("skills_best_supports", { group = "Spark", keep = { 3 } })
		assert.is_truthy(named(byPlace.supports, "Zenith II"))
		-- A support it has that must not stay goes, every tier of it
		local gone = ok("skills_best_supports", { group = "Spark", avoid = { "Bleed I" } })
		assert.is_truthy(named(gone.remove, "Bleed III"))
		for _, support in ipairs(gone.supports) do
			assert.is_nil(support.name:find("^Bleed "), support.name)
		end
	end)

	it("takes lineage supports only when asked, and none that is in use elsewhere", function()
		custom("+200 to all Attributes")
		paste("Spark 20/0  1")
		local data = gemsByName()
		local function lineageOf(result)
			local found = { }
			for _, support in ipairs(result.supports) do
				if data[support.name].grantedEffect.isLineage then
					table.insert(found, support.name)
				end
			end
			return found
		end
		assert.are.same({ }, lineageOf(ok("skills_best_supports", { group = 1 })))
		local asked = ok("skills_best_supports", { group = 1, lineage = true })
		local taken = lineageOf(asked)
		assert.are.equals(1, #taken, "no lineage support in the best set of Spark")
		-- Used in another group, it is not taken
		paste("Fireball 1/0  1\n" .. taken[1] .. " 1/0  1")
		local other = ok("skills_best_supports", { group = 1, lineage = true })
		assert.is_nil(named(other.supports, taken[1]))
		assert.is_nil(other.blocked)
		-- Those the skill has it may keep, asked for or not
		build.skillsTab.socketGroupList[2].enabled = false
		recalculate()
		ok("skills_set", { groups = sent(asked.groups) })
		local own = ok("skills_best_supports", { group = 1 })
		assert.is_nil(named(own.supports, taken[1]).new)
		-- unless the other skill that has it is back: the game would not allow both
		build.skillsTab.socketGroupList[2].enabled = true
		recalculate()
		local both = ok("skills_best_supports", { group = 1 })
		assert.is_nil(named(both.supports, taken[1]))
		assert.is_truthy(named(both.remove, taken[1]))
		assert.is_nil(both.blocked)
		assert.is_truthy(both.note:find(taken[1] .. " goes: A lineage support in use already", 1, true), both.note)
		-- and nothing of it is left over
		for _, text in ipairs(both.alreadyBlocked or { }) do
			assert.is_nil(text:find(taken[1], 1, true), text)
		end
	end)

	it("takes no set the character cannot pay for, though a stronger one is there", function()
		build.characterLevel = 90
		custom("+150 to all Attributes\n+800 to maximum Mana")
		paste("Contagion 1/0  1")
		local result = ok("skills_best_supports", { group = 1 })
		assert.is_nil(named(result.supports, "Derange"))
		assert.is_nil(result.blocked)
		-- Derange in one place is stronger, and then the skill costs Energy Shield the character lacks
		ok("skills_set", { groups = sent(result.groups) })
		local better
		for place = 2, #build.skillsTab.socketGroupList[1].gemList do
			local derange = named(ok("skills_rank_supports", { group = 1, gem = place, search = "Derange" }).gems, "Derange")
			if derange and derange.value > result.stat.best then
				better = place
			end
		end
		assert.is_truthy(better, "Derange beats no support of the set")
		local swapped = tried({ McpProtocol.Object({ action = "edit_gem", group = 1, gem = better, name = "Derange" }) })
		assert.is_true(swapped.values.ESCost.after > swapped.values.EnergyShield.after)
	end)

	it("counts the colours of the supports, so that a set can be chosen for them", function()
		custom("+100 to all Attributes")
		paste("Ice Nova 1/0  1")
		local plain = ok("skills_best_supports", { group = 1 })
		custom("+100 to all Attributes\n30% more Damage per Socketed Red Support Gem")
		local red = ok("skills_best_supports", { group = 1 })
		assert.are_not.same(names(plain.supports), names(red.supports))
		local after = tried(sent(red.groups))
		assert.are.equals(after.values.CombinedDPS.after, red.stat.best)
		-- And the complete calculation finds the set without the colours worse
		local old = tried(sent(plain.groups))
		assert.is_true(red.stat.best > old.values.CombinedDPS.after)
	end)

	it("keeps the supports it has where they pay only together, though none of them would be picked alone", function()
		custom("+100 to Strength\n200% more Damage if you have at least 2 Red Support Gems Socketed")
		paste("Ice Nova 1/0  1\nKnockback 1/0  1\nEfficiency II 1/0  1")
		local result = ok("skills_best_supports", { group = 1 })
		assert.are.same({ "Efficiency II", "Knockback" }, names(result.supports))
		assert.are.equals(result.stat.current, result.stat.best)
		assert.is_nil(result.groups)
		assert.is_truthy(result.note:find("The supports it has are the best found.", 1, true), result.note)
		-- Each of the two adds what the other needs
		for _, support in ipairs(result.supports) do
			assert.is_true(support.percent > 100, support.name .. " " .. support.percent)
		end
	end)

	it("measures the skill asked for when a support brings one of its own", function()
		-- Charged Sparks brings a Spark of its own, listed before the gem's: the second is measured
		paste("Charged Sparks 1/0  1\nSpark 1/0  1")
		local group = build.skillsTab.socketGroupList[1]
		group.mainActiveSkill = 2
		recalculate()
		local dps = build.calcsTab.mainOutput.CombinedDPS
		local result = ok("skills_best_supports", { group = 1 })
		assert.are.equals(dps, result.stat.current)
		assert.is_true(result.stat.best > dps)
		ok("skills_set", { groups = sent(result.groups) })
		assert.are.equals(result.stat.best, build.calcsTab.mainOutput.CombinedDPS)
		assert.are.equals("Spark", group.displaySkillList[group.mainActiveSkill].activeEffect.srcInstance.nameSpec)

		-- Living Lightning I brings the skill measured: it stays, and with as many supports as now there is no other place
		fresh()
		paste("Living Lightning I 1/0  1\nSpark 1/0  1")
		group = build.skillsTab.socketGroupList[1]
		group.mainActiveSkill = 3
		recalculate()
		assert.are.equals("Living Bolt (Spell)", group.displaySkillList[3].activeEffect.grantedEffect.name)
		dps = build.calcsTab.mainOutput.CombinedDPS
		local now = ok("skills_best_supports", { group = 1 })
		assert.are.equals(dps, now.stat.current)
		assert.are.same({ "Living Lightning I" }, names(now.supports))
		assert.is_nil(now.supports[1].new)
		assert.is_nil(now.supports[1].percent)
		assert.is_nil(now.groups)
		assert.is_truthy(now.oneMore.name)
		local own = ok("skills_best_supports", { group = 1, count = 5 })
		assert.is_nil(named(own.supports, "Living Lightning I").new)
		assert.is_nil(named(own.supports, "Living Lightning I").percent)
		assert.is_nil(own.remove)
		assert.is_true(own.stat.best > dps)
		ok("skills_set", { groups = sent(own.groups) })
		assert.are.equals(own.stat.best, build.calcsTab.mainOutput.CombinedDPS)
		assert.are.equals("Living Bolt (Spell)", group.displaySkillList[group.mainActiveSkill].activeEffect.grantedEffect.name)

		-- The gem's own skill, listed after those of the support, which stays: the trials measure the same skill
		fresh()
		paste("Living Lightning I 1/0  1\nSpark 1/0  1")
		group = build.skillsTab.socketGroupList[1]
		group.mainActiveSkill = 5
		recalculate()
		assert.are.equals(group.gemList[2], group.displaySkillList[5].activeEffect.srcInstance)
		dps = build.calcsTab.mainOutput.CombinedDPS
		local spark = ok("skills_best_supports", { group = 1, count = 3, keep = { "Living Lightning I" } })
		assert.are.equals(dps, spark.stat.current)
		assert.is_true(spark.stat.best > dps)
		assert.is_nil(spark.remove)
		ok("skills_set", { groups = sent(spark.groups) })
		assert.are.equals(spark.stat.best, build.calcsTab.mainOutput.CombinedDPS)
		assert.are.equals(group.gemList[2], group.displaySkillList[group.mainActiveSkill].activeEffect.srcInstance)
	end)

	it("says when it has nothing to choose by, and leaves the supports as they are", function()
		open(GRIM_PILLARS)
		local result = ok("skills_best_supports", { group = "Archmage" })
		assert.are.same({ "Lightning Mastery" }, names(result.supports))
		assert.is_nil(result.supports[1].new)
		assert.is_nil(result.supports[1].percent)
		assert.is_nil(result.supports[1].instead)
		assert.is_truthy(result.supports[1].text)
		assert.is_nil(result.groups)
		assert.is_nil(result.remove)
		assert.is_nil(result.oneMore)
		assert.are.equals("No support changes Combined DPS for this skill, so there is nothing to choose by.", result.note)
		local full = ok("skills_best_supports", { group = "Archmage", stat = "Full DPS" })
		assert.is_nil(full.groups)
		assert.is_truthy(full.note:find("Full DPS does not count this group", 1, true), full.note)
	end)

	it("aims at the stat asked for, also Full DPS", function()
		open(GRIM_PILLARS)
		build.skillsTab.socketGroupList[2].includeInFullDPS = true
		recalculate()
		local result = ok("skills_best_supports", { group = "Spark", stat = "Full DPS" })
		assert.are.equals("FullDPS", result.stat.field)
		assert.are.equals(build.calcsTab.mainOutput.FullDPS, result.stat.current)
		assert.is_true(result.stat.best > result.stat.current)
		ok("skills_set", { groups = sent(result.groups) })
		assert.are.equals(result.stat.best, build.calcsTab.mainOutput.FullDPS)
		local hit = ok("skills_best_supports", { group = "Spark", stat = "Hit DPS" })
		assert.are.equals("TotalDPS", hit.stat.field)
	end)

	it("changes nothing, whether it finishes or is stopped, and gives the same over many frames as in one", function()
		open(GRIM_PILLARS)
		build.skillsTab:SetDisplayGroup(build.skillsTab.socketGroupList[3])
		local function state()
			local tab = build.skillsTab
			local cached = { }
			for mode, entries in pairs(GlobalCache.cachedData) do
				local count = 0
				for _ in pairs(entries) do
					count = count + 1
				end
				cached[mode] = count
			end
			return { xml = build:SaveDB("x"), revision = build.outputRevision, undo = #tab.undo, redo = #tab.redo,
				shown = tostring(tab.displayGroup), sortBy = tab.sortGemsByDPSField, cache = tostring(GlobalCache.cachedData), cached = cached,
				assignments = copyTable(GlobalGemAssignments, true) }
		end
		local before = state()
		local inOne = ok("skills_best_supports", { group = "Spark" })
		assert.are.same(before, state())

		slowClock()
		local frames = 0
		local spread = ok("skills_best_supports", { group = "Spark" }, function(frame)
			frames = frame
		end)
		assert.is_true(frames > 10, "frames: " .. frames)
		assert.are.same(inOne, spread)
		assert.are.same(before, state())

		local message = fails("skills_best_supports", { group = "Spark" }, function(frame)
			if frame == 3 then
				build.outputRevision = build.outputRevision + 1
			end
		end)
		assert.are.equals("The build changed while the supports were tried; run it again.", message)
		build.outputRevision = build.outputRevision - 1
		assert.are.same(before, state())
		for _, change in ipairs({
			function()
				build.characterLevel = 30
				recalculate()
			end,
			function()
				fresh()
				paste("Fireball 20/0  1")
			end,
		}) do
			message = fails("skills_best_supports", { group = 1 }, function(frame)
				if frame == 3 then
					change()
				end
			end)
			assert.are.equals("The build changed while the supports were tried; run it again.", message)
		end
	end)

	it("refuses what it cannot work on, saying why", function()
		assert.are.equals("The active skill set has no skill groups; add one with skills_set first.", fails("skills_best_supports", { }))
		paste("Magnified Area I 1/0  1")
		assert.is_truthy(fails("skills_best_supports", { group = 1 }):find("has no skill that supports can work on", 1, true))
		paste("Fireball 1/0  1\nMagnified Area I 1/0  1\nPierce I 1/0  1")
		assert.is_truthy(fails("skills_best_supports", { group = "Nope" }):find("No skill group is 'Nope'", 1, true))
		assert.are.equals("keep: 2 supports must stay, more than the 1 the set may have ('count').",
			fails("skills_best_supports", { group = 2, count = 1, keep = { 2, "Pierce I" } }))
		assert.are.equals("Magnified Area I is in both 'keep' and 'avoid' ('avoid' leaves out every tier of it).",
			fails("skills_best_supports", { group = 2, keep = { "Magnified Area I" }, avoid = { "Magnified Area II" } }))
		assert.are.equals("keep: Fireball is not one of the supports the skill has.",
			fails("skills_best_supports", { group = 2, keep = { "Fireball" } }))
		assert.is_truthy(fails("skills_best_supports", { group = 2, keep = { "Nope" } }):find("keep: No gem is 'Nope'", 1, true))
		local unknown = fails("skills_best_supports", { group = 2, avoid = { "Magnified Aria" } })
		assert.is_truthy(unknown:find("avoid: Unrecognised gem name 'Magnified Aria'. Close names: ", 1, true), unknown)
		-- The support that brings the skill measured stays, so it counts among those that must
		paste("Living Lightning I 1/0  1\nSpark 1/0  1\nMagnified Area I 1/0  1")
		build.skillsTab.socketGroupList[3].mainActiveSkill = 3
		recalculate()
		assert.are.equals("keep: 2 supports must stay (with the one that brings the skill), more than the 1 the set may have ('count').",
			fails("skills_best_supports", { group = 3, count = 1, keep = { "Magnified Area I" } }))
		assert.are.equals("Living Lightning I is in both 'keep' and 'avoid' ('avoid' leaves out every tier of it).",
			fails("skills_best_supports", { group = 3, avoid = { "Living Lightning II" } }))
	end)
end)
