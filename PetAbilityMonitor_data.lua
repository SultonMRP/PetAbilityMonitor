-- Pet ability spell IDs for the yellow learn line (|Hspell:id|).
-- teach = Beast Training / ERR_LEARN_SPELL_S link (OneForAll HunterPetSpells, Forever 1.60.1.70959)
-- use   = pet-bar rank 1 (BeastScout Training.lua / OneForAll PET_SPELL)
-- Chat compare: ns.PET_SPELL_BY_ID[id] -> { name, rank, source }
local ADDON, ns = ...

ns.PET_ABILITY_COMPARE = {
	{ name = "Arcane Resistance", use = 24493, teach = { [1] = 24495, [2] = 24508, [3] = 24509, [4] = 24510 } },
	{ name = "Bite", use = 17253, teach = { [1] = 17254, [2] = 17262, [3] = 17263, [4] = 17264, [5] = 17265, [6] = 17266, [7] = 17267, [8] = 17268 } },
	{ name = "Charge", use = 7371, teach = { [1] = 7370, [2] = 26184, [3] = 26185, [4] = 26186, [5] = 26202, [6] = 28343 } },
	{ name = "Claw", use = 16827, teach = { [1] = 2980, [2] = 2981, [3] = 2982, [4] = 3667, [5] = 2975, [6] = 2976, [7] = 2977, [8] = 3666 } },
	{ name = "Cobra Reflexes", use = nil, teach = { [1] = 25077 } },
	{ name = "Cower", use = 1742, teach = { [1] = 1747, [2] = 1748, [3] = 1749, [4] = 1750, [5] = 1751, [6] = 16698 } },
	{ name = "Dash", use = 23099, teach = { [1] = 23100, [2] = 23111, [3] = 23112 } },
	{ name = "Demoralizing Screech", use = 24423, teach = { [1] = 24424, [2] = 24580, [3] = 24581, [4] = 24582 } },
	{ name = "Dismember", use = 1264758, teach = { [1] = 1264937, [2] = 1264939, [3] = 1264970, [4] = 1264971, [5] = 1264972 } },
	{ name = "Dive", use = 23145, teach = { [1] = 23146, [2] = 23149, [3] = 23150 } },
	{ name = "Dust Cloud", use = 1265899, teach = { [1] = 1265907, [2] = 1265908, [3] = 1265909, [4] = 1265913, [5] = 1265911 } },
	{ name = "Faster Attack", use = 1263099, teach = nil }, -- tame only; not in Beast Training
	{ name = "Fire Resistance", use = 23992, teach = { [1] = 24440, [2] = 24441, [3] = 24463, [4] = 24464 } },
	{ name = "Frost Resistance", use = 24446, teach = { [1] = 24475, [2] = 24476, [3] = 24477, [4] = 24478 } },
	{ name = "Furious Howl", use = 24597, teach = { [1] = 24609, [2] = 24608, [3] = 24607, [4] = 24599 } },
	{ name = "Great Stamina", use = 4187, teach = { [1] = 4195, [2] = 4196, [3] = 4197, [4] = 4198, [5] = 4199, [6] = 4200, [7] = 4201, [8] = 4202, [9] = 5048, [10] = 5049 } },
	{ name = "Growl", use = 2649, teach = { [1] = 1853, [2] = 14922, [3] = 14923, [4] = 14924, [5] = 14925, [6] = 14926, [7] = 14927 } },
	{ name = "Harass", use = nil, teach = { [1] = 23163, [2] = 23166, [3] = 23167 } },
	{ name = "Lava Breath", use = 444678, teach = { [1] = 444680, [2] = 444682 } },
	{ name = "Lightning Breath", use = 24844, teach = { [1] = 24845, [2] = 25013, [3] = 25014, [4] = 25015, [5] = 25016, [6] = 25017 } },
	{ name = "Mine!", use = 1265054, teach = { [1] = 1265059, [2] = 1265060, [3] = 1265061, [4] = 1265062, [5] = 1265064 } },
	{ name = "Natural Armor", use = 24545, teach = { [1] = 24547, [2] = 24556, [3] = 24557, [4] = 24558, [5] = 24559, [6] = 24560, [7] = 24561, [8] = 24562, [9] = 24631, [10] = 24632 } },
	{ name = "Nature Resistance", use = 24492, teach = { [1] = 24494, [2] = 24511, [3] = 24512, [4] = 24513 } },
	{ name = "Pinch", use = 1264735, teach = { [1] = 1264745, [2] = 1264749, [3] = 1264750, [4] = 1264751, [5] = 1264752 } },
	{ name = "Prowl", use = 24450, teach = { [1] = 24451, [2] = 24454, [3] = 24455 } },
	{ name = "Savage Rend", use = 1265065, teach = { [1] = 1265831, [2] = 1265833, [3] = 1265834, [4] = 1265835, [5] = 1265836 } },
	{ name = "Scorpid Poison", use = 24583, teach = { [1] = 24641, [2] = 24584, [3] = 24588, [4] = 24589 } },
	{ name = "Shadow Resistance", use = 24488, teach = { [1] = 24490, [2] = 24514, [3] = 24515, [4] = 24516 } },
	{ name = "Shell Shield", use = 26064, teach = { [1] = 26065 } },
	{ name = "Slower Attack", use = 1263113, teach = nil }, -- tame only; not in Beast Training
	{ name = "Sonic Blast", use = 1264478, teach = nil }, -- BeastScout rank-1 use only
	{ name = "Swipe", use = 1264494, teach = { [1] = 1264727, [2] = 1264729, [3] = 1264730, [4] = 1264731, [5] = 1264732 } },
	{ name = "Tendon Rip", use = 1265038, teach = { [1] = 1265043, [2] = 1265045, [3] = 1265046, [4] = 1265047, [5] = 1265048 } },
	{ name = "Thunderstomp", use = 26090, teach = { [1] = 26094, [2] = 26189, [3] = 26190, [4] = 1264456 } },
	{ name = "Trickster's Dance", use = 1310612, teach = { [1] = 1310617 } },
	{ name = "Web", use = 1265843, teach = { [1] = 1265887, [2] = 1265888, [3] = 1265890, [4] = 1265891, [5] = 1265892 } },
}

ns.PET_SPELL_BY_ID = {}
for _, row in ipairs(ns.PET_ABILITY_COMPARE) do
	if row.use then
		ns.PET_SPELL_BY_ID[row.use] = { name = row.name, rank = 1, source = "use" }
	end
	for rank, id in pairs(row.teach or {}) do
		ns.PET_SPELL_BY_ID[id] = { name = row.name, rank = rank, source = "teach" }
	end
end

function ns.PetSpellFromId(spellId)
	return spellId and ns.PET_SPELL_BY_ID[spellId]
end
