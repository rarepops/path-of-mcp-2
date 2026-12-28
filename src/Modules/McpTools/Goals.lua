-- Path of Building
--
-- Module: MCP Tools - Goals
-- What the tools that advise on upgrades aim for: the stats to gain, weighted as the Items tab's Trader weighs
-- them, and what the build has and needs, which has its price: advice takes it away only for clearly more.
--
local T = ...

local t_insert = table.insert
local t_concat = table.concat
local s_format = string.format
local m_abs = math.abs
local m_min = math.min
local m_huge = math.huge

------------------------------------------------------------------------------
-- Weights
------------------------------------------------------------------------------

-- The Trader's default stat weights (TradeQuery's initStatSortSelectionList).
local DEFAULT_WEIGHTS = {
	{ stat = "FullDPS", weightMult = 1 },
	{ stat = "TotalEHP", weightMult = 0.5 },
}

local function plain(text)
	return StripEscapes(tostring(text)):lower():match("^%s*(.-)%s*$")
end

-- The stats the Trader can weight by (its "Adjust search weights" list).
local function weightableStats()
	local stats = { }
	for _, stat in ipairs(data.powerStatList) do
		if not stat.ignoreForItems and stat.label ~= "Name" then
			t_insert(stats, stat)
		end
	end
	return stats
end

--- The stat weights to go by: those given, else the build's saved ones, else the Trader's defaults, each as the
--- Trader's statSortSelectionList holds it.
function T.StatWeights(tradeQuery, given)
	local stats = weightableStats()
	local function lookup(ref)
		for _, stat in ipairs(stats) do
			if stat.stat == ref or plain(stat.label) == plain(ref) then
				return stat
			end
		end
	end
	local list = { }
	local function add(stat, weightMult)
		t_insert(list, { label = stat.label, stat = stat.stat, transform = stat.transform, weightMult = weightMult })
	end
	if given then
		for _, entry in ipairs(given) do
			local stat = lookup(entry.stat)
			if not stat then
				local keys = { }
				for _, candidate in ipairs(stats) do
					t_insert(keys, s_format("%s (%s)", candidate.stat, candidate.label))
				end
				T.Fail("'%s' is not a stat the Trader weights by. Give one of: %s.", tostring(entry.stat), t_concat(keys, ", "))
			end
			add(stat, entry.weight)
		end
	elseif tradeQuery.statSortSelectionList and tradeQuery.statSortSelectionList[1] then
		for _, entry in ipairs(tradeQuery.statSortSelectionList) do
			add(entry, entry.weightMult)
		end
	else
		for _, entry in ipairs(DEFAULT_WEIGHTS) do
			add(lookup(entry.stat), entry.weightMult)
		end
	end
	return list
end

--- The arguments' schema for them.
T.WEIGHTS_INPUT = {
	type = "array", minItems = 1, maxItems = 30, description = "Stats to weight by, as the Trader's 'Adjust search weights', for example [{stat:'FullDPS', weight:1}, {stat:'Life', weight:0.5}] (default: the build's saved weights, else Full DPS 1 and Effective Hit Pool 0.5).",
	items = { type = "object", required = { "stat", "weight" }, additionalProperties = false, properties = {
		stat = { type = "string", maxLength = 100, description = "The stat's key or label (data.powerStatList, as the dialog lists them)." },
		weight = { type = "number", minimum = 0.01, maximum = 1, description = "Its weight, 0.01 to 1 (the dialog's slider)." },
	} },
}

------------------------------------------------------------------------------
-- What the build has and needs
------------------------------------------------------------------------------

-- have(output) is how much an output has of each. What it has less of than the build's own it lacks, and that
-- counts against its score: 'price' a point, and 'fixed' once where the build meets a need today and the output does
-- not, as the game then turns a gem, an item or a buff off and Path of Building's numbers do not show it. A score of
-- 0.01 is a goal's gain of 1% at weight 1. Movement speed is a fraction, told in percent.
local NEEDS = { }
for _, attribute in ipairs({ { "Str", "Strength" }, { "Dex", "Dexterity" }, { "Int", "Intelligence" } }) do
	t_insert(NEEDS, { name = attribute[2] .. " requirement", price = 0.02, fixed = 0.5, have = function(output)
		return m_min(0, (output[attribute[1]] or 0) - (output["Req" .. attribute[1]] or 0))
	end })
end
for _, pool in ipairs({ "Spirit", "Mana", "Life" }) do
	t_insert(NEEDS, { name = pool, price = 0.02, fixed = 0.5, have = function(output)
		return m_min(0, output[pool .. "Unreserved"] or 0)
	end })
