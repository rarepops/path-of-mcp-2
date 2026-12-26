local McpTools = LoadModule("Modules/McpTools")

-- The goals the upgrade tools share (Modules/McpTools/Goals), on calculator outputs made by hand.

local T

-- A build's output: two goals to gain and something of everything a build has and needs: the Dexterity requirement
-- already unmet, Fire Resistance at its maximum of 75 with 15 over it, Cold at a maximum raised to 80. Path of
-- Building's resistances are never above their maximum.
local function output(changes)
	local values = {
		FullDPS = 1000, CombinedDPS = 800, TotalEHP = 2000,
		Str = 100, ReqStr = 80, Dex = 50, ReqDex = 60, Int = 200, ReqInt = 200,
		SpiritUnreserved = 10, ManaUnreserved = 100, LifeUnreserved = 1000,
		FireResist = 75, FireResistOverCap = 15, ColdResist = 80, LightningResist = 10,
		EffectiveMovementSpeedMod = 1.25,
	}
	for key, value in pairs(changes or { }) do
		values[key] = value
	end
	return values
end

local function goalsFor(base, weights)
	return T.Goals(T.StatWeights({ }, weights), base)
end

describe("MCP goals", function()
	before_each(function()
		local registry = McpTools.New({ })
		assert.is_true(registry:Load("Goals", function(helpers)
			T = helpers
			LoadModule("Modules/McpTools/Goals", helpers)
		end))
	end)

	it("counts each goal beside the build's own value, also past twice of it, and says what each stat changes by", function()
		local goals = goalsFor(output())
		assert.are.equals(1.5, goals.score(output()))
		assert.are.equals(2.5, goals.score(output({ FullDPS = 2000 })))
		assert.are.equals(3.5, goals.score(output({ FullDPS = 3000 })))
		assert.are.equals(1.75, goals.score(output({ TotalEHP = 3000 })))
		assert.are.same({ FullDPS = 200, TotalEHP = -25 }, goals.stats(output({ FullDPS = 3000, TotalEHP = 1500 })))
		-- Beside another output, still in percent of the build's own value
		assert.are.same({ FullDPS = 100, TotalEHP = 0 }, goals.stats(output({ FullDPS = 3000 }), output({ FullDPS = 2000 })))
		assert.are.same({ { stat = "FullDPS", label = "Full DPS", weight = 1, value = 1000 },
			{ stat = "TotalEHP", label = "Effective Hit Pool", weight = 0.5, value = 2000 } }, goals.describe())
	end)

	it("names what an output lacks of what the build has and needs, resistances up to their maximum, and counts it", function()
		local goals = goalsFor(output())
		assert.is_nil(goals.lost(output()))
		-- More of anything lacks nothing, nor does less over a resistance's maximum
		assert.is_nil(goals.lost(output({ Str = 300, Dex = 70, Int = 300, SpiritUnreserved = 50, ManaUnreserved = 500,
			FireResistOverCap = 0, LightningResist = 75, EffectiveMovementSpeedMod = 1.5 })))
		local worse = output({ Str = 70, Dex = 40, Int = 150, SpiritUnreserved = -5, ManaUnreserved = -20, LifeUnreserved = -1,
			FireResist = 60, ColdResist = 76, LightningResist = 0, EffectiveMovementSpeedMod = 1.15 })
		assert.are.same({ ["Strength requirement"] = 10, ["Dexterity requirement"] = 10, ["Intelligence requirement"] = 50,
			Spirit = 5, Mana = 20, Life = 1, ["Fire Resistance"] = 15, ["Cold Resistance"] = 4, ["Lightning Resistance"] = 10,
			["Movement Speed"] = 10 }, goals.lost(worse))
		-- The same goals as the build's (1.5), less 0.02 a point of attribute or reservation and 0.5 for each of those
		-- the build meets today (all but Dexterity), 0.03 a point of resistance, and the movement speed lost
		assert.near(1.5 - 0.02 * (10 + 10 + 50 + 5 + 20 + 1) - 0.5 * 5 - 0.03 * (15 + 4 + 10) - 0.1, goals.score(worse), 1e-9)
		-- One point short of a requirement costs more than 40 points of gain, 5 points of a capped resistance 15
		assert.is_true(100 * (goals.score(output()) - goals.score(output({ Str = 79 }))) > 40)
		assert.near(15, 100 * (goals.score(output()) - goals.score(output({ FireResist = 70 }))), 1e-9)
	end)

	it("gains Combined DPS for a build that counts no skill in Full DPS", function()
		local base = output()
		base.FullDPS = nil
		local goals = goalsFor(base)
		local more = output({ CombinedDPS = 1200 })
		more.FullDPS = nil
		assert.are.equals(2, goals.score(more))
		assert.are.same({ CombinedDPS = 50, TotalEHP = 0 }, goals.stats(more))
		assert.are.same({ stat = "CombinedDPS", label = "Combined DPS", weight = 1, value = 800 }, goals.describe()[1])
	end)

	it("counts a stat that is better when lower, or below zero, or without a limit the right way round", function()
		local goals = goalsFor(output({ PhysicalTakenHit = 100, LifeRegen = -50 }),
			{ { stat = "PhysicalTakenHit", weight = 1 }, { stat = "LifeRegen", weight = 1 } })
		local base = output({ PhysicalTakenHit = 100, LifeRegen = -50 })
		assert.is_true(goals.score(output({ PhysicalTakenHit = 80, LifeRegen = -50 })) > goals.score(base))
		assert.is_true(goals.score(output({ PhysicalTakenHit = 100, LifeRegen = -10 })) > goals.score(base))
		assert.are.same({ PhysicalTakenHit = -20, LifeRegen = 80 }, goals.stats(output({ PhysicalTakenHit = 80, LifeRegen = -10 })))
		-- Immunity is a maximum hit without a limit: a gain the score counts as twice, and no percentage
		local immune = goalsFor(output({ ChaosMaximumHitTaken = 1000 }), { { stat = "ChaosMaximumHitTaken", weight = 1 } })
		assert.are.equals(data.misc.maxStatIncrease, immune.score(output({ ChaosMaximumHitTaken = math.huge })))
		assert.are.same({ }, immune.stats(output({ ChaosMaximumHitTaken = math.huge })))
	end)
end)
