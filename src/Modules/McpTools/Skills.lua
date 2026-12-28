-- Path of Building
--
-- Module: MCP Tools - Skills
-- The Skills tab: skill groups and their gems, skill sets, the main skill, and the gem selector's ranking; and simulate's
-- group and gem changes and skill to measure by.
--
local T = ...

assert(T.SupportRules, "the Skills tools need the rules")

local t_insert = table.insert
local t_remove = table.remove
local t_sort = table.sort
local t_concat = table.concat
local m_min = math.min
local m_max = math.max
local m_abs = math.abs
local m_floor = math.floor
local m_huge = math.huge
local s_format = string.format

-- What the window calls a skill set without a title.
local UNTITLED = "Default"

local function setTitle(set)
	return set.title or UNTITLED
end

-- The skill sets in the order the window lists them.
local function skillSets(tab)
	local sets = { }
	for _, id in ipairs(tab.skillSetOrderList) do
		t_insert(sets, { id = id, title = setTitle(tab.skillSets[id]), active = id == tab.activeSkillSetId })
	end
	return T.Array(sets)
end

-- The gems of a group that PoB uses: those its active skills (and their minions' main skill) are
-- made of, as SkillsTab:AddSocketGroupTooltip finds them.
local function gemsInUse(group)
	local used = { }
	for _, activeSkill in ipairs(group.displaySkillList or { }) do
		for _, effect in ipairs(activeSkill.effectList) do
			if effect.srcInstance then
				used[effect.srcInstance] = true
			end
		end
		local minionSkill = activeSkill.minion and activeSkill.minion.mainSkill
		if minionSkill and minionSkill.effectList[1].srcInstance then
			used[minionSkill.effectList[1].srcInstance] = true
		end
	end
	return used
end

-- The skill a gem grants: the gem's, or the one an item or passive grants without a gem.
local function grantedEffectOf(gem)
	return gem.gemData and gem.gemData.grantedEffect or gem.grantedEffect
end

-- Why the group's tooltip lists a gem among its "Inactive Gems", as SkillsTab:AddSocketGroupTooltip
-- words it, or nil where the tooltip gives no reason.
local function inactiveReason(group, gem)
	local grantedEffect = grantedEffectOf(gem)
	local effect = gem.displayEffect or gem
	if not grantedEffect then
		return "Unsupported"
	elseif not gem.enabled then
		return "Disabled"
	elseif group.enabled and grantedEffect.support then
		if effect.superseded then
			return "Superseded"
		elseif (not effect.isSupporting or not next(effect.isSupporting)) and #group.displaySkillList > 0 then
			return "Cannot apply to any of the active skills"
		end
	end
end

local function describeGem(group, gem, index, used)
	local grantedEffect = grantedEffectOf(gem)
	local described = {
		index = index,
		name = (gem.grantedEffect and gem.grantedEffect.name) or (gem.gemData and gem.gemData.name) or gem.nameSpec,
		level = gem.level,
		quality = gem.quality,
		enabled = gem.enabled and true or false,
		count = gem.count or 1,
		support = grantedEffect and grantedEffect.support and true or nil,
		error = gem.errMsg,
	}
	-- The tooltip of an explode group lists only its sources
	if group.displaySkillList and not group.explodeSources and not used[gem] then
		described.inactive = true
		described.inactiveReason = inactiveReason(group, gem)
	end
	return described
end

-- Where a group Path of Building adds itself comes from: an item, a passive or the default attack.
-- nil for a group the user made.
local function grantedBy(group)
	if not group.source then
		return nil
	elseif group.sourceItem then
		return { kind = "item", name = group.sourceItem.name }
	elseif group.sourceNode then
		return { kind = "passive", name = group.sourceNode.dn }
	elseif group.source == "Default Attack" then
		return { kind = "default attack" }
	end
	return { kind = "other", name = tostring(group.source) }
end

-- The weapon sets a group is used in, of those the build has, as the group's label names them
-- (SkillsTab:GetSocketGroupWeaponSetLabel); a group only in a set the build lacks names that set.
local function groupWeaponSets(tab, group)
	local sets = { }
	for _, limit in ipairs({ tab.build.itemsTab:GetWeaponSetCount(), 3 }) do
		for set = 1, limit do
			if group["set" .. set] ~= false then
				t_insert(sets, set)
			end
		end
		if sets[1] then
			break
		end
	end
	return sets
end

local function describeGroup(build, group, index)
	local used = gemsInUse(group)
	local weaponSets = groupWeaponSets(build.skillsTab, group)
	local gems = { }
	for gemIndex, gem in ipairs(group.gemList) do
		t_insert(gems, describeGem(group, gem, gemIndex, used))
	end
	local isMain = build.mainSocketGroup == index
	return {
		index = index,
		label = group.displayLabel,
		enabled = group.enabled and true or false,
		includeInFullDPS = group.includeInFullDPS and true or false,
		main = isMain or nil,
		-- The main group counts even when disabled; the group list says "Forced Active".
		forcedActive = (isMain and not group.enabled) or nil,
		grantedBy = grantedBy(group),
		weaponSets = T.Array(weaponSets),
		-- The weapon sets of a group from a weapon's slot follow that slot; Spirit skills that
		-- reserve in all sets are in both.
		weaponSetsLocked = build.skillsTab:IsSocketGroupWeaponSetLocked(group) or nil,
		forcedBothWeaponSets = group.forcedBoth or nil,
		gems = T.Array(gems),
	}
end

-- The limits Path of Building only warns about (in the side bar), as its calculation found them:
-- more than 5 supports in a group, more lineage supports than allowed, more skill groups than
-- allowed. nil when there are none.
local function skillWarnings(build)
	local found = build.calcsTab.mainEnv and build.calcsTab.mainEnv.itemWarnings or { }
	local warnings = { }
	if found.socketLimitWarning then
		-- The calculation can add the same group more than once.
		local labels, seen = { }, { }
		for _, label in ipairs(found.socketLimitWarning) do
			if not seen[label] then
				seen[label] = true
				t_insert(labels, label)
			end
		end
		warnings.tooManySupports = T.Array(labels)
	end
	if found.lineageSupportGemLimitWarning then
		local lineage = { }
		for _, warning in ipairs(found.lineageSupportGemLimitWarning) do
			t_insert(lineage, { gem = warning[1], allowed = warning[2], groups = warning[3] and T.Array(warning[3]) or nil })
		end
		warnings.tooManyLineageSupports = T.Array(lineage)
	end
	if found.gemGroupCountWarning then
		local warning = found.gemGroupCountWarning[1]
		warnings.tooManyGroups = { allowed = warning[1], groups = warning[2] }
	end
	return next(warnings) and warnings or nil
end

-- The side bar's main skill controls below the group, in the order shown.
local MAIN_SKILL_CONTROLS = {
	{ field = "activeSkill", control = "mainSkill" },
	{ field = "statSet", control = "statSet" },
	{ field = "part", control = "mainSkillPart" },
	{ field = "stages", control = "mainSkillStageCount", number = true },
	{ field = "mines", control = "mainSkillMineCount", number = true },
	{ field = "minion", control = "mainSkillMinion" },
	{ field = "minionSkill", control = "mainSkillMinionSkill" },
	{ field = "minionSkillStatSet", control = "mainSkillMinionSkillStatSet" },
}

-- A dropdown entry as the window shows it (some lists hold plain text).
local function entryLabel(entry)
	local label = type(entry) == "table" and entry.label or entry
	return label and StripEscapes(tostring(label)) or nil
end

-- The main skill as the side bar shows it: each control it shows, and the choices of those that
-- offer more than one. nil without skill groups.
local function mainSkill(build)
	if not build.skillsTab.socketGroupList[1] then
		return nil
	end
	local controls = build.controls
	-- What every frame does before drawing the side bar
	build:RefreshSkillSelectControls(controls, build.mainSocketGroup, "")
	local groupList = controls.mainSocketGroup
	local selected = { group = groupList.selIndex, groupLabel = entryLabel(groupList.list[groupList.selIndex]) }
	local choices = { }
	for _, shown in ipairs(MAIN_SKILL_CONTROLS) do
		local control = controls[shown.control]
		if control.shown == true then
			if shown.number then
				selected[shown.field] = tonumber(control.buf)
			else
				selected[shown.field] = entryLabel(control.list[control.selIndex])
				if #control.list > 1 then
					local labels = { }
					for _, entry in ipairs(control.list) do
						t_insert(labels, entryLabel(entry))
					end
					choices[shown.field] = T.Array(labels)
				end
			end
		end
	end
	selected.choices = T.Object(choices)
	return selected
end

-- The group a client names in the active skill set: by position, or by the label the group list
-- shows. Fails saying which to give.
local function findGroup(tab, ref)
	local entries = { }
	for index, group in ipairs(tab.socketGroupList) do
		t_insert(entries, { key = index, label = group.displayLabel or "" })
	end
	return T.FindEntry(entries, ref, "skill group", "position")
end

-- The Skills tab as skills_get reports it.
local function skillsState(build)
	local tab = build.skillsTab
	local groups = { }
	for index, group in ipairs(tab.socketGroupList) do
		t_insert(groups, describeGroup(build, group, index))
	end
	return {
		skillSet = { id = tab.activeSkillSetId, title = setTitle(tab.skillSets[tab.activeSkillSetId]) },
		skillSets = skillSets(tab),
		mainSkill = mainSkill(build),
		groups = T.Array(groups),
		warnings = skillWarnings(build),
	}
end

-- A group's entry in skillsState without its position and whether it is the main one, which the main skill says.
local function groupItself(entry)
	local group = copyTable(entry, true)
	group.index, group.main, group.forcedActive = nil, nil, nil
	return group
end

-- What changed in the Skills tab since a state (skillsState) with these groups, for skills_set: each group that is new or
-- changed, whole; one that only moved, by position and label; the ones deleted, by label. Groups are told apart as the
-- tab's own tables; in another skill set all of them are others, so they are compared by position.
-- Repeating the whole tab made every change cost about 2,500 tokens.
local function skillsDifference(build, before, groupsBefore, otherSet)
	local after = skillsState(build)
	local changed, deleted, entryBefore, stays = { }, { }, { }, { }
	for index, group in ipairs(groupsBefore) do
		entryBefore[group] = before.groups[index]
	end
	for index, group in ipairs(build.skillsTab.socketGroupList) do
		local entry, was = after.groups[index], entryBefore[group] or (otherSet and before.groups[index])
		stays[group] = true
		if not was or not T.Same(groupItself(was), groupItself(entry)) then
			t_insert(changed, entry)
		elseif was.index ~= index then
			t_insert(changed, { index = index, label = entry.label })
		end
	end
	for index, group in ipairs(groupsBefore) do
		if not otherSet and not stays[group] then
			t_insert(deleted, before.groups[index].label)
		end
	end
	return {
		skillSet = after.skillSet,
		skillSets = not T.Same(before.skillSets, after.skillSets) and after.skillSets or nil,
		mainSkill = not T.Same(before.mainSkill, after.mainSkill) and after.mainSkill or nil,
		changedGroups = T.Array(changed),
		deletedGroups = deleted[1] and T.Array(deleted) or nil,
		warnings = after.warnings,
	}
end

-- Measured on 8 real builds: the result is 2.5 to 8.4 KB (the largest, 18 groups with 64 gems), and
-- one group's details at most 0.3 KB, so the default size limit holds without paging.
T.Tool {
	name = "skills_get",
	title = "Read the Skills tab",
	description = "Reads the Skills tab of the open build, in the active skill set: every skill group in order (position, the "
		.. "label the group list shows, enabled, included in Full DPS, the weapon sets it is used in (1 to 3), whether Path of Building adds it itself "
		.. "from an item, a passive or the default attack, and whether it is the main skill) with its gems (name, level, quality, "
		.. "enabled, count, support, Path of Building's error for a name it cannot place, and 'inactive' for a gem that "
		.. "does nothing, with the reason the group's tooltip gives, if any). Also the skill sets, the main skill as the side bar shows it (with the choices of each list that "
		.. "offers more than one), and the limits Path of Building only warns about (more than 5 supports in a group, lineage "
		.. "supports, more skill groups than allowed; a support superseded by another of its family or a better version shows "
		.. "on the gem, as 'inactive' with that reason). 'supportRoom' is how many more supports of each attribute the character "
		.. "can take, at 5 of it each. 'details' adds one group's tooltip text.",
	readOnly = true,
	idempotent = true,
	input = {
		details = { type = { "integer", "string" }, description = "A group, by position or label: also give its tooltip text, as the window shows when hovering it." },
	},
	run = function(args)
		local build = T.Build()
		-- A change not yet calculated (a group just pasted or deleted) would leave the groups and the
		-- side bar out of step until the next frame.
		build:ProcessBuildFlag()
		local tab = build.skillsTab
		local details
		if args.details ~= nil then
			local index = findGroup(tab, args.details)
			details = {
				group = index,
				lines = T.TooltipLines(function(tooltip)
					tab:AddSocketGroupTooltip(tooltip, tab.socketGroupList[index])
				end),
			}
		end
		local result = skillsState(build)
		result.details = details
		result.supportRoom = T.SupportRoom(build)
		return result
	end,
}

-- The gems the gem selector offers (it leaves out skills only items or passives grant, gems above
-- the character's level when gem levels follow it, and support types the Skills tab hides).
-- selector: one of this tab's to ask, when there are many gems to ask about.
local function offeredGem(tab, gemData, selector)
	selector = selector or new("GemSelectControl"):GemSelectControl(nil, { 0, 0, 0, 0 }, tab, 1, function() end)
	return selector.gems["Default:" .. gemData.id] ~= nil and selector:FilterSupport(gemData.id, gemData)
end

-- Up to ten gem names that share the most words, or the start of a word, with a name.
local function closeGemNames(tab, name)
	local words = { }
	for word in name:lower():gmatch("%w+") do
		if #word > 2 then
			t_insert(words, word)
		end
	end
	local scored = { }
	for _, data in pairs(tab.build.data.gems) do
		local lower = data.name:lower()
		local score = 0
		for _, word in ipairs(words) do
			if lower:find(word, 1, true) then
				score = score + 2
			elseif lower:find(word:sub(1, 5), 1, true) then
				score = score + 1
			end
		end
		if score > 0 then
			t_insert(scored, { name = data.name, score = score })
		end
	end
	t_sort(scored, function(a, b)
		return a.score > b.score or (a.score == b.score and a.name < b.name)
	end)
	local names = { }
	for i = 1, m_min(10, #scored) do
		t_insert(names, scored[i].name)
	end
	return names
end

-- The gem a name gives, through the Skills tab's own search (exact name first, then abbreviations),
-- among those the gem selector offers. Otherwise fail with Path of Building's message and close names.
local function resolveGem(tab, name, where)
	local err, gemData = tab:FindSkillGem(name)
	if gemData then
		if not offeredGem(tab, gemData) then
			T.Fail("%s: the gem selector does not offer %s (a skill only an item or passive grants, a gem above the "
				.. "character's level, or a support type the Skills tab hides).", where, gemData.name)
		end
		return gemData
	end
	local close = closeGemNames(tab, name)
	T.Fail("%s: %s.%s", where, err, close[1] and (" Close names: " .. t_concat(close, ", ") .. ".") or "")
end

-- The gem slot controls' corruption choices, as the window lists them.
local CORRUPTION = { "Not Corrupted", "+1 to Gem Level", "Corrupted", "-1 to Gem Level" }

-- Whether a gem grants a skill of its own: what the window's count and corruption controls need.
local function grantsActiveSkill(gemData)
	for index, grantedEffect in ipairs(gemData and gemData.grantedEffectList or { }) do
		if not grantedEffect.support and not grantedEffect.hideFromSideBar and (not grantedEffect.hasGlobalEffect or index <= 2) then
			return true
		end
	end
	return false
end

-- A planned copy of a gem: what the checks need to know about it.
local function plannedGem(gemData, generated)
	local grantedEffect = gemData and gemData.grantedEffect
	local list = gemData and gemData.grantedEffectList or { }
	return {
		name = gemData and gemData.name,
		recognised = gemData ~= nil,
		active = grantsActiveSkill(gemData),
		fromItemOrTree = grantedEffect and (grantedEffect.fromItem or grantedEffect.fromTree),
		-- The Vaal effect checkboxes show for each of the gem's first two skills that is not a support.
		effects = gemData and gemData.vaalGem and { list[1] and not list[1].support, list[2] and not list[2].support } or { },
		generated = generated,
	}
end

-- A planned copy of a skill set's groups (the active one, or the one a set action makes active), so
-- every change is checked, one after another, before anything changes. After a set action changes the
-- active set, the groups Path of Building adds itself are only settled once that set is calculated.
local function plannedGroups(groupList, activeSetChanges)
	local groups = { }
	for _, group in ipairs(groupList) do
		local planned = {
			label = group.displayLabel or group.label or "",
			real = group,
			generated = group.source ~= nil,
			unsettled = activeSetChanges and group.source ~= nil,
			gems = { },
		}
		for index, gem in ipairs(group.gemList) do
			local item = plannedGem(gem.gemData, index == 1 and planned.generated)
			item.name = gem.nameSpec
			item.fromItemOrTree = item.fromItemOrTree or gem.fromItem or gem.fromTree
			t_insert(planned.gems, item)
		end
		t_insert(groups, planned)
	end
	return groups
end

local function findPlanned(list, ref, what, by, where)
	if ref == nil then
		T.Fail("%s: say which %s ('%s': its position or %s).", where, what, what == "gem" and "gem" or "group", by)
	end
	local entries = { }
	for index, item in ipairs(list) do
		t_insert(entries, { key = index, label = item.label or item.name or "" })
	end
	return T.FindEntry(entries, ref, what, "position", where .. ": ")
end

-- The count box takes up to 5 characters.
local COUNT_BOX_LIMIT = 5

-- Check a gem's fields against what its slot's controls allow: a generated group's first gem has
-- them disabled; count and corruption show only for gems that grant a skill (corruption not for
-- skills from items or passives); the Vaal effect checkboxes only for Vaal gems.
local function checkGemFields(gem, fields, where)
	if gem.generated then
		for _, field in ipairs({ "name", "level", "quality", "enabled", "count" }) do
			if fields[field] ~= nil then
				T.Fail("%s: Path of Building adds this gem itself; the window does not let its %s change.", where, field)
			end
		end
	end
	if fields.enabled ~= nil and not gem.recognised then
		T.Fail("%s: Path of Building does not recognise this gem; give it a gem it knows first.", where)
	end
	if fields.count ~= nil then
		if not gem.active then
			T.Fail("%s: a support gem has no count (only a gem that grants a skill has one).", where)
		elseif #tostring(fields.count) > COUNT_BOX_LIMIT then
			T.Fail("%s: the count box takes %d characters.", where, COUNT_BOX_LIMIT)
		end
	end
	if fields.corruption ~= nil and (not gem.active or gem.fromItemOrTree) then
		T.Fail("%s: the window offers corruption only for skill gems.", where)
	end
	if fields.firstEffect ~= nil and not gem.effects[1] then
		T.Fail("%s: the gem has no first effect checkbox (only Vaal gems have them).", where)
	end
	if fields.secondEffect ~= nil and not gem.effects[2] then
		T.Fail("%s: the gem has no second effect checkbox (only Vaal gems have them).", where)
	end
end

local tick = T.Tick

-- Change a gem the way its slot's controls do. Returns whether anything changed.
local function setGemFields(tab, index, fields)
	local slot = tab.gemSlots[index]
	local gem = tab.displayGroup.gemList[index]
	local changed = false
	local function text(control, value)
		if tonumber(control.buf) ~= value then
			control:SetText(tostring(value), true)
			changed = true
		end
	end
	if fields.level ~= nil then
		text(slot.level, fields.level)
	end
	if fields.quality ~= nil then
		text(slot.quality, fields.quality)
	end
	if fields.count ~= nil then
		text(slot.count, fields.count)
	end
	if fields.enabled ~= nil then
		changed = tick(slot.enabled, fields.enabled) or changed
	end
	if fields.corruption ~= nil then
		local choice = isValueInArray(CORRUPTION, fields.corruption)
		if tab:GetCorruptIndex(gem) ~= choice then
			slot.corruptLevel.selIndex = choice
			slot.corruptLevel.selFunc(choice, slot.corruptLevel.list[choice])
			changed = true
		end
	end
	if fields.firstEffect ~= nil then
		changed = tick(slot.enableGlobal1, fields.firstEffect) or changed
	end
	if fields.secondEffect ~= nil then
		changed = tick(slot.enableGlobal2, fields.secondEffect) or changed
	end
	return changed
end

-- Choose a gem in a slot as picking it in the gem selector does.
local function chooseGem(tab, index, gemData)
	tab:UpdateGemSlots()
	local control = tab.gemSlots[index].nameSpec
	control.gemChangeFunc(gemData.id, true, false, true)
	control:SetText(gemData.name)
end

-- Show a group in the Skills tab, as clicking it in the group list does.
local function selectGroup(tab, index)
	local list = tab.controls.groupList
	list.selIndex = index
	list.selValue = tab.socketGroupList[index]
	tab:SetDisplayGroup(list.selValue)
end

-- Tick the displayed group's weapon set checkboxes as clicks do, adding sets before removing any so
-- that the window never refuses a step for leaving none. Returns whether anything changed.
local function setWeaponSets(tab, wanted)
	local changed = false
	local states = { false, false, false }
	for _, set in ipairs(wanted) do
		states[set] = true
	end
	for _, pass in ipairs({ true, false }) do
		for set = 1, tab.build.itemsTab:GetWeaponSetCount() do
			if states[set] == pass and (tab.displayGroup["set" .. set] and true or false) ~= pass then
				changed = tick(tab.controls["set" .. set .. "Enabled"], pass) or changed
			end
		end
	end
	return changed
end

-- How skills_set changes groups and gems. Each action checks a request against the planned copy of
-- the groups and changes the copy (plan), then makes the change with the window's controls (apply,
-- which returns whether anything changed). step.index is the group's position at that point.
local GROUP_ACTIONS = {
	add = {
		plan = function(tab, groups, step, where)
			local group = { label = step.request.label or "", gems = { } }
			step.gems = { }
			for gemIndex, fields in ipairs(step.request.gems or { }) do
				local gemWhere = s_format("%s gems[%d]", where, gemIndex - 1)
				local gemData = resolveGem(tab, fields.name, gemWhere)
				local gem = plannedGem(gemData, false)
				checkGemFields(gem, fields, gemWhere)
				t_insert(group.gems, gem)
				t_insert(step.gems, { data = gemData, fields = fields })
			end
			t_insert(groups, group)
			step.index = #groups
		end,
		apply = function(tab, step)
			tab.controls.groupList.controls.new.onClick()
			if step.request.label then
				tab.controls.groupLabel:SetText(step.request.label, true)
			end
			if step.request.weaponSets then
				setWeaponSets(tab, step.request.weaponSets)
			end
			for index, gem in ipairs(step.gems) do
				chooseGem(tab, index, gem.data)
				setGemFields(tab, index, gem.fields)
			end
			return true
		end,
	},
	edit = {
		plan = function(tab, groups, step, where)
			local request, group = step.request, groups[step.index]
			-- A group's weapon sets follow a weapon in its slot: the window disables them.
			if request.weaponSets and group.real and tab:IsSocketGroupWeaponSetLocked(group.real) then
				local current = groupWeaponSets(tab, group.real)
				local same = #request.weaponSets == #current
				for i, set in ipairs(request.weaponSets) do
					same = same and current[i] == set
				end
				if not same then
					T.Fail("%s: this group's weapon sets follow the weapon that grants it; the window does not let them change.", where)
				end
			end
			if request.moveTo then
				if request.moveTo > #groups then
					T.Fail("%s: there are %d groups; moveTo must be 1 to %d.", where, #groups, #groups)
				end
				t_insert(groups, request.moveTo, t_remove(groups, step.index))
			end
			if request.label then
				group.label = request.label
			end
		end,
		apply = function(tab, step)
			local request, controls, group = step.request, tab.controls, tab.displayGroup
			local changed = false
			if request.label and request.label ~= (group.label or "") then
				controls.groupLabel:SetText(request.label, true)
				changed = true
			end
			if request.groupEnabled ~= nil then
				changed = tick(controls.groupEnabled, request.groupEnabled) or changed
			end
			if request.includeInFullDPS ~= nil then
				changed = tick(controls.includeInFullDPS, request.includeInFullDPS) or changed
			end
			if request.weaponSets and not tab:IsSocketGroupWeaponSetLocked(group) then
				changed = setWeaponSets(tab, request.weaponSets) or changed
			end
			if request.moveTo and request.moveTo ~= step.index then
				-- As the group list does when a drag ends
				local list = controls.groupList
				t_insert(list.list, request.moveTo, t_remove(list.list, step.index))
				list:OnOrderChange(step.index, request.moveTo)
				list.selValue = nil
				changed = true
			end
			return changed
		end,
	},
	delete = {
		plan = function(tab, groups, step, where)
			if groups[step.index].generated then
				T.Fail("%s: Path of Building adds this group itself (from an item, a passive or the default attack); the window does not let it be deleted.", where)
			end
			t_remove(groups, step.index)
		end,
		apply = function(tab, step)
			-- The confirmation names the group by the label the calculation gives it
			tab.build:ProcessBuildFlag()
			tab.controls.groupList:OnSelDelete(step.index, tab.displayGroup)
			local popup = main.popups[1]
			if popup and popup.title == "Delete Socket Group" then
				for _, control in pairs(popup.controls) do
					if control.label == "Delete" and control.onClick then
						control.onClick()
					end
				end
			end
			return true
		end,
	},
	add_gem = {
		plan = function(tab, groups, step, where)
			local group = groups[step.index]
			step.gemData = resolveGem(tab, step.request.name or "", where)
			local gem = plannedGem(step.gemData, false)
			checkGemFields(gem, step.request, where)
			t_insert(group.gems, gem)
			step.gemIndex = #group.gems
		end,
		apply = function(tab, step)
			chooseGem(tab, step.gemIndex, step.gemData)
			setGemFields(tab, step.gemIndex, step.request)
			return true
		end,
	},
	edit_gem = {
		plan = function(tab, groups, step, where)
			local group = groups[step.index]
			step.gemIndex = findPlanned(group.gems, step.request.gem, "gem", "name", where)
			local gem = group.gems[step.gemIndex]
			if step.request.name then
				if gem.generated then
					T.Fail("%s: Path of Building adds this gem itself; the window does not let its name change.", where)
				end
				-- The other fields apply to the new gem
				step.gemData = resolveGem(tab, step.request.name, where)
				gem = plannedGem(step.gemData, false)
				group.gems[step.gemIndex] = gem
			end
			checkGemFields(gem, step.request, where)
		end,
		apply = function(tab, step)
			local changed = false
			if step.gemData and tab.displayGroup.gemList[step.gemIndex].gemId ~= step.gemData.id then
				chooseGem(tab, step.gemIndex, step.gemData)
				changed = true
			end
			tab:UpdateGemSlots()
			return setGemFields(tab, step.gemIndex, step.request) or changed
		end,
	},
	delete_gem = {
		plan = function(tab, groups, step, where)
			local group = groups[step.index]
			step.gemIndex = findPlanned(group.gems, step.request.gem, "gem", "name", where)
			if group.gems[step.gemIndex].generated then
				T.Fail("%s: Path of Building adds this gem itself; the window does not let it be removed.", where)
			end
			t_remove(group.gems, step.gemIndex)
		end,
		apply = function(tab, step)
			tab:UpdateGemSlots()
			tab.gemSlots[step.gemIndex].delete.onClick()
			return true
		end,
	},
}

local GEM_FIELDS = {
	name = { type = "string", maxLength = 100, description = "Gem name, as the gem selector finds it (exact name, or an abbreviation)." },
	level = { type = "integer", minimum = 1, maximum = 99, description = "Gem level." },
	quality = { type = "integer", minimum = 0, maximum = 99, description = "Gem quality." },
	count = { type = "number", minimum = 0.01, maximum = 99999, description = "How many of this skill (gems that grant a skill)." },
	enabled = { type = "boolean", description = "Enabled, as the gem's checkbox." },
	corruption = { type = "string", enum = CORRUPTION, description = "Corruption, as the gem's dropdown (skill gems)." },
	firstEffect = { type = "boolean", description = "Vaal gems: enable the first skill." },
	secondEffect = { type = "boolean", description = "Vaal gems: enable the second skill." },
}

local groupChangeProperties = { }
for key, schema in pairs(GEM_FIELDS) do
	groupChangeProperties[key] = schema
end
groupChangeProperties.action = { type = "string", enum = { "add", "edit", "delete", "add_gem", "edit_gem", "delete_gem" }, description = "What to do." }
groupChangeProperties.group = { type = { "integer", "string" }, description = "The group, by position (as skills_get lists them) or label; not for add." }
groupChangeProperties.gem = { type = { "integer", "string" }, description = "edit_gem, delete_gem: the gem, by position in its group or name." }
groupChangeProperties.label = { type = "string", maxLength = 50, description = "add, edit: the group's label." }
groupChangeProperties.groupEnabled = { type = "boolean", description = "edit: the group's Enabled checkbox." }
groupChangeProperties.includeInFullDPS = { type = "boolean", description = "edit: Include in Full DPS." }
groupChangeProperties.weaponSets = { type = "array", minItems = 1, maxItems = 3, items = { type = "integer", minimum = 1, maximum = 3 }, description = "add, edit: the weapon sets the group is used in, for example [1], [2] or [1, 2]; set 3 only when the build has 'Gain an additional Weapon Set'." }
groupChangeProperties.moveTo = { type = "integer", minimum = 1, description = "edit: move the group to this position, as dragging it in the list." }
groupChangeProperties.gems = { type = "array", maxItems = 12, items = { type = "object", properties = GEM_FIELDS, required = { "name" }, additionalProperties = false },
	description = "add: the group's gems, in order." }

-- Check every group and gem change, one after another, against a planned copy of the groups.
-- Returns the steps to run. Fails, before anything changes, at the first wrong one.
local function planGroupChanges(tab, requests, groupList, activeSetChanges)
	local groups = plannedGroups(groupList, activeSetChanges)
	local steps = { }
	for n, request in ipairs(requests) do
		local where = s_format("groups[%d] (%s)", n - 1, request.action)
		local step = { request = request, action = GROUP_ACTIONS[request.action] }
		-- The Set 3 checkbox shows only when the build has a third weapon set
		if request.weaponSets and isValueInArray(request.weaponSets, 3) and tab.build.itemsTab:GetWeaponSetCount() < 3 then
			T.Fail("%s: the build has no weapon set 3; Path of Building offers it only with 'Gain an additional Weapon Set'.", where)
		end
		if request.action ~= "add" then
			step.index = findPlanned(groups, request.group, "skill group", "label", where)
			if groups[step.index].unsettled then
				T.Fail("%s: Path of Building adds this group itself, and settles such groups only once the set the set action "
					.. "makes active is calculated. Change it in a second call.", where)
			end
		end
		step.action.plan(tab, groups, step, where)
		t_insert(steps, step)
	end
	return steps, groups
end

-- What Path of Building did with the weapon sets a change asked for, where it differs (a skill that
-- reserves Spirit is put in every set; a set whose weapons cannot use the skill is left out).
local function weaponSetNotes(tab, steps)
	local notes = { }
	for _, step in ipairs(steps) do
		local wanted = step.request.weaponSets
		local group = step.group
		if wanted and group then
			local asked = { }
			for _, set in ipairs(wanted) do
				asked[set] = true
			end
			local put = groupWeaponSets(tab, group)
			local same = true
			for set = 1, tab.build.itemsTab:GetWeaponSetCount() do
				same = same and (asked[set] or false) == (group["set" .. set] or false)
			end
			if not same then
				local index = isValueInArray(tab.socketGroupList, group)
				t_insert(notes, s_format("Path of Building put group %s ('%s') in weapon set%s %s, not as asked: %s.",
					tostring(index), StripEscapes(group.displayLabel or ""), #put > 1 and "s" or "", t_concat(put, ", "),
					group.forcedBoth and "the skill reserves Spirit in all weapon sets"
						or tab:IsSocketGroupWeaponSetLocked(group) and "its weapon sets follow the weapon that grants it"
						or "the weapons in the other set cannot use the skill"))
			end
		end
	end
	return notes
end


-- What the side bar's choices write on the main skill's gem.
local MAIN_SKILL_GEM_KEYS = { "statSet", "skillPart", "skillStageCount", "skillMineCount", "skillMinion", "skillMinionCalcs",
	"skillMinionItemSet", "skillMinionItemSetCalcs", "nameSpec", "skillMinionSkill", "skillMinionSkillStatSetIndexLookup" }

-- What the side bar's choices can change, to put back if a later choice is not offered.
local function saveMainSkill(build)
	local saved = { mainSocketGroup = build.mainSocketGroup, modFlag = build.modFlag, groups = { } }
	for _, group in ipairs(build.skillsTab.socketGroupList) do
		local gems = { }
		for _, gem in ipairs(group.gemList) do
			local copy = { }
			for _, key in ipairs(MAIN_SKILL_GEM_KEYS) do
				copy[key] = type(gem[key]) == "table" and copyTable(gem[key]) or gem[key]
			end
			gems[gem] = copy
		end
		saved.groups[group] = { mainActiveSkill = group.mainActiveSkill, gems = gems }
	end
	return saved
end

local function restoreMainSkill(build, saved)
	build.mainSocketGroup = saved.mainSocketGroup
	for group, groupSaved in pairs(saved.groups) do
		group.mainActiveSkill = groupSaved.mainActiveSkill
		for gem, copy in pairs(groupSaved.gems) do
			for _, key in ipairs(MAIN_SKILL_GEM_KEYS) do
				gem[key] = copy[key]
			end
		end
	end
	build.buildFlag = true
	build:ProcessBuildFlag()
	build.modFlag = saved.modFlag
end

-- The entry of a side bar list a client names: by position, or by the label shown. A list's
-- placeholder (such as "<No spectres in build>") is not a choice.
local function findChoice(control, ref, field)
	local entries = { }
	for index, entry in ipairs(control.list) do
		local label = entryLabel(entry)
		if not (type(entry) == "string" and label:match("^<.*>$")) then
			t_insert(entries, { key = index, label = label })
		end
	end
	return T.FindEntry(entries, ref, field .. " choice", "position", "mainSkill." .. field .. ": ")
end

-- Make the main skill choices as picks in the side bar do, top to bottom; each list is refreshed as
-- every frame does before the next is read. If a choice is not offered, the earlier ones are put
-- back before failing. Returns whether anything changed.
local function setMainSkill(build, fields, groupIndex)
	local controls = build.controls
	local saved = saveMainSkill(build)
	local changed = false
	-- A pick in a list, as the side bar's dropdown does it
	local function pick(control, index)
		if control.selIndex ~= index then
			control.selIndex = index
			control.selFunc(index, control.list[index])
			changed = true
		end
	end
	local function refresh()
		build:ProcessBuildFlag()
		build:RefreshSkillSelectControls(controls, build.mainSocketGroup, "")
	end
	local ok, err = pcall(function()
		if groupIndex then
			refresh()
			pick(controls.mainSocketGroup, groupIndex)
		end
		for _, shown in ipairs(MAIN_SKILL_CONTROLS) do
			local value = fields[shown.field]
			if value ~= nil then
				refresh()
				local control = controls[shown.control]
				if control.shown ~= true then
					T.Fail("mainSkill.%s: the side bar does not show it for this skill.", shown.field)
				end
				if shown.number then
					if tonumber(control.buf) ~= value then
						control:SetText(tostring(value), true)
						changed = true
					end
				else
					local index = findChoice(control, value, shown.field)
					if control.enabled == false and index ~= control.selIndex then
						T.Fail("mainSkill.%s: the side bar does not let it change.", shown.field)
					end
					pick(control, index)
				end
			end
		end
	end)
	if not ok then
		restoreMainSkill(build, saved)
		error(err, 0)
	end
	return changed
end

local function skillSetTitle(tab, id)
	return setTitle(tab.skillSets[id])
end

-- The skill set a client names, by id or title (or the active one, where that is the default).
-- Fails saying which to give.
local function findSkillSet(tab, ref, verb, activeByDefault)
	if ref == nil then
		if activeByDefault then
			return tab.activeSkillSetId
		end
		T.Fail("Say which skill set to %s ('set.target': its id or title).", verb)
	end
	return T.FindSetId(tab.skillSetOrderList, function(id)
		return skillSetTitle(tab, id)
	end, ref, "skill set", "set: ")
end

-- Check a skill set request before anything changes. Returns its plan: the groups of the set it will
-- leave active, and run(), which acts as the set selector and the Manage dialog do and returns what
-- was done, or nil when nothing changed.
local function planSkillSetAction(tab, request)
	local service = new("SkillsSetService"):SkillsSetService(tab)
	local action = request.action
	if action == "new" then
		local name = T.CheckSetTitle(request.name)
		return { groups = { }, changesActive = true, run = function()
			service:NewSkillSet(name)
			return s_format("Created skill set '%s' (id %d); it is now the active set.", name, tab.activeSkillSetId)
		end }
	elseif action == "copy" then
		local id = findSkillSet(tab, request.target, "copy", true)
		local source = skillSetTitle(tab, id)
		local name = T.CopyTitle(source, request.name)
		return { groups = tab.skillSets[id].socketGroupList, changesActive = true, run = function()
			service:CopySkillSet(id, name)
			return s_format("Copied skill set '%s' to '%s' (id %d); the copy is now the active set.", source, name, tab.activeSkillSetId)
		end }
	elseif action == "rename" then
		local id = findSkillSet(tab, request.target, "rename", true)
		local old = skillSetTitle(tab, id)
		local name = T.CheckSetTitle(request.name)
		return { groups = tab.socketGroupList, run = function()
			if tab.skillSets[id].title == name then
				return nil
			end
			service:RenameSkillSet(id, name)
			return s_format("Renamed skill set '%s' to '%s'.", old, name)
		end }
	elseif action == "delete" then
		local id = findSkillSet(tab, request.target, "delete")
		local title = skillSetTitle(tab, id)
		if #tab.skillSetOrderList == 1 then
			T.Fail("'%s' is the last skill set and a build always keeps one; create or copy another set first.", title)
		end
		local orderIndex, nextActive = T.AfterDelete(tab.skillSetOrderList, id, tab.activeSkillSetId)
		return { groups = tab.skillSets[nextActive].socketGroupList, changesActive = nextActive ~= tab.activeSkillSetId, run = function()
			service:DeleteSkillSet(id, orderIndex)
			return s_format("Deleted skill set '%s'; '%s' is the active set.", title, skillSetTitle(tab, tab.activeSkillSetId))
		end }
	elseif action == "switch" then
		local id = findSkillSet(tab, request.target, "switch to")
		return { groups = tab.skillSets[id].socketGroupList, changesActive = id ~= tab.activeSkillSetId, run = function()
			if id == tab.activeSkillSetId then
				return nil
			end
			-- As the set selector does
			tab:SetActiveSkillSet(id)
			tab:AddUndoState()
			return s_format("'%s' is now the active skill set.", skillSetTitle(tab, id))
		end }
	end
end

local SET_INPUT = {
	type = "object",
	description = "A skill set action, run first, so the group and main skill changes apply to the set it leaves active.",
	properties = {
		action = { type = "string", enum = { "switch", "new", "copy", "rename", "delete" }, description = "What to do." },
		target = { type = { "integer", "string" }, description = "The set, by id or title (skills_get lists them); copy and rename default to the active set." },
		name = { type = "string", description = "The title for a new, copied or renamed set." },
	},
	required = { "action" },
	additionalProperties = false,
}

local MAIN_SKILL_INPUT = {
	type = "object",
	description = "The main skill, as the side bar's lists choose it (each by position or the label shown; the lists depend on the "
		.. "choices above them). In a call that also changes groups, only 'group' can be given.",
	properties = {
		group = { type = { "integer", "string" }, description = "The main skill group, by position or label." },
		activeSkill = { type = { "integer", "string" }, description = "The group's active skill." },
		statSet = { type = { "integer", "string" }, description = "The skill's stat set." },
		part = { type = { "integer", "string" }, description = "The skill part." },
		stages = { type = "integer", minimum = 0, maximum = 9999999, description = "Stages." },
		mines = { type = "integer", minimum = 0, maximum = 9999999, description = "Active mines." },
		minion = { type = { "integer", "string" }, description = "The minion." },
		minionSkill = { type = { "integer", "string" }, description = "The minion's skill." },
		minionSkillStatSet = { type = { "integer", "string" }, description = "The minion skill's stat set." },
	},
	additionalProperties = false,
}

-- At most the whole Skills tab, as skills_get returns it (2.5 to 8.4 KB on 8 real builds), when a call makes another skill
-- set active, so the default size limit holds with the side bar stats that moved.
T.Tool {
	name = "skills_set",
	title = "Change skill sets, groups, gems and the main skill",
	description = "Skill sets: 'set' switches the active set, creates one, copies one with its groups (both make the new set "
		.. "active), renames or deletes one (never the last), as the set selector and the Manage dialog do; name a set by id or "
		.. "title, and give the id when two share a title. Titles are not blank and at most " .. T.SET_TITLE_LIMIT .. " bytes. The set action runs first, "
		.. "so the group and main skill changes apply to the set it leaves active, and it is checked with them before anything "
		.. "changes; the groups Path of Building adds itself (from items, passives, the default attack) settle only once a set "
		.. "made active is calculated, so a call that changes the active set cannot change them or make them the main group. "
		.. "Groups: changes the skill groups and gems of the open build's active skill set with the Skills tab's own controls, "
		.. "one change after another ('groups'): add a group (as the New button, with a label, weapon sets and its gems), edit "
		.. "one (label, Enabled, Include in Full DPS, weapon sets, move to a position as dragging it), delete one (answering the "
		.. "window's confirmation), add, edit (gem, level, quality, count, enabled, corruption, the Vaal effect checkboxes) or "
		.. "delete a gem. Name groups by position or label and gems by position or name; gem names go through the gem selector's "
		.. "own search, which also takes abbreviations, among the gems it offers; an ambiguous or unknown name is refused with "
		.. "close names. What the window does not allow is refused too: deleting or changing the first gem of a group Path of "
		.. "Building adds itself (from an item, a passive or the default attack), weapon sets of a group that follows its "
		.. "weapon. Every group and gem change is checked first: one wrong change refuses the whole call before anything changes. Where Path "
		.. "of Building puts a group in other weapon sets than asked (a skill that reserves Spirit goes in both; a set whose "
		.. "weapons cannot use the skill is left out) the result's 'note' says so. Limits Path of Building only warns about "
		.. "(5 supports, lineage supports, skill groups) are allowed and listed in 'warnings'. What the game would not allow is "
		.. "done as asked and listed too: 'blocked' for what the call brings about, 'alreadyBlocked' for what was so before. 'mainSkill' picks the main skill "
		.. "as the side bar's lists do (group, active skill, stat set, part, stages, mines, minion, minion skill and its stat "
		.. "set; each by position or the label shown, as skills_get lists the choices), after the group changes; a choice the "
		.. "side bar does not offer (or two with the same label) refuses it, and the earlier main skill choices are put back. In a "
		.. "call that changes groups, only the main group can be chosen, by its position; the same in a call with a set action. The "
		.. "result says only what changed, and skills_get reads the rest: 'changedGroups' has each new or changed group whole, as "
		.. "skills_get gives it, and one that only moved by position and label; 'deletedGroups' the labels of those gone; the main "
		.. "skill when it was chosen or changed; and the side bar stats that moved.",
	destructive = true,
	modifies = true,
	usesDialog = true,
	input = {
		groups = { type = "array", maxItems = 30, items = { type = "object", properties = groupChangeProperties, required = { "action" }, additionalProperties = false },
			description = "Changes to make, one after another." },
		mainSkill = MAIN_SKILL_INPUT,
		set = SET_INPUT,
	},
	run = function(args, ctx)
		local build = T.Build()
		build:ProcessBuildFlag()
		local tab = build.skillsTab
		local requests = args.groups or { }
		local mainRequest = args.mainSkill
		if not requests[1] and not mainRequest and not args.set then
			T.Fail("Give the changes to make ('set', 'groups' or 'mainSkill'); skills_get lists the sets, the groups and the main skill's choices.")
		end
		if (requests[1] or args.set) and mainRequest then
			for key in pairs(mainRequest) do
				if key ~= "group" then
					T.Fail("In a call that changes skill sets or groups, only the main group can be chosen ('mainSkill.group'): the "
						.. "side bar's other lists follow the changed groups. Choose '%s' in a second call.", key)
				end
			end
			-- The side bar names a group by the label the calculation gives it, which a changed group only gets then
			if type(mainRequest.group) == "string" then
				T.Fail("In a call that changes skill sets or groups, give the main group by its position ('mainSkill.group').")
			end
		end
		local before, groupsBefore, setBefore = skillsState(build), copyTable(tab.socketGroupList, true), tab.activeSkillSetId
		local lacked = T.BuildProblems(build)
		-- Everything is checked before anything changes: the set action, then the group changes against
		-- the groups of the set it leaves active, then the main group.
		local setPlan = args.set and planSkillSetAction(tab, args.set)
		local steps, groupsAfter = planGroupChanges(tab, requests, setPlan and setPlan.groups or tab.socketGroupList, setPlan and setPlan.changesActive)
		local mainGroup = mainRequest and mainRequest.group ~= nil and findPlanned(groupsAfter, mainRequest.group, "skill group", "label", "mainSkill") or nil
		if mainGroup and groupsAfter[mainGroup].unsettled then
			T.Fail("mainSkill: Path of Building adds this group itself, and settles such groups only once the set the set action "
				.. "makes active is calculated. Choose it in a second call.")
		end
		local setChange = setPlan and setPlan.run()
		if setChange then
			ctx:Changed()
		end
		for _, step in ipairs(steps) do
			if step.request.action ~= "add" then
				selectGroup(tab, step.index)
			end
			if step.action.apply(tab, step) then
				ctx:Changed()
			end
			step.group = tab.displayGroup
		end
		if mainRequest and setMainSkill(build, mainRequest, mainGroup) then
			ctx:Changed()
		end
		build:ProcessBuildFlag()
		local blocked, already = T.NewProblems(lacked, T.BuildProblems(build))
		local result = skillsDifference(build, before, groupsBefore, tab.activeSkillSetId ~= setBefore)
		result.blocked = blocked[1] and T.Array(blocked) or nil
		result.alreadyBlocked = already[1] and T.Array(already) or nil
		if mainRequest then
			result.mainSkill = mainSkill(build)
		end
		result.setChange = setChange or nil
		local notes = weaponSetNotes(tab, steps)
		result.note = notes[1] and t_concat(notes, " ") or nil
		return result
	end,
}

-- A group's gems as they are, to put back after each turn of the gem selector's calculation, which
-- places each candidate in the slot in turn and writes on the gems while calculating (a replaced
-- gem's skill part, minion, stages).
local function saveGroupGems(group)
	local saved = { count = #group.gemList, gems = { }, displayGemList = group.displayGemList }
	for index, gem in ipairs(group.gemList) do
		saved.gems[index] = { gem = gem, fields = copyTable(gem, true) }
	end
	return saved
end

local function restoreGroupGems(group, saved)
	for index = #group.gemList, saved.count + 1, -1 do
		group.gemList[index] = nil
	end
	for index, item in ipairs(saved.gems) do
		group.gemList[index] = item.gem
		for key in pairs(item.gem) do
			if item.fields[key] == nil then
				item.gem[key] = nil
			end
		end
		for key, value in pairs(item.fields) do
			item.gem[key] = value
		end
	end
	group.displayGemList = saved.displayGemList
end

-- The stat to rank by: one of the Skills tab's "Sort gems by DPS" choices, by the label shown or the
-- output field; by default the one the tab has selected.
local function rankStat(tab, ref)
	local list = tab.controls.sortGemsByDPSFieldControl.list
	if ref == nil then
		for _, entry in ipairs(list) do
			if entry.type == tab.sortGemsByDPSField then
				return entry
			end
		end
		return list[1]
	end
	local entries = { }
	for index, entry in ipairs(list) do
		if entry.type:lower() == ref:lower() then
			return entry
		end
		t_insert(entries, { key = index, label = entry.label })
	end
	return list[T.FindEntry(entries, ref, "stat", "position", "stat: ")]
end

-- The gem slot a client names in a group: by position or name. prefix: put before a failure message.
local function findGem(group, ref, prefix)
	local entries = { }
	for index, gem in ipairs(group.gemList) do
		t_insert(entries, { key = index, label = gem.nameSpec })
	end
	return T.FindEntry(entries, ref, "gem", "position", prefix or "gem: ")
end

-- The group a tool works on: the one asked for, or the main skill's.
local function groupAsked(build, ref)
	local tab = build.skillsTab
	if not tab.socketGroupList[1] then
		T.Fail("The active skill set has no skill groups; add one with skills_set first.")
	end
	local groupIndex = ref ~= nil and findGroup(tab, ref) or build.mainSocketGroup
	local group = tab.socketGroupList[groupIndex]
	if not group then
		T.Fail("The main skill points at no group; give 'group' (skills_get lists them).")
	end
	return groupIndex, group
end

-- The gem selector's search box takes only these characters.
local SEARCH_CHARACTERS = "[^ %a':%-]"

-- Measured on 8 real builds, headless: 115 to 323 candidates take 0.3 to 2.1 s of calculation, and a
-- page of 25 is at most 2.8 KB. In the window the calculation is spread over frames, 50 ms at a time,
-- so it takes longer; the time limit leaves room for that.
local RANK_TIMEOUT_SECONDS = 120

local MINION_NOTE = "The build has a minion: as the gem selector does, the values are the minion's Combined DPS."

T.Tool {
	name = "skills_rank_supports",
	title = "Rank gems for a skill group",
	description = "Ranks the gems that would most improve a skill group, as the Skills tab's gem selector does with \"Sort gems "
		.. "by DPS\": each candidate (the supports that can apply to the group's skills, and skill gems with effects on the whole "
		.. "build) is placed in a new gem slot of the group, or in place of 'gem', and the build calculated with it. The gems the "
		.. "game allows come first, then the selector's order (supports that apply first, then by value). 'stat' is one of the "
		.. "selector's sort choices (Full DPS, "
		.. "Combined DPS, Hit DPS, Average Hit, DoT DPS, Bleed DPS, Ignite DPS, Poison DPS, Effective Hit Pool; default the one "
		.. "the Skills tab has selected); in a build with a minion, every choice but Full DPS ranks by the minion's Combined DPS, "
		.. "as the selector does; the values are the build's, so for a group that is not the main skill (nor counted in Full "
		.. "DPS) they only show its effects on the build, and the result's 'note' says so. 'search' narrows the candidates as the selector's search box does (part of a name, or tags "
		.. "such as ':fire' or ':-aura'). The calculation runs a few candidates per frame, so the window keeps responding: about "
		.. "0.3 to 2 seconds of calculation for 100 to 300 candidates, longer in the window. If the build changes meanwhile (in "
		.. "the window or through this server), the ranking stops and says to run it again. The build is left as it was. The "
		.. "result: the group, the gem replaced, the stat and its current value, 'room' (supports that still fit, by attribute), "
		.. "and the candidates with the value each would give, the change, and why the game would not allow one ('blocked'), in pages. "
		.. "For the best set of supports of a skill use skills_best_supports.",
	readOnly = true,
	idempotent = true,
	input = {
		group = { type = { "integer", "string" }, description = "The skill group, by position or label (default: the main skill's group)." },
		gem = { type = { "integer", "string" }, description = "The gem to replace, by position in the group or name (default: a new slot; needed when the skill has 5 supports)." },
		stat = { type = "string", maxLength = 50, description = "What to rank by: a 'Sort gems by DPS' choice, as the Skills tab shows it." },
		search = { type = "string", maxLength = 100, description = "The gem selector's search: part of a name, or tags such as ':fire'." },
		limit = T.PageArgs(25).limit,
		offset = T.PageArgs(25).offset,
	},
	run = function(args)
		local build = T.Build()
		build:ProcessBuildFlag()
		local tab = build.skillsTab
		local groupIndex, group = groupAsked(build, args.group)
		local slot, replaces = #group.gemList + 1
		if args.gem ~= nil then
			slot = findGem(group, args.gem)
			if slot == 1 and group.source then
				T.Fail("gem: Path of Building adds this gem itself; the window does not let it be replaced. Rank for a new slot instead.")
			end
			replaces = group.gemList[slot].nameSpec
		end
		local replaced = args.gem ~= nil and group.gemList[slot] or nil
		local blockedOf, room, supports = T.SupportRules(build, group, replaced and { replaced })
		if not replaced and #supports >= 5 then
			T.Fail("%s has %d support gems (%s), and a skill takes at most 5. Give 'gem', the one to replace.",
				group.displayLabel, #supports, t_concat(supports, ", "))
		end
		local stat = rankStat(tab, args.stat)
		-- As the search box filters what is typed
		local search = (args.search or ""):gsub(SEARCH_CHARACTERS, "")
		local skillSetId = tab.activeSkillSetId
		return T.Defer(function(resolve)
			local revision = build.outputRevision
			local saved = saveGroupGems(group)
			local selector = new("GemSelectControl"):GemSelectControl(nil, { 0, 0, 0, 0 }, tab, slot, function() end)
			-- The Spirit left unreserved with each candidate. A calculation of Full DPS alone does not give it, so the gems
			-- that reserve some are calculated once more.
			local spirit = { }
			local calculate = selector.CalcOutputWithThisGem
			function selector:CalcOutputWithThisGem(calcFunc, gemData, useFullDPS, options)
				local output, gem = calculate(self, calcFunc, gemData, useFullDPS, options)
				local whole = output
				local level = gemData.grantedEffect.levels[1]
				if not output.SpiritUnreserved and level and level.spiritReservationFlat then
					local wholeOptions = copyTable(options)
					wholeOptions.fullDPSOnly = false
					whole = calculate(self, calcFunc, gemData, false, wholeOptions)
				end
				spirit[gemData] = whole.SpiritUnreserved
				return output, gem
			end
			-- The selector works on the group the Skills tab shows and the stat it sorts by: they are
			-- set for each of its turns only, and the group's gems are put back at the end of every
			-- turn, so between frames the window and the build are as they were.
			local function asSelector(fn)
				local shown, field = tab.displayGroup, tab.sortGemsByDPSField
				tab.displayGroup, tab.sortGemsByDPSField = group, stat.type
				local ok, err = pcall(fn)
				tab.displayGroup, tab.sortGemsByDPSField = shown, field
				restoreGroupGems(group, saved)
				if not ok then
					error(err, 0)
				end
			end
			local candidates = { }
			asSelector(function()
				selector:UpdateSortCache()
				selector:BuildList(search)
				local listed = { }
				for _, gemId in ipairs(selector.list) do
					listed[gemId] = true
				end
				for _, gemId in ipairs(selector.sortCache.pendingGems) do
					if listed[gemId] then
						t_insert(candidates, gemId)
					end
				end
				selector.sortCache.pendingGems = candidates
			end)
			local builder = coroutine.create(function()
				selector:DPSBuilder()
			end)
			return function()
				-- Another build opened (the build object is reused), the set or group changed, or a
				-- change waiting for the next frame's calculation: the numbers would not hold.
				if main.mode ~= "BUILD" or build.skillsTab ~= tab or tab.activeSkillSetId ~= skillSetId
					or not isValueInArray(tab.socketGroupList, group) or build.buildFlag or build.outputRevision ~= revision then
					T.Fail("The build changed while the ranking ran; run it again.")
				end
				asSelector(function()
					local resumed, err = coroutine.resume(builder)
					if not resumed then
						error(err, 0)
					end
				end)
				if coroutine.status(builder) ~= "dead" then
					return
				end
				T.Settle(resolve, function()
					local sortCache = selector.sortCache
					local base = sortCache.baseDPS
					local gems = { }
					for _, gemId in ipairs(candidates) do
						local gemData = selector.gems[gemId]
						local value = sortCache.dps[gemId]
						local blocked, attribute = blockedOf(gemData, spirit[gemData])
						t_insert(gems, {
							name = gemData.name,
							attribute = attribute,
							blocked = blocked,
							canSupport = sortCache.canSupport[gemId] or nil,
							value = value,
							change = value - base,
							percent = base ~= 0 and m_floor((value - base) / base * 10000 + 0.5) / 100 or nil,
						})
					end
					-- Those the game allows first, then the selector's order: supports that apply, then by value, then name
					t_sort(gems, function(a, b)
						if (a.blocked == nil) ~= (b.blocked == nil) then
							return a.blocked == nil
						end
						if (a.canSupport or false) ~= (b.canSupport or false) then
							return a.canSupport or false
						end
						return a.value > b.value or (a.value == b.value and a.name < b.name)
					end)
					local page, paging = T.Page(gems, args, 25)
					local notes = { }
					-- As the selector does, the values are the build's: those of the main skill, or of the groups
					-- counted in Full DPS.
					local counted = groupIndex == build.mainSocketGroup or (stat.type == "FullDPS" and group.includeInFullDPS)
					if not counted then
						t_insert(notes, s_format("This group is not the main skill%s, so a gem in it changes the values only "
							.. "through its effects on the build; make the group the main skill (skills_set mainSkill.group) to "
							.. "rank for its own damage.", stat.type == "FullDPS" and " nor counted in Full DPS" or ""))
					end
					if stat.type ~= "FullDPS" and build.calcsTab.mainOutput.Minion ~= nil then
						t_insert(notes, MINION_NOTE)
					end
					return {
						group = groupIndex,
						groupLabel = group.displayLabel,
						replaces = replaces,
						room = room,
						stat = { label = stat.label, field = stat.type, current = base },
						note = notes[1] and t_concat(notes, " ") or nil,
						search = search ~= "" and search or nil,
						gems = page,
						page = paging,
					}
				end)
			end
		end, RANK_TIMEOUT_SECONDS)
	end,
}

-- The spectre and beast libraries, as the Manage Spectres... and Manage Beasts... buttons open them
-- (buildMode:OpenSpectreLibrary): the monsters a build's Spectre and Companion skills choose from.
local MINION_LIBRARIES = {
	spectre = { list = "spectreList", title = "Spectre Library", word = "spectre", plural = "spectres" },
	beast = { list = "beastList", title = "Beast Library", word = "beast", plural = "beasts" },
}

-- The Spectre Library's monster type checkboxes, in the order shown.
local MONSTER_TYPES = { "Beast", "Humanoid", "Eldritch", "Construct", "Demon", "Undead" }

-- The libraries' search mode and sort dropdowns, as the window lists them (the sorts without "Sort by ").
local MINION_SEARCH_MODES = { "Names", "Skills", "Both" }
local MINION_SORTS = { "Names", "Life + ES", "Life", "Energy Shield", "Attack Speed", "Base Damage", "Companion Reservation",
	"Spectre Reservation", "Fire Resistance", "Cold Resistance", "Lightning Resistance", "Chaos Resistance", "Total Resistance",
	"Movement Speed" }

-- The library's stats panel shows a monster at this gem level unless the Gem Level box is changed.
local LIBRARY_GEM_LEVEL = 20

-- Open a library as its button does; returns the dialog's controls.
local function openMinionLibrary(build, library)
	build:OpenSpectreLibrary(library)
	local popup = main.popups[1]
	if not popup or popup.title ~= MINION_LIBRARIES[library].title then
		T.Fail("Path of Building did not open the %s.", MINION_LIBRARIES[library].title)
	end
	return popup.controls
end

-- Pick an entry of one of the library's dropdowns by its label, as a click does.
local function pickLibraryChoice(dropDown, label)
	local index = isValueInArray(dropDown.list, label)
	if not index then
		T.Fail("The library offers no '%s' choice.", label)
	end
	dropDown:SetSel(index)
end

-- A monster as the library shows it, picked in a list of the dialog (as a click does): its row's tooltip
-- (reservations, category, multipliers, resistances, damage, speeds, skills, where it spawns) and the
-- stats panel's values at the Gem Level box's level.
local function describeLibraryMonster(controls, listControl, index, inBuild)
	local id = listControl.list[index]
	listControl:SelectIndex(index)
	local lines = T.TooltipLines(function(tooltip)
		function tooltip:CheckForUpdate()
			return true
		end
		listControl:AddValueTooltip(tooltip, index, id)
	end)
	-- The first line is the name
	t_remove(lines, 1)
	return {
		id = id,
		name = listControl.data.minions[id].name,
		inBuild = inBuild or nil,
		life = controls.lifeLabel.lifeValue,
		energyShield = controls.energyshieldLabel.energyShieldValue,
		armour = controls.armourLabel.armourValue,
		evasion = controls.evasionLabel.evasionValue,
		block = controls.blockLabel.blockValue,
		tooltip = lines,
	}
end

-- A page of the monsters a list of the dialog shows, described as the library shows them.
local function libraryPage(controls, listControl, args, defaultLimit, maxLimit)
	local indices = { }
	for index = 1, #listControl.list do
		indices[index] = index
	end
	local page, paging = T.Page(indices, args, defaultLimit, maxLimit)
	local monsters = { }
	for _, index in ipairs(page) do
		local inBuild = isValueInArray(controls.list.list, listControl.list[index]) ~= nil
		t_insert(monsters, describeLibraryMonster(controls, listControl, index, inBuild))
	end
	return T.Array(monsters), paging
end

-- The monster a client names among those a list of the dialog holds: by id, or by name ignoring case.
-- Fails saying which to give: the ids of monsters that share the name, or close names.
local function findLibraryMonster(minions, ids, ref, missing)
	local function plain(text)
		return StripEscapes(tostring(text)):lower():match("^%s*(.-)%s*$")
	end
	local found = { }
	for index, id in ipairs(ids) do
		if id == ref then
			return index
		elseif plain(minions[id].name) == plain(ref) then
			t_insert(found, index)
		end
	end
	if #found == 1 then
		return found[1]
	elseif found[1] then
		local which = { }
		for _, index in ipairs(found) do
			local minion = minions[ids[index]]
			local spawn = minion.spawnLocation and minion.spawnLocation[1]
			t_insert(which, s_format("'%s' (%s%s)", ids[index], minion.monsterCategory or "?", spawn and (", spawns in " .. spawn) or ""))
		end
		T.Fail("Several monsters are called '%s': %s. Give the id of the one meant.", ref, t_concat(which, "; "))
	end
	local words = { }
	for word in plain(ref):gmatch("[%w']+") do
		if #word > 2 then
			t_insert(words, word)
		end
	end
	local scored, seen = { }, { }
	for _, id in ipairs(ids) do
		local name = minions[id].name
		local score = 0
		for _, word in ipairs(words) do
			if name:lower():find(word, 1, true) then
				score = score + 1
			end
		end
		if score > 0 and not seen[name] then
			seen[name] = true
			t_insert(scored, { name = name, score = score })
		end
	end
	t_sort(scored, function(a, b)
		return a.score > b.score or (a.score == b.score and a.name < b.name)
	end)
	local close = { }
	for i = 1, m_min(10, #scored) do
		t_insert(close, scored[i].name)
	end
	T.Fail("%s%s", missing, close[1] and (" Close names: " .. t_concat(close, ", ") .. ".") or "")
end

-- The build's monsters in a library, by name.
local function libraryNames(build, library)
	local names = { }
	for _, id in ipairs(build[MINION_LIBRARIES[library].list]) do
		t_insert(names, build.data.minions[id].name)
	end
	return T.Array(names)
end

-- Measured headless on every monster the libraries offer (617 spectres, 35 recommended; 191 beasts, 40
-- recommended): a monster is 0.35 to 0.8 KB with its tooltip, a page of 20 at most 12.7 KB (14.5 KB for
-- the 20 largest together) and a page of 50 at most 34 KB. A build's libraries hold a few monsters.
local MINIONS_MAX_BYTES = 40 * 1024

-- Fail unless a call's arguments go with its action.
local function checkMinionArguments(args)
	local action = args.action
	if action ~= "search" then
		for _, key in ipairs({ "search", "searchMode", "types", "showAll", "sort" }) do
			if args[key] ~= nil then
				T.Fail("'%s' is for search.", key)
			end
		end
	end
	local changes = action == "add" or action == "remove"
	if changes ~= (args.monsters ~= nil) then
		T.Fail(changes and s_format("Give the monsters to %s ('monsters': names or ids).", action) or "'monsters' is for add and remove.")
	end
	if changes and (args.gemLevel or args.limit or args.offset) then
		T.Fail("'gemLevel', 'limit' and 'offset' are for list and search.")
	end
	if action ~= "list" and not args.library then
		T.Fail("Say which library ('library': spectre or beast).")
	end
end

-- Set a library dialog's filters, sort and Gem Level as the search asks; returns the search box's text.
local function filterLibrary(controls, args)
	local source = controls.source
	if args.types then
		if args.library == "beast" then
			T.Fail("The Beast Library offers only beasts; 'types' is for the spectre library.")
		end
		for _, monsterType in ipairs(MONSTER_TYPES) do
			T.Tick(controls["sortMonsterCheckbox" .. monsterType], isValueInArray(args.types, monsterType) ~= nil)
		end
	end
	if args.showAll then
		T.Tick(controls.sortMonsterCheckboxShowAll, true)
	end
	if args.searchMode then
		pickLibraryChoice(source.controls.searchModeDropDown, args.searchMode)
	end
	if args.sort then
		pickLibraryChoice(source.controls.sortModeDropDown, "Sort by " .. args.sort)
	end
	-- As the search box filters what is typed
	local search = (args.search or ""):gsub("%c", "")
	if search ~= "" then
		source.controls.searchText:SetText(search, true)
	end
	if args.gemLevel then
		controls.minionGemLevel:SetText(tostring(args.gemLevel), true)
	end
	return search
end

-- Add monsters to the dialog's copy of the library, among every monster it offers, recommended or not; returns their names.
local function addMonsters(build, controls, library, refs)
	local info, done = MINION_LIBRARIES[library], { }
	T.Tick(controls.sortMonsterCheckboxShowAll, true)
	local source = controls.source
	for n, ref in ipairs(refs) do
		local where = s_format("monsters[%d]: ", n - 1)
		local index = findLibraryMonster(build.data.minions, source.list, ref, s_format("%sThe %s offers no monster '%s'%s.",
			where, info.title, ref, library == "beast" and " (it offers only beasts)" or ""))
		source:SelectIndex(index)
		local id = source.selValue
		if not source.controls.add.enabled() then
			T.Fail("%s%s is already in the build's %s library.", where, build.data.minions[id].name, info.word)
		end
		source.controls.add.onClick()
		t_insert(done, build.data.minions[id].name)
	end
	return done
end

-- Take monsters out of the dialog's copy of the library; returns their names.
local function removeMonsters(build, controls, library, refs)
	local info, inBuild, done = MINION_LIBRARIES[library], controls.list, { }
	for n, ref in ipairs(refs) do
		local where = s_format("monsters[%d]: ", n - 1)
		local names = { }
		for _, id in ipairs(inBuild.list) do
			t_insert(names, build.data.minions[id].name)
		end
		local index = findLibraryMonster(build.data.minions, inBuild.list, ref, s_format("%s'%s' is not in the build's %s library%s.",
			where, ref, info.word, names[1] and (" (it has " .. t_concat(names, ", ") .. ")") or ", which is empty"))
		inBuild:SelectIndex(index)
		t_insert(done, build.data.minions[inBuild.selValue].name)
		inBuild.controls.delete.onClick()
	end
	return done
end

-- Change the build's library as the dialog's Add and Remove buttons and its Save do: nothing changes until Save.
local function changeLibrary(build, args, ctx)
	local library = args.library
	local info, adding = MINION_LIBRARIES[library], args.action == "add"
	local controls = openMinionLibrary(build, library)
	local done = (adding and addMonsters or removeMonsters)(build, controls, library, args.monsters)
	controls.save.onClick()
	ctx:Changed()
	return {
		library = library,
		done = s_format("%s %s %s the %s library.", adding and "Added" or "Removed", t_concat(done, ", "), adding and "to" or "from", info.word),
		[info.plural] = libraryNames(build, library),
	}
end

-- skills_minions' actions: each takes the build, the arguments and the call's ctx, and returns the result.
local MINION_ACTIONS = { add = changeLibrary, remove = changeLibrary }

function MINION_ACTIONS.list(build, args)
	local result = { gemLevel = args.gemLevel or LIBRARY_GEM_LEVEL }
	for _, name in ipairs({ "spectre", "beast" }) do
		if not args.library or args.library == name then
			local controls = openMinionLibrary(build, name)
			if args.gemLevel then
				controls.minionGemLevel:SetText(tostring(args.gemLevel), true)
			end
			local monsters, paging = libraryPage(controls, controls.list, args, 20, 50)
			controls.cancel.onClick()
			result[MINION_LIBRARIES[name].plural] = { monsters = monsters, page = paging }
		end
	end
	return result
end

function MINION_ACTIONS.search(build, args)
	local library = args.library
	local controls = openMinionLibrary(build, library)
	local source = controls.source
	local search = filterLibrary(controls, args)
	local monsters, paging = libraryPage(controls, source, args, 20, 50)
	controls.cancel.onClick()
	return {
		library = library,
		search = search ~= "" and search or nil,
		searchMode = MINION_SEARCH_MODES[source.controls.searchModeDropDown.selIndex],
		types = library == "spectre" and T.Array(args.types or MONSTER_TYPES) or nil,
		showAll = args.showAll or false,
		sort = args.sort or MINION_SORTS[1],
		gemLevel = args.gemLevel or LIBRARY_GEM_LEVEL,
		monsters = monsters,
		page = paging,
	}
end

T.Tool {
	name = "skills_minions",
	title = "Manage the spectre and beast libraries",
	description = "The spectre and beast libraries, as the Manage Spectres... and Manage Beasts... buttons open them: the monsters "
		.. "the build's Spectre and Companion skills choose from (pick one for the main skill with skills_set mainSkill.minion). "
		.. "'list' reads the build's spectres and beasts (or one 'library'). 'search' lists the monsters a library offers, as its "
		.. "dialog filters them: 'search' text in names, skills or both ('searchMode'), the monster types shown (spectre library "
		.. "only; the beast library offers only beasts), 'showAll' (as the Show All checkbox: by default only the monsters Path "
		.. "of Building recommends), and the sort dropdown's order. Each monster comes with what the library shows: its row's "
		.. "tooltip (reservations, category, life and other multipliers, resistances, base damage, attack and movement speed, "
		.. "skills, where it spawns) and the stats panel's life, energy shield, armour, evasion and block at 'gemLevel' (the "
		.. "Gem Level box, default " .. LIBRARY_GEM_LEVEL .. "), in pages. 'add' and 'remove' change the build's library with "
		.. "the dialog's Add and Remove buttons and its Save; name monsters by name or by id (several monsters share a name: "
		.. "give the id then). Every monster is checked on the dialog's copy of the library before Save, so one unknown, "
		.. "one already in the library or one not in it refuses the whole call before anything changes. 'add' finds every "
		.. "monster the library offers, recommended or not. A Spectre or Companion skill whose monster is removed is left as "
		.. "Path of Building leaves it. The result of add and remove is the library after the change, with the side bar stats "
		.. "that moved.",
	destructive = true,
	modifies = true,
	usesDialog = true,
	maxBytes = MINIONS_MAX_BYTES,
	input = {
		action = { type = "string", enum = { "list", "search", "add", "remove" }, description = "What to do." },
		library = { type = "string", enum = { "spectre", "beast" }, description = "The library: spectre or beast (list: default both; search, add, remove: required)." },
		monsters = { type = "array", minItems = 1, maxItems = 20, items = { type = "string", minLength = 1, maxLength = 200 },
			description = "add, remove: the monsters, by name or id, one after another." },
		search = { type = "string", maxLength = 100, description = "search: the search box's text (part of a name, or of a skill's name)." },
		searchMode = { type = "string", enum = MINION_SEARCH_MODES, description = "search: what the search box matches (default Names)." },
		types = { type = "array", minItems = 1, maxItems = #MONSTER_TYPES, items = { type = "string", enum = MONSTER_TYPES },
			description = "search, spectre library: the monster types to show (default all)." },
		showAll = { type = "boolean", description = "search: show every monster the library offers, not only those Path of Building recommends (default false)." },
		sort = { type = "string", enum = MINION_SORTS, description = "search: the sort dropdown's order (default Names)." },
		gemLevel = { type = "integer", minimum = 1, maximum = 999, description = "list, search: the Gem Level box, for the stats panel's values (default " .. LIBRARY_GEM_LEVEL .. ")." },
		limit = T.PageArgs(20, 50).limit,
		offset = T.PageArgs(20, 50).offset,
	},
	required = { "action" },
	run = function(args, ctx)
		local build = T.Build()
		build:ProcessBuildFlag()
		checkMinionArguments(args)
		return MINION_ACTIONS[args.action](build, args, ctx)
	end,
}

-- simulate's part of the Skills tab: group and gem changes, and another skill to measure by. Both are tried on a stand-in
-- for the build, with a Skills tab of its own, on which the program makes its complete calculation with the changes made
-- as skills_set makes them; the build and the window stay as they are.

-- A copy of a schema without its descriptions.
local function undescribed(schema)
	local copy = { }
	for key, value in pairs(schema) do
		if key ~= "description" then
			copy[key] = type(value) == "table" and undescribed(value) or value
		end
	end
	return copy
end

-- The fields are skills_set's, which describes them: repeating that here would add 2 KB to the tool list.
local MEASURE_BY = MAIN_SKILL_INPUT.properties
T.SIMULATE_SKILLS_INPUT = {
	groups = {
		type = "array", maxItems = 30,
		items = { type = "object", properties = undescribed(groupChangeProperties), required = { "action" }, additionalProperties = false },
		description = "Changes to groups and gems to try, as skills_set's 'groups' takes them (skills_set describes the fields).",
	},
	mainSkill = {
		type = "object",
		properties = undescribed({ group = MEASURE_BY.group, activeSkill = MEASURE_BY.activeSkill, statSet = MEASURE_BY.statSet, part = MEASURE_BY.part }),
		additionalProperties = false,
		description = "The skill to measure by, before and after the changes, without switching to it. 'group' is its position once "
			.. "the group changes are made (a group just added is the last) or the label it has now; without it, the main skill's group.",
	},
}

-- The build as a calculation may change it: a Skills tab of its own and its own copy of the few things a calculation
-- writes. Everything else is the build's.
local function standInBuild(build)
	local standIn = setmetatable({ modFlag = false, buildFlag = false }, { __index = build })
	-- It calculates when asked, and has no loadouts to keep in step
	standIn.ProcessBuildFlag = function() end
	standIn.SyncLoadouts = function() end
	-- Side bar lists of its own for RefreshSkillSelectControls, made as it asks for them, and no warnings line
	standIn.controls = setmetatable({ warnings = false }, { __index = function(controls, name)
		controls[name] = new("DropDownControl"):DropDownControl(nil, { 0, 0, 0, 0 }, { })
		return controls[name]
	end })
	-- A full calculation replaces what the build exports
	standIn.partyTab = setmetatable({ enableExportBuffs = false }, { __index = build.partyTab })
	standIn.itemsTab = setmetatable({ }, { __index = build.itemsTab })
	-- mainEnv is false until the first pass, since a calculation writes warnings into it
	standIn.calcsTab = setmetatable({ build = standIn, input = copyTable(build.calcsTab.input, true), mainEnv = false }, { __index = build.calcsTab })
	local tab = new("SkillsTab"):SkillsTab(standIn)
	-- The tab's plain values: the default gem level and quality, the support types shown
	for key, value in pairs(build.skillsTab) do
		if type(value) ~= "table" and type(value) ~= "function" then
			tab[key] = value
		end
	end
	standIn.skillsTab = tab
	tab:RestoreUndoState(build.skillsTab:CreateUndoState())
	-- An undo state's gems share their tables of choices with the build's: a stat set chosen here changed the build
	for _, group in ipairs(tab.socketGroupList) do
		for _, gem in ipairs(group.gemList) do
			for key, value in pairs(gem) do
				if type(value) == "table" and (key:match("^statSet") or key:match("^skillMinionSkillStatSet")) then
					gem[key] = copyTable(value)
				end
			end
		end
	end
	return standIn
end

local function mainGem(group)
	return group.displaySkillList[group.mainActiveSkill or 1].activeEffect.srcInstance
end

-- How the side bar's Active Skill, Stat Set and Skill Part lists write a choice on the group and its skill's gem.
local SIDE_BAR_WRITES = {
	activeSkill = function(group, index)
		group.mainActiveSkill = index
	end,
	statSet = function(group, index, entry)
		local gem = mainGem(group)
		gem.statSet = gem.statSet or { }
		gem.statSet[entry.grantedEffectId] = index
	end,
	part = function(group, index)
		mainGem(group).skillPart = index
	end,
}

-- The entry of a list with the label picked on another stand-in: at its position there when that has the label (two
-- skills can share a name), else the first that has it.
local function samePick(control, picked)
	if entryLabel(control.list[picked.index]) == picked.label then
		return picked.index
	end
	for index, entry in ipairs(control.list) do
		if entryLabel(entry) == picked.label then
			return index
		end
	end
end

-- Make the Active Skill, Stat Set and Skill Part choices on a stand-in, top to bottom, each list refreshed before it is
-- read, as setMainSkill does. choices is what simulate was asked for, refused as skills_set refuses it; with 'same', the
-- picks made on the other stand-in, a choice the lists do not offer is left as the group has it. Returns the picks made
-- and the fields not offered.
local function pickChoices(standIn, choices, same)
	local picked, missing = { }, { }
	for _, shown in ipairs(MAIN_SKILL_CONTROLS) do
		local field, write = shown.field, SIDE_BAR_WRITES[shown.field]
		if write and choices[field] ~= nil then
			standIn:RefreshSkillSelectControls(standIn.controls, standIn.mainSocketGroup, "")
			local control, index = standIn.controls[shown.control], nil
			if not same then
				if control.shown ~= true then
					T.Fail("mainSkill.%s: the side bar does not show it for this skill.", field)
				end
				index = findChoice(control, choices[field], field)
				if control.enabled == false and index ~= control.selIndex then
					T.Fail("mainSkill.%s: the side bar does not let it change.", field)
				end
			elseif control.shown == true and same[field] then
				index = samePick(control, same[field])
			end
			if index then
				picked[field] = { index = index, label = entryLabel(control.list[index]) }
				write(standIn.skillsTab.socketGroupList[standIn.mainSocketGroup], index, control.list[index])
			else
				t_insert(missing, field)
				-- The choices below are those of the skill asked for
				if field == "activeSkill" then
					break
				end
			end
		end
	end
	return picked, missing
end

-- The program's complete calculation of a stand-in, with the weapon sets settled as when the build recalculates, and the
-- side bar choices made after a first pass has filled their lists (pickChoices). Returns its calculator and base output,
-- and what pickChoices returns.
local function calculate(standIn, choices, same)
	local calcs, tab = standIn.calcsTab.calcs, standIn.skillsTab
	local function pass()
		-- As before each recalculation of the build: the cache knows a skill by its name and place, not by its gems, stat set or part
		wipeGlobalCache()
		standIn.calcsTab.mainEnv = calcs.buildOutput(standIn, "MAIN")
		return standIn.calcsTab.mainEnv
	end
	local env = pass()
	local picked, missing = pickChoices(standIn, choices or { }, same)
	if next(picked) then
		env = pass()
	end
	if tab:ReconcileSocketGroupWeaponSets(env) then
		tab:CacheSocketGroupWeaponSetValidity(pass())
	end
	local calcFunc, base = calcs.getMiscCalculator(standIn)
	return calcFunc, base, picked, missing
end

-- Delete the displayed group as the group list does once the user confirms. It deletes an empty group without asking,
-- and the gems are counted again, against Path of Building's group limit. (skills_set answers the confirmation dialog,
-- and simulate also runs while the user has one open.)
local function deleteGroup(tab, index)
	local group = tab.displayGroup
	wipeTable(group.gemList)
	tab.controls.groupList:OnSelDelete(index, group)
	tab:SetDisplayGroup()
end

-- Run fn with the program-wide tables a calculation writes put aside, and put them back after, also when it fails:
-- GlobalCache knows a skill by its name and place, not by its build, and GlobalGemAssignments counts the build's gems.
function T.Apart(fn)
	local cached = GlobalCache.cachedData
	local counts = copyTable(GlobalGemAssignments, true)
	GlobalCache.cachedData = { }
	for mode in pairs(cached) do
		GlobalCache.cachedData[mode] = { }
	end
	local done, a, b, c = pcall(fn)
	GlobalCache.cachedData = cached
	wipeTable(GlobalGemAssignments)
	for name, count in pairs(counts) do
		GlobalGemAssignments[name] = count
	end
	if not done then
		error(a, 0)
	end
	return a, b, c
end

-- simulate's group and gem changes (request.groups, as skills_set takes them) and skill to measure by (request.mainSkill),
-- tried on a stand-in; call it inside T.Apart. Returns build (the stand-in), calcFunc (its calculator), base (what
-- "before" is, or nil for the build's own), simulated (what the result says was done) and notes.
function T.SimulateSkills(build, request)
	local standIn = standInBuild(build)
	local tab = standIn.skillsTab
	local before, groupsBefore = skillsState(build), copyTable(tab.socketGroupList, true)
	local requests, wanted = request.groups or { }, request.mainSkill
	-- Everything is checked before anything is worked out, as skills_set checks it
	local steps, groupsAfter = planGroupChanges(tab, requests, tab.socketGroupList)
	local mainGroup = wanted and wanted.group ~= nil and findPlanned(groupsAfter, wanted.group, "skill group", "label", "mainSkill") or nil
	-- The groups the steps change
	local touched = { }
	for _, step in ipairs(steps) do
		if step.request.action ~= "add" then
			selectGroup(tab, step.index)
			touched[tab.displayGroup] = true
		end
		if step.request.action == "delete" then
			deleteGroup(tab, step.index)
		else
			step.action.apply(tab, step)
		end
		step.group = tab.displayGroup
		if step.group then
			touched[step.group] = true
		end
	end
	if mainGroup then
		standIn.mainSocketGroup = mainGroup
	end
	local calcFunc, output, picked = calculate(standIn, wanted)
	local notes = weaponSetNotes(tab, steps)
	-- "before" measured by another skill is the same group, without the changes
	local base
	if wanted then
		local measured = tab.socketGroupList[standIn.mainSocketGroup]
		local was = isValueInArray(groupsBefore, measured)
		if not requests[1] then
			base = output
		elseif was then
			local other = standInBuild(build)
			other.mainSocketGroup = was
			local _, otherOutput, _, missing = calculate(other, wanted, picked)
			base = otherOutput
			if missing[1] then
				t_insert(notes, s_format("\"before\" is the group without the changes, which does not offer the %s asked for: it keeps the group's own.",
					t_concat(missing, " or ")))
			end
		elseif measured then
			t_insert(notes, "The group measured by is one the changes add, so \"before\" is the build as it is, measured by its own main skill.")
		end
	end

	local difference = skillsDifference(standIn, before, groupsBefore)
	local simulated = {
		mainSkill = wanted and mainSkill(standIn) or difference.mainSkill,
		warnings = difference.warnings,
	}
	if requests[1] then
		simulated.changedGroups, simulated.deletedGroups = difference.changedGroups, difference.deletedGroups
		if not wanted then
			-- Whether a group changed is the main one or counted in Full DPS, before or after
			local counted = false
			for index, group in ipairs(groupsBefore) do
				local was = before.groups[index]
				counted = counted or (touched[group] and (was.main or (was.enabled and was.includeInFullDPS)))
			end
			for index, group in ipairs(tab.socketGroupList) do
				counted = counted or (touched[group] and (index == standIn.mainSocketGroup or (group.enabled and group.includeInFullDPS)))
			end
			if not counted then
				t_insert(notes, "None of the groups changed is the main skill or counted in Full DPS, so the numbers only show what "
					.. "they do for the rest of the build. Give 'mainSkill' to measure by one of them.")
			end
		end
	end
	return { build = standIn, calcFunc = calcFunc, base = base, simulated = simulated, notes = notes }
end

------------------------------------------------------------------------------
-- The best set of supports (skills_best_supports)
------------------------------------------------------------------------------

-- The search runs a frame's worth at a time, as the tree planner does.
local SUPPORTS_FRAME_MS = 50
-- New gems are worth getting only for more than this share of what the set gives; for less, the supports the skill has stay.
local WORTH_A_GEM = 0.01

-- What a skill can cost and what pays it, as the calculation's cost warnings pair them (Calcs.lua buildOutput).
local COST_POOLS = { { "Mana", "ManaUnreserved" }, { "Life", "LifeUnreserved" }, { "ES", "EnergyShield" }, { "Rage", "Rage" },
	{ "Ward", "Ward" } }

-- The resources a skill can cost: the name in the output fields (CalcOffence), and in the result.
local COST_NAMES = { { "Mana", "mana" }, { "Life", "life" }, { "ES", "energyShield" }, { "Rage", "rage" }, { "Ward", "ward" },
	{ "Soul", "soul" }, { "ManaPercent", "manaPercent" }, { "LifePercent", "lifePercent" }, { "ESPercent", "energyShieldPercent" },
	{ "WardPercent", "wardPercent" } }

-- What a calculation's skill costs, of the resources it has a cost of.
local function skillCost(output)
	local cost = { }
	for _, resource in ipairs(COST_NAMES) do
		for _, per in ipairs({ "", "PerSecond" }) do
			if output[resource[1] .. per .. "HasCost"] then
				cost[resource[2] .. per] = round(output[resource[1] .. per .. "Cost"] or 0, 1)
			end
		end
	end
	return T.Object(cost)
end

-- How much more 'after' is than 'before', in percent to one decimal; nil when there is nothing to compare with.
local function percentMore(after, before)
	if before ~= 0 then
		return round(100 * (after / before - 1), 1)
	end
end

-- Whether a gem grants a skill of its own, which the group's list of skills then holds.
local function bringsSkill(gemData)
	for _, effect in ipairs(gemData.grantedEffectList) do
		if not effect.support then
			return true
		end
	end
	return false
end

-- The set of supports that gives the most of the stat asked for, among those the character can use, sought on a stand-in
-- for the build (T.SimulateSkills). Call it inside T.Apart; it calls breathe() between calculations, which may yield.
local function bestSupports(build, groupIndex, options, breathe)
	local real = build.skillsTab.socketGroupList[groupIndex]
	local plan = T.SimulateSkills(build, { mainSkill = { group = groupIndex } })
	local standIn, calcFunc, stat = plan.build, plan.calcFunc, options.stat
	local tab = standIn.skillsTab
	local group = tab.socketGroupList[standIn.mainSocketGroup]
	-- The group's skills and the one measured, from an environment of the stand-in: a group that is switched off has none
	-- left in its displaySkillList, as the cost pass rebuilds the other skills with this group not the main one
	local env = standIn.calcsTab.calcs.initEnv(standIn, "CALCULATOR")
	local skills = { }
	for _, skill in ipairs(env.player.activeSkillList) do
		if skill.socketGroup == group then
			t_insert(skills, skill)
		end
	end
	local workable = false
	for _, skill in ipairs(skills) do
		workable = workable or not skill.activeEffect.grantedEffect.cannotBeSupported
	end
	if not workable then
		T.Fail("Skill group %d has no skill that supports can work on.", groupIndex)
	end

	-- The supports the skill has, with their places, and its other gems
	local own, rest, realOwn = { }, { }, { }
	for place, gem in ipairs(group.gemList) do
		local effect = gem.enabled and gem.gemData and gem.gemData.grantedEffect
		if effect and effect.support then
			t_insert(own, { gem = gem, effect = effect, name = gem.nameSpec, place = place, own = true })
			t_insert(realOwn, real.gemList[place])
		else
			t_insert(rest, gem)
		end
	end
	local blockedOf, room = T.SupportRules(build, real, realOwn)

	-- The trials put the other gems first and the supports after them, so that the skill measured keeps its number among
	-- the group's skills. A support that brings it stays, first of the supports.
	local measured = env.player.mainSkill
	local source, order = measured.activeEffect.srcInstance, { }
	for _, skill in ipairs(skills) do
		if isValueInArray(rest, skill.activeEffect.srcInstance) then
			t_insert(order, skill)
		end
	end
	for _, skill in ipairs(skills) do
		if skill.activeEffect.srcInstance == source and not isValueInArray(rest, source) then
			t_insert(order, skill)
		end
	end
	group.mainActiveSkill = isValueInArray(order, measured)

	-- The supports that stay (the one that brings the skill, then those asked for), and those the set may have: of the
	-- others it has, those the game allows beside the rest of the build and that are not avoided
	local kept, usable = { }, { }
	for _, e in ipairs(own) do
		local reasons, attribute = blockedOf(e.gem.gemData)
		e.attribute, e.reasons = attribute, reasons
		local stays = e.gem == source or options.keep[e.place]
		if e.gem == source then
			if options.avoided(e.effect) then
				T.Fail("%s is in both 'keep' and 'avoid' ('avoid' leaves out every tier of it).", e.name)
			end
			t_insert(kept, 1, e)
		elseif stays then
			t_insert(kept, e)
		end
		if stays or not (reasons or options.avoided(e.effect)) then
			t_insert(usable, e)
		end
	end
	local size = options.count or (own[1] and m_min(5, #own) or 5)
	if #kept > size then
		T.Fail("keep: %d supports must stay (with the one that brings the skill), more than the %d the set may have ('count').",
			#kept, size)
	end

	-- The candidates: those the skill has, and every support the gem selector offers that can support one of the group's
	-- skills and has no reason against it (T.SupportRules: attributes, level, a lineage support in use). Spirit and the
	-- skill's cost are held against whole sets.
	local selector = new("GemSelectControl"):GemSelectControl(nil, { 0, 0, 0, 0 }, build.skillsTab, 1, function() end)
	local mine, all = { }, { }
	for _, e in ipairs(usable) do
		mine[e.gem.gemData] = true
		t_insert(all, e)
	end
	for _, gemData in pairs(standIn.data.gems) do
		local effect = gemData.grantedEffect
		if not mine[gemData] and effect.support and not effect.legacy and (options.lineage or not effect.isLineage)
			and not options.avoided(effect) then
			local reasons, attribute = blockedOf(gemData)
			local applies = false
			if not reasons and offeredGem(build.skillsTab, gemData, selector) then
				for _, skill in ipairs(skills) do
					applies = applies or calcLib.canGrantedEffectSupportActiveSkill(effect, skill)
				end
			end
			if applies then
				t_insert(all, { effect = effect, name = gemData.name, attribute = attribute, gem = {
					level = tab:ProcessGemLevel(gemData), quality = tab.defaultGemQuality or 0, count = 1, enabled = true,
					enableGlobal1 = true, enableGlobal2 = true, gemId = gemData.id, nameSpec = gemData.name,
					skillId = gemData.grantedEffectId, corrupted = tab.defaultCorruptionState, corruptLevel = tab.defaultCorruptionLevel,
					gemData = gemData,
					-- What the calculation counts red, green and blue supports by; only a complete calculation sets it itself
					supportEffect = { grantedEffect = effect },
				} })
			end
		end
	end
	-- One order, whatever order pairs gives them
	t_sort(all, function(a, b)
		return a.effect.id < b.effect.id
	end)
	for key, e in ipairs(all) do
		e.key = key
	end

	-- One trial: the value of the stat with a set, and whether the character can pay for it
	local useFullDPS = stat.type == "FullDPS"
	local quick = { nodeAlloc = true, requirementsItems = true, requirementsGems = true, skipEHP = stat.type ~= "TotalEHP",
		fullDPSOnly = useFullDPS }
	local whole = copyTable(quick)
	whole.fullDPSOnly = false
	local shielded = standIn.calcsTab.mainEnv.modDB:Flag(nil, "EnergyShieldProtectsMana")
	local function valueOf(output)
		return useFullDPS and (output.FullDPS or 0) or output.Minion and output.Minion.CombinedDPS or output[stat.type] or 0
	end
	-- How much Spirit a calculation is short of, and how much of the skill's cost
	local function shortOf(output)
		local unpaid = 0
		for _, cost in ipairs(COST_POOLS) do
			if output[cost[1] .. "HasCost"] then
				local pool = (output[cost[2]] or 0) + (cost[1] == "Mana" and shielded and output.EnergyShield or 0)
				unpaid = unpaid + m_max(0, (output[cost[1] .. "Cost"] or 0) - pool)
			end
		end
		return m_max(0, -(output.SpiritUnreserved or 0)), unpaid
	end
	local spiritShort, costShort = shortOf(plan.base)
	group.gemList = rest
	local bare = saveGroupGems(group)
	local tried, low, high = { }, m_huge, -m_huge
	local function trial(set)
		local keys = { }
		for _, e in ipairs(set) do
			t_insert(keys, e.key)
		end
		t_sort(keys)
		local key = t_concat(keys, ",")
		if not tried[key] then
			for _, e in ipairs(set) do
				t_insert(group.gemList, e.gem)
			end
			local output = calcFunc(nil, useFullDPS, quick)
			local value = valueOf(output)
			if useFullDPS then
				output = calcFunc(nil, false, whole)
			end
			restoreGroupGems(group, bare)
			local spirit, unpaid = shortOf(output)
			-- Never more short than the skill is now
			tried[key] = { value = value, allowed = spirit <= spiritShort and unpaid <= costShort }
			low, high = m_min(low, value), m_max(high, value)
			breathe()
		end
		return tried[key]
	end
	local function value(set)
		local result = trial(set)
		return result.allowed and result.value or -m_huge
	end
	local function better(a, b)
		return a > b + (b > -m_huge and m_abs(b) * 1e-9 or 0)
	end

	-- Whether a support may join a set, in place of set[place] when there is one: the number, the categories, the attributes
	local function fits(set, e, place, most)
		if #set - (set[place] and 1 or 0) >= (most or size) then
			return false
		end
		local alike = 0
		for index, other in ipairs(set) do
			if index ~= place then
				if other == e or T.SameCategory(e.effect, other.effect) then
					return false
				end
				if other.attribute == e.attribute then
					alike = alike + 1
				end
			end
		end
		return not (room and e.attribute) or alike < room[e.attribute]
	end
	local function with(set, e, place)
		local list = { }
		for index, other in ipairs(set) do
			list[index] = other
		end
		list[place or #list + 1] = e
		return list
	end

	-- The best support of the pool in each place in turn, an empty one included, until no place has a better one
	local pool = { }
	local function improve(set)
		local top, place, still = value(set), #kept + 1, 0
		while still < m_min(size, #set + 1) - #kept do
			local pick
			for _, e in ipairs(pool) do
				if fits(set, e, place) then
					local list = with(set, e, place)
					local v = value(list)
					if better(v, top) then
						pick, top = list, v
					end
				end
			end
			set, still = pick or set, pick and 1 or still + 1
			place = place < m_min(size, #set + 1) and place + 1 or #kept + 1
		end
		return set, top
	end
	-- What helps beside a set, as one more support or in place of the one of its category: the best of each category
	-- joins the pool. Returns whether any did.
	local function look(set)
		local base, helps = trial(set).value, { }
		for _, e in ipairs(all) do
			local place
			for index, other in ipairs(set) do
				if T.SameCategory(e.effect, other.effect) then
					place = index
				end
			end
			if not isValueInArray(set, e) and not (place and place <= #kept) then
				local v = trial(with(set, e, place)).value
				if better(v, base) then
					t_insert(helps, { e = e, v = v })
				end
			end
		end
		t_sort(helps, function(a, b)
			return a.v > b.v or (a.v == b.v and a.e.key < b.e.key)
		end)
		local more, ofEach = false, { }
		for _, help in ipairs(helps) do
			local lesser = false
			for _, other in ipairs(ofEach) do
				lesser = lesser or T.SameCategory(help.e.effect, other.effect)
			end
			if not lesser then
				t_insert(ofEach, help.e)
				if not isValueInArray(pool, help.e) then
					t_insert(pool, help.e)
					more = true
				end
			end
		end
		return more
	end

	-- From the bare skill: what helps there, then a set built up from that. Some supports only pay beside another one, so
	-- look again beside the set found, while that brings a better one.
	look(kept)
	local best, top = improve(kept)
	while look(best) do
		local was = top
		for _, from in ipairs({ best, kept }) do
			local set, v = improve(from)
			if better(v, top) then
				best, top = set, v
			end
		end
		if not better(top, was) then
			break
		end
	end
	-- And from the supports it has, so that what is found is never worse than they are
	local start = { }
	for _, e in ipairs(kept) do
		t_insert(start, e)
	end
	for _, e in ipairs(usable) do
		if not isValueInArray(start, e) and fits(start, e) then
			t_insert(start, e)
		end
	end
	local fromOwn, ownTop = improve(start)
	if better(ownTop, top) then
		best, top = fromOwn, ownTop
	end
	-- Nobody needs a new gem for next to nothing: a support it has goes back in the place of a new one, the cheapest
	-- swap first, while all of them together cost no more than WORTH_A_GEM
	local enough = top - m_abs(top) * WORTH_A_GEM
	local swap
	repeat
		swap = nil
		local swapTop
		for place = #kept + 1, #best do
			for _, e in ipairs(best[place].own and { } or usable) do
				if fits(best, e, place) then
					local v = value(with(best, e, place))
					if v >= enough and (not swap or v > swapTop) then
						swap, swapTop = with(best, e, place), v
					end
				end
			end
		end
		best, top = swap or best, swapTop or top
	until not swap
	-- A support it has that does no harm stays while there is a place for it
	for _, e in ipairs(usable) do
		if fits(best, e) and not better(top, value(with(best, e))) then
			best = with(best, e)
			top = value(best)
		end
	end

	local now = valueOf(plan.base)
	-- Nothing to choose by: no trial gave another value (and no support it has is to be left out)
	if not better(high, low) and #usable == #own then
		local supports = { }
		for _, e in ipairs(own) do
			t_insert(supports, { name = e.name, attribute = e.attribute, text = e.effect.description })
		end
		local note = s_format("No support changes %s for this skill, so there is nothing to choose by.", stat.label)
		if useFullDPS and not (real.enabled and real.includeInFullDPS) then
			note = "Full DPS does not count this group, so there is nothing to choose by; count it (skills_set "
				.. "includeInFullDPS) or aim at another stat."
		end
		return { group = groupIndex, groupLabel = real.displayLabel, stat = { label = stat.label, field = stat.type, current = now },
			supports = T.Array(supports), cost = { current = skillCost(plan.base) }, note = note }
	end
	if top == -m_huge then
		T.Fail("No set of supports the search could make keeps the skill within its cost and Spirit.")
	end

	-- What each support adds, and the best one to take in its place; what one more would add
	local supports = { }
	for place, e in ipairs(best) do
		local part = { name = e.name, new = not e.own or nil, attribute = e.attribute, text = e.effect.description }
		-- The one that brings the skill is what there is to measure
		if e.gem ~= source then
			local without = { }
			for index, other in ipairs(best) do
				if index ~= place then
					t_insert(without, other)
				end
			end
			part.percent = percentMore(top, trial(without).value)
		end
		if place > #kept then
			local instead, insteadValue
			for _, other in ipairs(all) do
				if other ~= e and (isValueInArray(pool, other) or T.SameCategory(other.effect, e.effect)) and fits(best, other, place) then
					local v = value(with(best, other, place))
					if better(v, insteadValue or -m_huge) then
						instead, insteadValue = other, v
					end
				end
			end
			part.instead = instead and { name = instead.name, percent = percentMore(insteadValue, top) } or nil
		end
		t_insert(supports, part)
	end
	local oneMore
	if #best == size and size < 5 then
		local more, moreValue
		for _, e in ipairs(all) do
			if fits(best, e, nil, size + 1) then
				local v = value(with(best, e))
				if better(v, moreValue or top) then
					more, moreValue = e, v
				end
			end
		end
		oneMore = more and { name = more.name, percent = percentMore(moreValue, top) } or nil
	end

	-- The changes, as skills_set takes them: a new support goes into the place of one that goes, the others are added.
	-- One that brings a skill of its own is added at the end, so the skill measured keeps its number among the skills.
	local changes, gone, removed = { }, { }, { }
	for _, e in ipairs(own) do
		if not isValueInArray(best, e) then
			t_insert(gone, e)
			t_insert(removed, { name = e.name, text = e.effect.description })
		end
	end
	local nextGone = 1
	for _, e in ipairs(best) do
		if not e.own then
			if gone[nextGone] and not bringsSkill(e.gem.gemData) then
				t_insert(changes, { action = "edit_gem", group = groupIndex, gem = gone[nextGone].place, name = e.name })
				nextGone = nextGone + 1
			else
				t_insert(changes, { action = "add_gem", group = groupIndex, name = e.name })
			end
		end
	end
	for index = #gone, nextGone, -1 do
		t_insert(changes, { action = "delete_gem", group = groupIndex, gem = gone[index].place })
	end

	-- The result calculated once in full, as simulate would, and held against the rules
	local after, blocked, already = plan.base, { }, { }
	if changes[1] then
		breathe()
		local made = T.SimulateSkills(build, { groups = changes, mainSkill = { group = groupIndex } })
		after = made.calcFunc()
		blocked, already = T.NewProblems(T.BuildProblems(build), T.Problems({
			build = made.build,
			output = after,
			spec = build.spec,
			warnings = made.build.calcsTab.mainEnv.itemWarnings,
			itemIn = function(slot)
				return build.itemsTab.items[slot.selItemId]
			end,
		}))
	end

	local notes = { }
	if not changes[1] then
		t_insert(notes, "The supports it has are the best found.")
	end
	-- One that goes because the game does not allow it, not for being weaker
	for _, e in ipairs(gone) do
		if e.reasons then
			t_insert(notes, s_format("%s goes: %s", e.name, t_concat(e.reasons, " ")))
		end
	end
	local extra = #best - #own
	if extra > 0 then
		t_insert(notes, s_format("The set needs %d more support socket%s than the skill uses now; check that the gem has %s.",
			extra, extra > 1 and "s" or "", extra > 1 and "them" or "it"))
	end
	if not useFullDPS and plan.base.Minion then
		t_insert(notes, MINION_NOTE)
	end
	local bestValue = valueOf(after)
	return {
		group = groupIndex,
		groupLabel = real.displayLabel,
		stat = { label = stat.label, field = stat.type, current = now, best = bestValue, percent = percentMore(bestValue, now) },
		supports = T.Array(supports),
		remove = removed[1] and T.Array(removed) or nil,
		cost = { current = skillCost(plan.base), best = skillCost(after) },
		oneMore = oneMore,
		groups = changes[1] and T.Array(changes) or nil,
		blocked = blocked[1] and T.Array(blocked) or nil,
		alreadyBlocked = already[1] and T.Array(already) or nil,
		note = notes[1] and t_concat(notes, " ") or nil,
	}
end

T.Tool {
	name = "skills_best_supports",
	title = "Find the best set of supports",
	description = "Finds the best set of supports for one skill: which supports together give the most of one stat, among "
		.. "those the character can use. Every support needs 5 of its attribute, added up over the whole character; it also "
		.. "keeps to levels, Spirit, what the skill may cost, one support of a category and the limit on lineage supports. By "
		.. "default the set has as many supports as the skill has now (5 if it has none), as Path of Building does not know how "
		.. "many support sockets a gem has. A support the skill has stays where new ones would add less than 1%. The skill is "
		.. "measured by its own numbers, also when it is not the main skill. The "
		.. "result: the set, with what each support adds, the game's text for it and the best one to take in its place; what "
		.. "goes; what the skill costs now and with the set; and 'groups', ready for simulate and skills_set. It weighs only "
		.. "'stat': tell the user what the cost becomes, and any condition or price in a support's text, which Path of Building "
		.. "may count as always met (Concoct's flask charges, for one). It takes a few seconds, by Full DPS up to half a minute, "
		.. "a little every frame, so the window keeps responding, and stops if the build changes. Nothing changes until "
		.. "skills_set gets 'groups'.",
	readOnly = true,
	idempotent = true,
	input = {
		group = { type = { "integer", "string" }, description = "The skill group, by position or label (default: the main skill's group)." },
		count = { type = "integer", minimum = 1, maximum = 5, description = "How many supports the set may have (default: as many as the skill has, 5 for none). Ask the user how many support sockets the gem has." },
		keep = { type = "array", maxItems = 5, items = { type = { "integer", "string" } }, description = "Supports of the skill that must stay." },
		avoid = { type = "array", maxItems = 50, items = { type = "string", maxLength = 100 }, description = "Supports the set must not have; every tier of them is left out." },
		lineage = { type = "boolean", description = "Whether it may take lineage supports, which are rare (default false; those the skill has it always may)." },
		stat = { type = "string", maxLength = 50, description = "What to rank by: a 'Sort gems by DPS' choice, as the Skills tab shows it." },
	},
	run = function(args)
		local build = T.Build()
		build:ProcessBuildFlag()
		local tab = build.skillsTab
		local groupIndex, group = groupAsked(build, args.group)
		-- The places and effects of the supports that must stay
		local keep, kept = { }, { }
		for _, ref in ipairs(args.keep or { }) do
			local place = findGem(group, ref, "keep: ")
			local gem = group.gemList[place]
			local effect = gem.enabled and gem.gemData and gem.gemData.grantedEffect
			if not (effect and effect.support) then
				T.Fail("keep: %s is not one of the supports the skill has.", gem.nameSpec)
			end
			if not keep[place] then
				keep[place] = true
				t_insert(kept, { name = gem.nameSpec, effect = effect })
			end
		end
		local avoid = { }
		for _, name in ipairs(args.avoid or { }) do
			t_insert(avoid, resolveGem(tab, name, "avoid").grantedEffect)
		end
		local function avoided(effect)
			for _, other in ipairs(avoid) do
				if T.SameCategory(effect, other) then
					return true
				end
			end
			return false
		end
		for _, support in ipairs(kept) do
			if avoided(support.effect) then
				T.Fail("%s is in both 'keep' and 'avoid' ('avoid' leaves out every tier of it).", support.name)
			end
		end
		if args.count and #kept > args.count then
			T.Fail("keep: %d supports must stay, more than the %d the set may have ('count').", #kept, args.count)
		end
		local options = { count = args.count, keep = keep, avoided = avoided, lineage = args.lineage, stat = rankStat(tab, args.stat) }
		local skillSetId = tab.activeSkillSetId
		return T.Defer(function(resolve)
			local revision = build.outputRevision
			local frameStart
			local function breathe()
				if GetTime() - frameStart >= SUPPORTS_FRAME_MS then
					coroutine.yield()
				end
			end
			local search = coroutine.create(function()
				return bestSupports(build, groupIndex, options, breathe)
			end)
			return function()
				-- The same cases as the ranking's
				if main.mode ~= "BUILD" or build.skillsTab ~= tab or tab.activeSkillSetId ~= skillSetId
					or not isValueInArray(tab.socketGroupList, group) or build.buildFlag or build.outputRevision ~= revision then
					T.Fail("The build changed while the supports were tried; run it again.")
				end
				frameStart = GetTime()
				-- Each turn is apart, from the stand-in's making on
				local found = T.Apart(function()
					local resumed, result = coroutine.resume(search)
					if not resumed then
						error(result, 0)
					end
					return result
				end)
				if coroutine.status(search) == "dead" then
					T.Settle(resolve, function()
						return found
					end)
				end
			end
		end, RANK_TIMEOUT_SECONDS)
	end,
}