end

-- A resistance counts up to its own maximum: Path of Building's is never above it
for _, element in ipairs({ "Fire", "Cold", "Lightning" }) do
	t_insert(NEEDS, { name = element .. " Resistance", price = 0.03, have = function(output)
		return output[element .. "Resist"] or 0
	end })
end
t_insert(NEEDS, { name = "Movement Speed", price = 1, scale = 100, have = function(output)
	return output.EffectiveMovementSpeedMod or 1
end })

------------------------------------------------------------------------------
-- The goals
------------------------------------------------------------------------------

local function finite(value)
	return value == value and value ~= m_huge and value ~= -m_huge
end

-- How many times the build's own value an output has, as the Trader counts it, but with no cap at twice (all that
-- is past it looks the same to the Trader), and right also for a value below zero. Only a value without a limit,
-- a maximum hit of an immune character, is capped there.
local function ratioOf(now, new)
	if not (finite(now) and finite(new)) then
		return now == new and 1 or new > now and data.misc.maxStatIncrease or 0
	end
	return 1 + (new - now) / m_abs(now ~= 0 and now or 1)
end

--- What 'gain' is, for the results that give one.
T.GAIN_NOTE = "gain adds up each goal's change in percent times its weight, less the price of what 'lost' names (3 "
	.. "a point of resistance, 1 a percent of movement speed, 2 a point of an attribute requirement, Spirit, Mana "
	.. "or Life and 50 more for one the build meets today)"

--- What a build aims for: its goals (weights, as T.StatWeights gives them) beside base, a calculator output of
--- the build. score(output) is the goals as one number, less the price of what the output lacks of what the build
--- has and needs; stats(output, from) each goal's change from base, or from another output, in percent of base's
--- value, by stat; lost(output) what it lacks, by name, or nil; beside(output) the gain, the stats and what is lost
--- together, for a result; describe() the goals, with what the build has of each.
function T.Goals(weights, base)
	local goals, floors = { }, { }
	for _, weight in ipairs(weights) do
		local goal = { stat = weight.stat, label = weight.label, transform = weight.transform, weightMult = weight.weightMult }
		-- A build that counts no skill in Full DPS has none to gain: Combined DPS stands in for it
		if goal.stat == "FullDPS" and not base.FullDPS then
			goal.stat, goal.label = "CombinedDPS", "Combined DPS"
		end
		goal.now = data.powerStatList.GetFromOutput(base, goal, true)
		t_insert(goals, goal)
	end
	for i, need in ipairs(NEEDS) do
		floors[i] = need.have(base)
	end

	local function shortfall(output)
		local cost, lost = 0, nil
		for i, need in ipairs(NEEDS) do
			local short = floors[i] - need.have(output)
			if short > 1e-6 then
				-- floors[i] is below 0 for a need the build does not meet today
				cost = cost + need.price * short + (floors[i] >= 0 and need.fixed or 0)
				lost = lost or { }
				lost[need.name] = round(short * (need.scale or 1), 1)
			end
		end
		return cost, lost
	end

	local measures = {
		score = function(output)
			local sum = 0
			for _, goal in ipairs(goals) do
				local ratio = ratioOf(goal.now, data.powerStatList.GetFromOutput(output, goal, true))
				sum = sum + goal.weightMult * (goal.transform and goal.transform(ratio) or ratio)
			end
			return sum - shortfall(output)
		end,
		stats = function(output, from)
			local changes = { }
			for _, goal in ipairs(goals) do
				local new = data.powerStatList.GetFromOutput(output, goal, true)
				local old = from and data.powerStatList.GetFromOutput(from, goal, true) or goal.now
				if goal.now ~= 0 and finite(goal.now) and finite(old) and finite(new) then
					changes[goal.stat] = round(100 * (new - old) / m_abs(goal.now), 1)
				end
			end
			return T.Object(changes)
		end,
		lost = function(output)
			local _, lost = shortfall(output)
			return lost
		end,
		describe = function()
			local list = { }
			for _, goal in ipairs(goals) do
				t_insert(list, { stat = goal.stat, label = goal.label, weight = goal.weightMult,
					value = finite(goal.now) and round(goal.now, 2) or nil })
			end
			return T.Array(list)
		end,
	}
	function measures.beside(output)
		return { gain = round(100 * (measures.score(output) - measures.score(base)), 1), stats = measures.stats(output),
			lost = measures.lost(output) }
	end
	return measures
end
