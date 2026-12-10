-- Pet Ability Monitor: Growl/stance tracker. Hunter, pet out.
local ADDON, ns = ...
ns.ADDON = ADDON

local TRACKER_SIZE = 36
local TRACKER_GAP = 8
local POPUP_W = 420
local POPUP_H = 76
local POPUP_PORT = 56
local POPUP_Y = 120
local GROWL_TEX = 132270
local MINIMAP_ICON = 457329
local STANCE_TEX = {
	aggressive = 524348,
	assist = 524348,
	defensive = 132110,
	passive = 132311,
}
local LEARN_SOUND = 1133997
local EXT_LEARNED_KIND = "ext"
local EXT_LEARNED_FILE = "Interface\\AddOns\\" .. ADDON .. "\\Media\\learned.ogg"
local EXT_LEARNED_FILE_FWD = "Interface/AddOns/" .. ADDON .. "/Media/learned.ogg"
-- nil = not probed. GetFileIDFromPath misses loose addon .ogg; Lueur uses PlaySoundFile.
local extLearnedKnown

local function DiskSaysExtLearned()
	if GetFileIDFromPath then
		local id = GetFileIDFromPath(EXT_LEARNED_FILE_FWD) or GetFileIDFromPath(EXT_LEARNED_FILE)
		if type(id) == "number" and id > 0 then
			return true
		end
	end
	local fs = C_FileSystem
	if type(fs) == "table" then
		local fn = fs.FileExists or fs.DoesFileExist or fs.Exists
		if type(fn) == "function" then
			local ok, v = pcall(fn, EXT_LEARNED_FILE)
			if ok and v then
				return true
			end
			ok, v = pcall(fn, EXT_LEARNED_FILE_FWD)
			if ok and v then
				return true
			end
		end
	end
	return false
end

local function TryPlayExtLearned()
	local play = _G.PlaySoundFile
	if type(play) ~= "function" then
		return nil
	end
	local function one(channel)
		local ok, willPlay, handle = pcall(play, EXT_LEARNED_FILE, channel)
		if ok and willPlay and handle then
			return handle
		end
		ok, willPlay, handle = pcall(play, EXT_LEARNED_FILE_FWD, channel)
		if ok and willPlay and handle then
			return handle
		end
	end
	return one("Dialog") or one("Master")
end

local function ProbeExtLearned()
	if extLearnedKnown ~= nil then
		return extLearnedKnown
	end
	if DiskSaysExtLearned() then
		extLearnedKnown = true
		return true
	end
	local handle = TryPlayExtLearned()
	if handle then
		extLearnedKnown = true
		if StopSound then
			pcall(StopSound, handle)
		end
		return true
	end
	extLearnedKnown = false
	return false
end

local function HasExtLearnedOgg()
	if extLearnedKnown == true or DiskSaysExtLearned() then
		extLearnedKnown = true
		return true
	end
	if extLearnedKnown == false then
		return false
	end
	return ProbeExtLearned()
end
local PET_ABILITY_NAMES = {
	["bite"] = true,
	["charge"] = true,
	["claw"] = true,
	["cower"] = true,
	["dash"] = true,
	["demoralizing screech"] = true,
	["dismember"] = true,
	["dive"] = true,
	["dust cloud"] = true,
	["furious howl"] = true,
	["lava breath"] = true,
	["lightning breath"] = true,
	["mine!"] = true,
	["pinch"] = true,
	["prowl"] = true,
	["savage rend"] = true,
	["scorpid poison"] = true,
	["screech"] = true,
	["shell shield"] = true,
	["sonic blast"] = true,
	["swipe"] = true,
	["tendon rip"] = true,
	["thunderstomp"] = true,
	["trickster's dance"] = true,
	["web"] = true,
}

local defaults = {
	enabled = true,
	unlocked = false,
	alpha = 1,
	scale = 1,
	sound = true,
	soundKind = "default",
	learnPopup = true,
	popupScale = 1,
	aggroCheck = false,
	stanceReport = false,
	threatWatch = false,
	threatWatchHideGroup = true,
	threatShowPlayer = false,
	threatAlertSound = true,
	threatAlertExt = false,
	threatAlpha = 1,
	hideAssistLie = false,
	clientNamesAggressive = false,
	pos = { x = -178, y = 0 },
	minimapIcon = { hide = false },
	optNavOrder = { "look", "sound", "popup", "stance", "threat", "autofeed", "beasttrain", "flyout", "macros" },
	autoFeed = {
		enabled = true,
		feedOnYellow = true,
		sound = true,
		chat = false,
	},
}

local db
local hunter = false
local holder, growlIcon, stanceIcon, minimapPlugin, learnPopupFrame
local aggroCheckPanel, aggroSwitchBtn, pendingAggroCheck, aggroCheckParked
local CheckAggroStance
local syncSettleAt = 0
local SYNC_SETTLE = 0.4
local petFrameAwaitShow = true
local petComingOut = false
local hadPet
local lastPetFrameSyncAt = 0
local stableScanGen = 0
local TAME_BEAST = 1515
local CALL_PET = 883
local REVIVE_PET = 982
local tameChannelOpen
local tameInterrupted
local fromNewTame
local newTameAssumeAssist
local petFrameWatchTicker
local petFrameWatchHooked
local petFrameSeenOpen
local watchedPetFrames = {}
local pendingGrowlMacroSync, lastGrowlMacroSig, growlScanGen
local GROWL_MACRO_NAME = "Growl Toggle"
local GROWL_MACRO_ICON = 132270
local GROWL_MACRO_FALLBACK = "#showtooltip Growl\n/run DEFAULT_CHAT_FRAME:AddMessage(\"Your pet is not out or Growl is not learned.\")"
local learnPopupPreview

local function Readable(v)
	if v == nil then
		return nil
	end
	if issecretvalue and issecretvalue(v) then
		return nil
	end
	if canaccessvalue and not canaccessvalue(v) then
		return nil
	end
	return v
end

local function UnitFlag(fn, unit)
	if not fn then
		return false
	end
	local ok, value = pcall(fn, unit)
	if not ok then
		return false
	end
	value = Readable(value)
	return value and true or false
end

-- Summoned and alive. Dead corpse still UnitExists("pet"); that is not "out".
local function HasActivePet()
	if not UnitFlag(UnitExists, "pet") then
		return false
	end
	if UnitFlag(UnitIsDeadOrGhost, "pet") or UnitFlag(UnitIsDead, "pet") then
		return false
	end
	return true
end

local function AbilityBaseName(name)
	if type(name) ~= "string" or name == "" then
		return name
	end
	name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	local base = name:match("^(.-)%s*%(") or name
	base = base:match("^(.-)%s+[Rr]ank%s*%d+") or base
	return strtrim(base)
end

local function EnsureDB()
	local sv = _G.PetAbilityMonitorDB
	if type(sv) ~= "table" then
		sv = {}
		_G.PetAbilityMonitorDB = sv
	end
	if type(sv.enabled) ~= "boolean" then
		sv.enabled = defaults.enabled
	end
	if type(sv.unlocked) ~= "boolean" then
		sv.unlocked = defaults.unlocked
	end
	if type(sv.alpha) ~= "number" then
		sv.alpha = defaults.alpha
	end
	if sv.alpha < 0.2 then
		sv.alpha = 0.2
	end
	if sv.alpha > 1 then
		sv.alpha = 1
	end
	if type(sv.scale) ~= "number" then
		sv.scale = defaults.scale
	end
	if sv.scale < 0.5 then
		sv.scale = 0.5
	end
	if sv.scale > 1.5 then
		sv.scale = 1.5
	end
	if type(sv.pos) ~= "table" then
		sv.pos = { x = defaults.pos.x, y = defaults.pos.y }
	end
	if type(sv.pos.x) ~= "number" then
		sv.pos.x = defaults.pos.x
	end
	if type(sv.pos.y) ~= "number" then
		sv.pos.y = defaults.pos.y
	end
	if type(sv.sound) ~= "boolean" then
		sv.sound = defaults.sound
	end
	if type(sv.learnPopup) ~= "boolean" then
		sv.learnPopup = defaults.learnPopup
	end
	if type(sv.popupScale) ~= "number" then
		sv.popupScale = defaults.popupScale
	end
	if sv.popupScale < 0.5 then
		sv.popupScale = 0.5
	end
	if sv.popupScale > 1.5 then
		sv.popupScale = 1.5
	end
	if sv.soundKind == EXT_LEARNED_KIND then
		if extLearnedKnown == false then
			sv.soundKind = defaults.soundKind
		end
	elseif sv.soundKind ~= "default" and sv.soundKind ~= "tts" then
		sv.soundKind = defaults.soundKind
	end
	if type(sv.aggroCheck) ~= "boolean" then
		if type(sv.stanceCheck) == "boolean" then
			sv.aggroCheck = sv.stanceCheck
		else
			sv.aggroCheck = defaults.aggroCheck
		end
	end
	if type(sv.stanceReport) ~= "boolean" then
		sv.stanceReport = defaults.stanceReport
	end
	if type(sv.threatWatch) ~= "boolean" then
		sv.threatWatch = defaults.threatWatch
	end
	if type(sv.threatWatchHideGroup) ~= "boolean" then
		sv.threatWatchHideGroup = defaults.threatWatchHideGroup
	end
	if type(sv.threatShowPlayer) ~= "boolean" then
		sv.threatShowPlayer = defaults.threatShowPlayer
	end
	if type(sv.threatAlertSound) ~= "boolean" then
		sv.threatAlertSound = defaults.threatAlertSound
	end
	if type(sv.threatAlertExt) ~= "boolean" then
		sv.threatAlertExt = defaults.threatAlertExt
	end
	if type(sv.threatAlpha) ~= "number" then
		sv.threatAlpha = defaults.threatAlpha
	end
	if sv.threatAlpha < 0.2 then
		sv.threatAlpha = 0.2
	end
	if sv.threatAlpha > 1 then
		sv.threatAlpha = 1
	end
	if type(sv.hideAssistLie) ~= "boolean" then
		sv.hideAssistLie = defaults.hideAssistLie
	end
	if type(sv.clientNamesAggressive) ~= "boolean" then
		sv.clientNamesAggressive = defaults.clientNamesAggressive
	end
	sv.beastTrainFilter = nil
	sv.trackingFlyout = nil
	if type(sv.trackingFlyoutSpell) ~= "number" then
		sv.trackingFlyoutSpell = nil
	end
	sv.flyoutClickSpell = nil
	if type(sv.minimapIcon) ~= "table" then
		sv.minimapIcon = { hide = false }
	end
	if type(sv.knownPetNumbers) ~= "table" then
		sv.knownPetNumbers = {}
	end
	if type(sv.autoFeed) ~= "table" then
		sv.autoFeed = {}
	end
	local af = sv.autoFeed
	local afDef = defaults.autoFeed
	if type(af.enabled) ~= "boolean" then
		af.enabled = afDef.enabled
	end
	if type(af.feedOnYellow) ~= "boolean" then
		af.feedOnYellow = afDef.feedOnYellow
	end
	if type(af.sound) ~= "boolean" then
		af.sound = afDef.sound
	end
	if type(af.chat) ~= "boolean" then
		af.chat = afDef.chat
	end
	if type(af.blacklist) ~= "table" then
		af.blacklist = {}
		local bl = ns.AUTO_FEED_BLACKLIST
		if type(bl) == "table" then
			for id in pairs(bl) do
				af.blacklist[id] = true
			end
		end
	end
	if type(af.used) ~= "table" then
		af.used = {}
	end
	if ns.NormalizeOptNavOrder then
		ns.NormalizeOptNavOrder(sv)
	end
	db = sv
	return sv
end
ns.EnsureDB = EnsureDB
ns.defaults = defaults

local function Print(msg)
	msg = Readable(msg)
	if type(msg) ~= "string" then
		return
	end
	DEFAULT_CHAT_FRAME:AddMessage("|cffaad372Pet Ability Monitor|r: " .. msg)
end

local function StanceReport(msg)
	EnsureDB()
	if db and db.stanceReport then
		Print(msg)
	end
end

local function UnpackPetAction(ok, a, b, c, d, e, f, g)
	if not ok then
		return
	end
	if type(a) == "table" then
		if canaccesstable then
			local openOk, open = pcall(canaccesstable, a)
			if not openOk or (issecretvalue and issecretvalue(open)) or not open then
				return
			end
		end
		return Readable(a.name or a.Name), Readable(a.spellID or a.spellId or a.id), Readable(a.isToken),
			Readable(a.isActive or a.active), Readable(a.autoCastEnabled or a.autoCast), Readable(a.texture or a.icon)
	end
	if a or g then
		return Readable(a), Readable(g), Readable(c), Readable(d), Readable(f), Readable(b)
	end
end

local function CallPetActionInfo(slot)
	if GetPetActionInfo then
		local name, spellID, isToken, isActive, autoOn, tex = UnpackPetAction(pcall(GetPetActionInfo, slot))
		if name or spellID then
			return name, spellID, isToken, isActive, autoOn, tex
		end
	end
	if C_PetBar and C_PetBar.GetPetActionInfo then
		return UnpackPetAction(pcall(C_PetBar.GetPetActionInfo, slot))
	end
end

local function SpellName(spellID)
	if not spellID or not C_Spell or not C_Spell.GetSpellName then
		return
	end
	local ok, name = pcall(C_Spell.GetSpellName, spellID)
	if ok then
		return Readable(name)
	end
end

local function IsGrowlName(name)
	name = Readable(name)
	if type(name) ~= "string" or name == "" then
		return false
	end
	return strlower(AbilityBaseName(name) or "") == "growl"
end

local function SlotIsGrowl(slot)
	local name, spellID, isToken, _, _, tex = CallPetActionInfo(slot)
	if IsGrowlName(name) then
		return true
	end
	if isToken and type(name) == "string" and IsGrowlName(_G[name]) then
		return true
	end
	if spellID and IsGrowlName(SpellName(spellID)) then
		return true
	end
	tex = Readable(tex)
	if tex == GROWL_TEX then
		return true
	end
	if type(tex) == "string" and tex:lower():find("ability_physical_taunt", 1, true) then
		return true
	end
	return false
end

local function FindGrowlOnBar()
	local n = NUM_PET_ACTION_SLOTS or 10
	for slot = 1, n do
		if SlotIsGrowl(slot) then
			return slot
		end
	end
end

local function GrowlAutocastOn()
	local slot = FindGrowlOnBar()
	if not slot then
		return false
	end
	local _, _, _, _, autoOn = CallPetActionInfo(slot)
	if autoOn ~= nil then
		return autoOn and true or false
	end
	local ok, _, _, _, _, _, enabled = pcall(GetPetActionInfo, slot)
	return ok and enabled and true or false
end

local function PetModeGlobal(key)
	local v = Readable(_G[key])
	return type(v) == "string" and v or nil
end

-- Assist (Forever/retail label) and Aggressive (classic) are the same stance.
local function IsAssistOrAggressiveLabel(text)
	text = Readable(text)
	if type(text) ~= "string" or text == "" then
		return false
	end
	local raw = strtrim(text)
	local lower = strlower(raw)
	local upper = strupper(raw)
	if lower:find("defensive", 1, true) then
		return false
	end
	if lower == "assist" or lower == "aggressive" then
		return true
	end
	if upper:find("PET_MODE_ASSIST", 1, true) or upper:find("PET_MODE_AGGRESSIVE", 1, true) then
		return true
	end
	if upper:find("ASSIST", 1, true) or upper:find("AGGRESSIVE", 1, true) then
		if not upper:find("DEFENSIVE", 1, true) then
			return true
		end
	end
	local assist = PetModeGlobal("PET_MODE_ASSIST")
	local aggro = PetModeGlobal("PET_MODE_AGGRESSIVE")
	if assist and strlower(assist) == lower then
		return true
	end
	if aggro and strlower(aggro) == lower then
		return true
	end
	return false
end

local function LabelLooksAggressive(text)
	text = Readable(text)
	if type(text) ~= "string" or text == "" then
		return false
	end
	local lower = strlower(strtrim(text))
	local upper = strupper(strtrim(text))
	if lower == "aggressive" then
		return true
	end
	if upper:find("AGGRESSIVE", 1, true) then
		return true
	end
	local aggro = PetModeGlobal("PET_MODE_AGGRESSIVE")
	return aggro and strlower(aggro) == lower
end

local function LabelLooksAssistMisname(text)
	if LabelLooksAggressive(text) then
		return false
	end
	return IsAssistOrAggressiveLabel(text)
end

local function AssistLieStillNeeded()
	local sawAssist, sawAggressive
	local n = NUM_PET_ACTION_SLOTS or 10
	for i = 1, n do
		local name, _, isToken = CallPetActionInfo(i)
		if type(name) == "string" then
			local shown = name
			if isToken then
				local loc = Readable(_G[name])
				if type(loc) == "string" then
					shown = loc
				end
			end
			if LabelLooksAggressive(shown) or LabelLooksAggressive(name) then
				if LabelLooksAggressive(shown) then
					sawAggressive = true
				elseif LabelLooksAssistMisname(name) or LabelLooksAssistMisname(shown) then
					sawAssist = true
				else
					sawAggressive = true
				end
			elseif LabelLooksAssistMisname(shown) or LabelLooksAssistMisname(name) then
				sawAssist = true
			end
		end
	end
	if sawAggressive and not sawAssist then
		return false
	end
	return true
end

local function MarkClientNamesAggressive()
	EnsureDB()
	if db.clientNamesAggressive then
		return
	end
	db.clientNamesAggressive = true
	if ns.opt and ns.opt.assistLieCheck and ns.opt.assistLieCheck.Refresh then
		ns.opt.assistLieCheck:Refresh()
	end
end

local function DetectClientNamesAggressive()
	EnsureDB()
	if db.clientNamesAggressive then
		return
	end
	if LabelLooksAggressive(PetModeGlobal("PET_MODE_ASSIST")) then
		MarkClientNamesAggressive()
		return
	end
	if not AssistLieStillNeeded() then
		MarkClientNamesAggressive()
	end
end

local function StanceKind(name, isToken)
	name = Readable(name)
	if type(name) ~= "string" or name == "" then
		return
	end
	local token = strupper(name)
	if isToken or token:find("PET_MODE_", 1, true) then
		if token:find("PASSIVE", 1, true) then
			return "passive"
		end
		if token:find("DEFENSIVE", 1, true) then
			return "defensive"
		end
		if IsAssistOrAggressiveLabel(name) then
			return "aggressive"
		end
		local loc = Readable(_G[name])
		if type(loc) == "string" then
			name = loc
		end
	end
	if name == PetModeGlobal("PET_MODE_PASSIVE") then
		return "passive"
	end
	if name == PetModeGlobal("PET_MODE_DEFENSIVE") or name == PetModeGlobal("PET_MODE_DEFENSIVEASSIST") then
		return "defensive"
	end
	if IsAssistOrAggressiveLabel(name) then
		return "aggressive"
	end
	local base = strlower(AbilityBaseName(name) or name)
	if base == "passive" or base == "defensive" then
		return base
	end
	if IsAssistOrAggressiveLabel(base) then
		return "aggressive"
	end
end

local ASSIST_LIE = "LIE, it's auto-attack"
local assistLieHooked

local function TableOpen(t)
	if type(t) ~= "table" then
		return false
	end
	if canaccesstable then
		local ok, open = pcall(canaccesstable, t)
		if not ok or (issecretvalue and issecretvalue(open)) or not open then
			return false
		end
	end
	return true
end

local function TooltipLeftLine(tt, i)
	local name = tt and tt.GetName and tt:GetName()
	if type(name) ~= "string" then
		return
	end
	local fs = _G[name .. "TextLeft" .. i]
	return Readable(fs and fs.GetText and fs:GetText())
end

local function TooltipLineCount(tt)
	local ok, n = pcall(function()
		return tt and tt.NumLines and tt:NumLines()
	end)
	return ok and tonumber(Readable(n)) or 0
end

local function TooltipHasAssistLie(tt)
	local n = TooltipLineCount(tt)
	for i = 1, n do
		if TooltipLeftLine(tt, i) == ASSIST_LIE then
			return true
		end
	end
	return false
end

local function AddAssistLie(tt)
	EnsureDB()
	if db.hideAssistLie or db.clientNamesAggressive then
		return
	end
	if not tt or tt ~= GameTooltip or not tt.AddLine or TooltipHasAssistLie(tt) then
		return
	end
	-- r,g,b on AddLine; paint the fontstring too in case Forever ignores the args.
	tt:AddLine(ASSIST_LIE, 1, 0.12, 0.12, true)
	local n = TooltipLineCount(tt)
	local name = tt.GetName and tt:GetName()
	local fs = type(name) == "string" and n > 0 and _G[name .. "TextLeft" .. n]
	if fs and fs.SetTextColor then
		pcall(fs.SetTextColor, fs, 1, 0.12, 0.12)
	end
end

-- Forever PetAction payload has no data.id (slot). Header is lines[1].leftText.
local function PetActionHeaderText(data)
	if not TableOpen(data) then
		return
	end
	local lines = data.lines
	if not TableOpen(lines) then
		return
	end
	local line1 = lines[1]
	if not TableOpen(line1) then
		return
	end
	return Readable(line1.leftText)
end

local function OnPetActionTooltip(tt, data)
	if tt ~= GameTooltip then
		return
	end
	EnsureDB()
	if db.clientNamesAggressive then
		return
	end
	if LabelLooksAssistMisname(PetActionHeaderText(data)) then
		AddAssistLie(tt)
	end
end

local function HookAssistLieTooltip()
	if assistLieHooked then
		return
	end
	assistLieHooked = true
	local petType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.PetAction
	local usedProcessor
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and petType
		and GameTooltip and GameTooltip.IsTooltipType and GameTooltip.GetPrimaryTooltipData then
		usedProcessor = pcall(TooltipDataProcessor.AddTooltipPostCall, petType, OnPetActionTooltip)
	end
	if not usedProcessor and GameTooltip and GameTooltip.SetPetAction then
		hooksecurefunc(GameTooltip, "SetPetAction", function(tt, slot)
			if tt ~= GameTooltip then
				return
			end
			if tonumber(slot) == 8 then
				AddAssistLie(tt)
			end
		end)
	end
end

local lastLearnAt, lastLearnName = 0, nil

local LEARN_TTS_TEXT = "Pet ability learned"

local function PlayLearnSound()
	EnsureDB()
	if not db.sound then
		return
	end
	if db.soundKind == "tts" then
		local speak = C_VoiceChat and C_VoiceChat.SpeakText
		if speak then
			speak(0, LEARN_TTS_TEXT, 0, 100)
		end
		return
	end
	if db.soundKind == EXT_LEARNED_KIND then
		if not HasExtLearnedOgg() then
			db.soundKind = "default"
		else
			local play = _G.PlaySoundFile
			if play then
				-- Lueur: user .ogg on Dialog (SFX is kit). Master if Dialog is muted.
				local ok, willPlay, handle = pcall(play, EXT_LEARNED_FILE, "Dialog")
				if not (ok and willPlay and handle) then
					pcall(play, EXT_LEARNED_FILE, "Master")
				end
			end
			return
		end
	end
	local play = _G.PlaySoundFile
	if play then
		play(LEARN_SOUND, "SFX")
	end
end

local function CaptureLearnName(message, fmt)
	if type(fmt) ~= "string" then
		return
	end
	local pat = fmt:gsub("%.%s*$", "")
	pat = pat:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
	pat = pat:gsub("%%s", "(.+)")
	return message:match(pat)
end

local function AbilityFromLearnMessage(message)
	if type(message) ~= "string" then
		return
	end
	local sid = tonumber(message:match("|Hspell:(%d+)"))
	local byId = sid and ns.PetSpellFromId and ns.PetSpellFromId(sid)
	if byId and byId.name then
		local base = strlower(byId.name)
		if PET_ABILITY_NAMES[base] then
			return base
		end
	end
	message = message:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h%[(.-)%]|h", "%1"):gsub("|H.-|h", ""):gsub("|h", "")
	-- Forever uses ERR_LEARN_SPELL_S ("You have learned a new spell: [Charge].").
	local captured = CaptureLearnName(message, _G.ERR_LEARN_ABILITY_S)
		or CaptureLearnName(message, _G.ERR_LEARN_SPELL_S)
		or message:match("[Yy]ou have learned a new ability:%s*(.+)")
		or message:match("[Yy]ou have learned a new spell:%s*(.+)")
	if not captured then
		return
	end
	captured = captured:gsub("%.%s*$", ""):gsub("^%[", ""):gsub("%]$", "")
	local base = AbilityBaseName(captured)
	if type(base) ~= "string" then
		return
	end
	base = strlower(strtrim(base))
	if PET_ABILITY_NAMES[base] then
		return base
	end
end

local function IsLockdown()
	if not InCombatLockdown then
		return false
	end
	local ok, v = pcall(InCombatLockdown)
	if not ok then
		return true
	end
	if issecretvalue and issecretvalue(v) then
		return true
	end
	return v and true or false
end

-- ui/frame_combat_check.txt: lockdown only blocks IsProtected widgets (Secure*, or parent of one).
local function FrameCombatLocked(frame)
	if not IsLockdown() then
		return false
	end
	if type(frame) ~= "table" or not frame.IsProtected then
		return false
	end
	local ok, v = pcall(frame.IsProtected, frame)
	if not ok then
		return true
	end
	if issecretvalue and issecretvalue(v) then
		return true
	end
	return v and true or false
end

local function PetBarClickName(slot)
	if type(slot) ~= "number" then
		return
	end
	return "PetActionButton" .. slot
end

local function MacroRunning()
	if C_Macro and C_Macro.GetRunningMacro then
		local ok, running = pcall(C_Macro.GetRunningMacro)
		running = ok and tonumber(Readable(running))
		if running and running > 0 then
			return true
		end
	end
	return false
end

local function MacroIndexByName(name)
	if not GetMacroIndexByName then
		return
	end
	local index = tonumber(Readable(GetMacroIndexByName(name)))
	if index and index > 0 then
		return index
	end
end

local function MacroBody(index)
	if not GetMacroInfo then
		return
	end
	local ok, _, _, body = pcall(GetMacroInfo, index)
	body = ok and Readable(body)
	if type(body) == "string" then
		return body:gsub("\r\n", "\n"):gsub("\r", "\n")
	end
end

local function GrowlMacroBody()
	local slot = FindGrowlOnBar()
	if slot then
		local click = PetBarClickName(slot)
		if click then
			return "#showtooltip Growl\n/click [pet] " .. click .. " RightButton"
		end
	end
	return GROWL_MACRO_FALLBACK
end

local function EnsureCharacterMacro(name, icon, body)
	if not CreateMacro or not GetMacroIndexByName then
		return
	end
	local index = MacroIndexByName(name)
	if index then
		if EditMacro then
			pcall(EditMacro, index, name, icon, body)
		end
		return index, false
	end
	local numChar = 0
	if GetNumMacros then
		local _, n = GetNumMacros()
		numChar = tonumber(Readable(n)) or 0
	end
	if numChar >= (MAX_CHARACTER_MACROS or 18) then
		Print("No free character macro slots.")
		return
	end
	pcall(CreateMacro, name, icon, body, true)
	index = MacroIndexByName(name)
	if index then
		return index, true
	end
end

local function SyncGrowlMacro()
	local index = MacroIndexByName(GROWL_MACRO_NAME)
	if not index then
		pendingGrowlMacroSync = false
		return
	end
	if IsLockdown() or MacroRunning() then
		pendingGrowlMacroSync = true
		return
	end
	local body = GrowlMacroBody()
	local slot = FindGrowlOnBar()
	local sig = tostring(slot or "") .. ":" .. (PetBarClickName(slot) or "")
	if sig == lastGrowlMacroSig or MacroBody(index) == body then
		lastGrowlMacroSig = sig
		pendingGrowlMacroSync = false
		return
	end
	if not EditMacro then
		return
	end
	if pcall(EditMacro, index, GROWL_MACRO_NAME, GROWL_MACRO_ICON, body) then
		lastGrowlMacroSig = sig
		pendingGrowlMacroSync = false
	else
		pendingGrowlMacroSync = true
	end
end

local function ScheduleGrowlMacroScan()
	if not hunter then
		return
	end
	lastGrowlMacroSig = nil
	SyncGrowlMacro()
	if not (C_Timer and C_Timer.After) then
		return
	end
	growlScanGen = (growlScanGen or 0) + 1
	local gen = growlScanGen
	local delays = { 0.25, 0.6, 1.2, 2.5 }
	for i = 1, #delays do
		C_Timer.After(delays[i], function()
			if gen ~= growlScanGen then
				return
			end
			SyncGrowlMacro()
		end)
	end
end

local function CreateGrowlToggleMacro()
	if not CreateMacro or not GetMacroIndexByName then
		Print("This client cannot create macros.")
		return
	end
	if IsLockdown() then
		pendingGrowlMacroSync = true
		Print("Leave combat to create Growl Toggle.")
		return
	end
	local index, isNew = EnsureCharacterMacro(GROWL_MACRO_NAME, GROWL_MACRO_ICON, GROWL_MACRO_FALLBACK)
	if not index then
		return
	end
	lastGrowlMacroSig = nil
	SyncGrowlMacro()
	if isNew then
		Print("Created character macro Growl Toggle.")
	else
		Print("Growl Toggle updated.")
	end
	ScheduleGrowlMacroScan()
end

local function SkinLearnPopup(frame)
	if type(frame) ~= "table" or type(frame.SetBackdrop) ~= "function" then
		return
	end
	pcall(frame.SetBackdrop, frame, {
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true,
		tileSize = 8,
		edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	if frame.SetBackdropColor then
		pcall(frame.SetBackdropColor, frame, 0, 0, 0, 0.85)
	end
	if frame.SetBackdropBorderColor then
		pcall(frame.SetBackdropBorderColor, frame, 0.4, 0.4, 0.4, 1)
	end
end

local function ApplyLearnPopupLayout()
	local f = learnPopupFrame
	if not f then
		return
	end
	EnsureDB()
	local sc = db.popupScale or 1
	if sc < 0.5 then
		sc = 0.5
	end
	if sc > 1.5 then
		sc = 1.5
	end
	-- CENTER + SetSize, not SetScale (wow_forever_pet_tracker / AlphaScaleAny crawl).
	f:SetScale(1)
	f:SetSize(POPUP_W * sc, POPUP_H * sc)
	f:ClearAllPoints()
	f:SetPoint("CENTER", UIParent, "CENTER", 0, POPUP_Y)
	if f.port then
		f.port:SetSize(POPUP_PORT * sc, POPUP_PORT * sc)
		f.port:ClearAllPoints()
		f.port:SetPoint("LEFT", f, "LEFT", 10 * sc, 0)
	end
	if f.line then
		f.line:ClearAllPoints()
		if f.port then
			f.line:SetPoint("LEFT", f.port, "RIGHT", 12 * sc, 0)
		else
			f.line:SetPoint("LEFT", f, "LEFT", (10 + POPUP_PORT + 12) * sc, 0)
		end
		f.line:SetPoint("RIGHT", f, "RIGHT", -14 * sc, 0)
		local path, size, flags
		if GameFontHighlight and GameFontHighlight.GetFont then
			path, size, flags = GameFontHighlight:GetFont()
		end
		if path then
			f.line:SetFont(path, math.max(8, (size or 14) * sc), flags or "")
		end
	end
end

local function ApplyLearnPopupCombat()
	if not learnPopupFrame or not learnPopupFrame:IsShown() then
		return
	end
	learnPopupFrame:SetAlpha(1)
	if learnPopupPreview then
		learnPopupFrame:EnableMouse(false)
		if learnPopupFrame.SetMouseClickThrough then
			pcall(learnPopupFrame.SetMouseClickThrough, learnPopupFrame, true)
		end
		return
	end
	learnPopupFrame:EnableMouse(true)
	if learnPopupFrame.SetMouseClickThrough then
		pcall(learnPopupFrame.SetMouseClickThrough, learnPopupFrame, false)
	end
end

local function HideLearnPopup()
	if not learnPopupFrame then
		learnPopupPreview = false
		return
	end
	learnPopupPreview = false
	if FrameCombatLocked(learnPopupFrame) then
		return
	end
	learnPopupFrame:Hide()
	learnPopupFrame:EnableMouse(false)
	if learnPopupFrame.SetMouseClickThrough then
		pcall(learnPopupFrame.SetMouseClickThrough, learnPopupFrame, true)
	end
end

local function SetLearnPopupPortrait(tex)
	if not tex then
		return
	end
	tex:SetTexture(nil)
	local painted
	if HasActivePet() and SetPortraitTexture then
		local ok = pcall(SetPortraitTexture, tex, "pet")
		painted = ok and true
	end
	if not painted then
		tex:SetTexture(MINIMAP_ICON)
	end
end

local function EnsureLearnPopup()
	if learnPopupFrame then
		return learnPopupFrame
	end
	local f = CreateFrame("Frame", "PetAbilityMonitorLearnPopup", UIParent, "BackdropTemplate")
	f:SetSize(POPUP_W, POPUP_H)
	f:SetPoint("CENTER", UIParent, "CENTER", 0, POPUP_Y)
	f:SetFrameStrata("DIALOG")
	f:SetClampedToScreen(true)
	f:EnableMouse(false)
	f:Hide()
	SkinLearnPopup(f)
	local port = f:CreateTexture("PetAbilityMonitorLearnPopupPort", "ARTWORK")
	port:SetSize(POPUP_PORT, POPUP_PORT)
	port:SetPoint("LEFT", f, "LEFT", 10, 0)
	f.port = port
	local txt = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	txt:SetPoint("LEFT", port, "RIGHT", 12, 0)
	txt:SetPoint("RIGHT", f, "RIGHT", -14, 0)
	txt:SetJustifyH("LEFT")
	txt:SetJustifyV("MIDDLE")
	txt:SetWordWrap(true)
	f.line = txt
	f:SetScript("OnMouseUp", function()
		if learnPopupPreview then
			return
		end
		HideLearnPopup()
	end)
	learnPopupFrame = f
	ApplyLearnPopupLayout()
	return f
end

local function ShowLearnPopup(chatLine)
	EnsureDB()
	if not db.learnPopup and not learnPopupPreview then
		return
	end
	local line = chatLine
	if type(line) ~= "string" or line == "" then
		line = "You have learned a new spell."
	end
	local f = EnsureLearnPopup()
	f.line:SetText(line)
	SetLearnPopupPortrait(f.port)
	ApplyLearnPopupLayout()
	f:Show()
	ApplyLearnPopupCombat()
end

local function PreviewLearnPopup()
	EnsureDB()
	learnPopupPreview = true
	ShowLearnPopup("You have learned a new spell: [Bite].")
end

local function EndLearnPopupPreview()
	if not learnPopupPreview then
		return
	end
	HideLearnPopup()
end

local function OnSystemMessage(message)
	if issecretvalue and issecretvalue(message) then
		return
	end
	message = Readable(message)
	local base = AbilityFromLearnMessage(message)
	if not base then
		return
	end
	local now = (GetTime and GetTime()) or 0
	if lastLearnName == base and now - (lastLearnAt or 0) < 2 then
		return
	end
	lastLearnName, lastLearnAt = base, now
	PlayLearnSound()
	ShowLearnPopup(message)
	if base == "growl" then
		ScheduleGrowlMacroScan()
	end
end

local function ScanStanceMap()
	local found, kind, slot = {}, nil, nil
	local n = NUM_PET_ACTION_SLOTS or 10
	for i = 1, n do
		local name, _, isToken, isActive = CallPetActionInfo(i)
		local k = StanceKind(name, isToken)
		if k then
			found[k] = i
			if isActive then
				kind, slot = k, i
			end
		end
	end
	-- Forever stock bar: 8 Assist, 9 Defensive, 10 Passive (PET_MODE_DEFENSIVEASSIST).
	if not kind then
		local function active(i)
			local _, _, _, isActive = CallPetActionInfo(i)
			return isActive and true or false
		end
		if active(8) then
			kind, slot = "aggressive", 8
			found.aggressive = found.aggressive or 8
		elseif active(9) then
			kind, slot = "defensive", 9
			found.defensive = found.defensive or 9
		elseif active(10) then
			kind, slot = "passive", 10
			found.passive = found.passive or 10
		end
	end
	return found, kind, slot
end

local function DefensiveSlot(found)
	found = found or select(1, ScanStanceMap())
	return found.defensive or 9
end

local function SlotIsActive(i)
	local _, _, _, isActive = CallPetActionInfo(i)
	return isActive and true or false
end

-- 8/9/10 all present and none isActive. New tame does this; client still Assist.
local function AllStanceSlotsInactive()
	if not HasActivePet() then
		return false
	end
	local found = select(1, ScanStanceMap())
	local a, d, p = found.aggressive, found.defensive, found.passive
	if not (a and d and p) then
		return false
	end
	return not SlotIsActive(a) and not SlotIsActive(d) and not SlotIsActive(p)
end

local function LiveIsAssist()
	local _, kind = ScanStanceMap()
	if kind == "aggressive" then
		return true
	end
	-- None lit: internally Assist. Aggro Check Switch clicks Defensive.
	if AllStanceSlotsInactive() or (newTameAssumeAssist and not kind) then
		return true
	end
	return false
end

local function PetOutStanceReady()
	if not HasActivePet() then
		return false
	end
	local found, kind, slot = ScanStanceMap()
	if kind and slot and (found.aggressive or found.defensive or found.passive) then
		newTameAssumeAssist = false
		return true, found, kind, slot
	end
	if AllStanceSlotsInactive() or (newTameAssumeAssist and (found.aggressive or found.defensive or found.passive)) then
		return true, found, "aggressive", found.aggressive or 8
	end
	return false
end

local function FindPetStance()
	local _, kind = ScanStanceMap()
	if kind then
		return kind
	end
	-- All 8/9/10 inactive: icon Defensive. Lua cannot CastPetAction; Aggro Check Switch clicks 9.
	return "defensive"
end

local function StanceChatLabel(kind)
	if not kind then
		return "None"
	end
	if kind == "passive" then
		return "Passive"
	end
	if kind == "defensive" then
		return "Defensive"
	end
	if kind == "aggressive" then
		EnsureDB()
		if db and db.clientNamesAggressive then
			return "Aggressive"
		end
		return "Assist"
	end
	return "None"
end

-- Only after Tame Beast (1515) succeeds. Bar stance is GetPetActionInfo isActive
-- on PET_MODE_*; GetStablePetInfo has no stance. New tames often have none active.
local function ReportNewTameStance()
	if not fromNewTame then
		return
	end
	fromNewTame = false
	local _, kind = ScanStanceMap()
	if AllStanceSlotsInactive() or not kind then
		Print("new tame has no stance")
		newTameAssumeAssist = true
		return
	end
	Print("new tame is " .. StanceChatLabel(kind))
end

-- Aggro Check: dialog class 1, Switch class 2. Spec: ui/frame_combat_check.txt
-- Panel CENTER UIParent 0,80 size 320x108; Switch BOTTOMLEFT = that + (14, 12).
local AGGRO_SWITCH_OX, AGGRO_SWITCH_OY = -146, 38

local function TintAggroSwitch(enabled)
	local btn = aggroSwitchBtn
	if not btn then
		return
	end
	local function paint(obj)
		if type(obj) ~= "table" then
			return
		end
		if obj.SetDesaturated then
			pcall(obj.SetDesaturated, obj, not enabled)
		end
	end
	paint(btn)
	if btn.GetRegions then
		local regions = { btn:GetRegions() }
		for i = 1, #regions do
			paint(regions[i])
		end
	end
	local fs = btn.GetFontString and btn:GetFontString()
	if fs and fs.SetTextColor then
		if enabled then
			fs:SetTextColor(1, 0.82, 0)
		else
			fs:SetTextColor(0.5, 0.5, 0.5)
		end
	end
end

local function SetAggroIgnoreEnabled(on)
	local ignore = _G.PAMAggroIgnoreButton
	if not ignore then
		return
	end
	if on then
		if ignore.Enable then
			ignore:Enable()
		end
	elseif ignore.Disable then
		ignore:Disable()
	end
end

local function SetAggroSwitchChrome(visible)
	local btn = aggroSwitchBtn
	if not btn then
		return
	end
	TintAggroSwitch(visible)
	btn:SetAlpha(visible and 1 or 0)
	if btn.SetMouseClickThrough then
		btn:SetMouseClickThrough(not visible)
	end
	SetAggroIgnoreEnabled(visible)
	-- Enable even in combat so an OOC Disable does not stick. Skip Disable in lockdown.
	if visible and btn.Enable then
		btn:Enable()
	end
	if FrameCombatLocked(btn) then
		return
	end
	-- Invisible Switch still sits at screen center; shrink the hit box so loot/skin
	-- Shift+RightClick does not land on it (that /click'd Defensive with Shift = pickup).
	if btn.SetHitRectInsets then
		if visible then
			btn:SetHitRectInsets(0, 0, 0, 0)
		else
			btn:SetHitRectInsets(200, 200, 200, 200)
		end
	end
	btn:Show()
	btn:EnableMouse(true)
	if visible then
		if btn.Enable then
			btn:Enable()
		end
	elseif btn.Disable then
		btn:Disable()
	end
end

local function HideAggroCheck()
	syncSettleAt = 0
	if aggroCheckPanel then
		aggroCheckPanel:Hide()
	end
	SetAggroSwitchChrome(false)
end

local function IgnoreAggroCheck()
	-- Park until login /reload or a successful Call Pet (883). Not the next petOut.
	aggroCheckParked = true
	pendingAggroCheck = false
	HideAggroCheck()
end

local function EnsureAggroCheck()
	if aggroCheckPanel then
		return aggroCheckPanel
	end
	if IsLockdown() then
		pendingAggroCheck = true
		return
	end
	local panel = CreateFrame("Frame", "PetAbilityMonitorAggroCheck", UIParent, "BackdropTemplate")
	panel:SetSize(320, 108)
	panel:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
	panel:SetFrameStrata("DIALOG")
	panel:SetClampedToScreen(true)
	panel:EnableMouse(true)
	panel:Hide()
	pcall(panel.SetBackdrop, panel, {
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true,
		tileSize = 8,
		edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	if panel.SetBackdropColor then
		pcall(panel.SetBackdropColor, panel, 0, 0, 0, 0.85)
	end
	if panel.SetBackdropBorderColor then
		pcall(panel.SetBackdropBorderColor, panel, 0.4, 0.4, 0.4, 1)
	end
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 14, -12)
	title:SetPoint("RIGHT", panel, "RIGHT", -14, 0)
	title:SetJustifyH("LEFT")
	title:SetText("Aggro Check")
	panel.title = title
	local body = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
	body:SetPoint("RIGHT", panel, "RIGHT", -14, 0)
	body:SetJustifyH("LEFT")
	body:SetWordWrap(true)
	body:SetText("Your pet is in aggressive stance.")
	panel.body = body
	local ignore = CreateFrame("Button", "PAMAggroIgnoreButton", panel, "UIPanelButtonTemplate")
	ignore:SetSize(100, 24)
	ignore:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -14, 12)
	ignore:SetText("Ignore")
	ignore:SetScript("OnClick", function()
		IgnoreAggroCheck()
	end)
	local switchTemplates = "SecureActionButtonTemplate,SecureHandlerStateTemplate,UIPanelButtonTemplate"
	local ok, btn = pcall(CreateFrame, "Button", "PAMAggroSwitchButton", UIParent, switchTemplates)
	if not ok or not btn then
		ok, btn = pcall(CreateFrame, "Button", "PAMAggroSwitchButton", UIParent, "SecureActionButtonTemplate,UIPanelButtonTemplate")
	end
	if not ok or not btn then
		btn = CreateFrame("Button", "PAMAggroSwitchButton", UIParent, "SecureActionButtonTemplate")
	end
	btn:SetSize(100, 24)
	-- Higher strata than the panel so panel:Show() raise cannot cover Switch.
	btn:SetFrameStrata("FULLSCREEN_DIALOG")
	btn:SetPoint("BOTTOMLEFT", UIParent, "CENTER", AGGRO_SWITCH_OX, AGGRO_SWITCH_OY)
	if btn.SetText then
		btn:SetText("Switch")
	end
	btn:RegisterForClicks("LeftButtonDown")
	if btn.SetPassThroughButtons then
		pcall(btn.SetPassThroughButtons, btn, "RightButton", "MiddleButton")
	end
	btn:SetAttribute("type", "macro")
	btn:SetAttribute("type1", "macro")
	btn:SetAttribute("macrotext", "/click [nomod,pet] PetActionButton9")
	btn:SetAttribute("macrotext1", "/click [nomod,pet] PetActionButton9")
	btn:SetAttribute("shift-type1", "macro")
	btn:SetAttribute("shift-macrotext1", "")
	btn:SetAttribute("alt-type1", "macro")
	btn:SetAttribute("alt-macrotext1", "")
	btn:SetAttribute("ctrl-type1", "macro")
	btn:SetAttribute("ctrl-macrotext1", "")
	if btn.SetAttribute then
		btn:SetAttribute("_onstate-pampet", [[
			if newstate == "1" then
				self:Show()
			end
		]])
	end
	if RegisterStateDriver then
		RegisterStateDriver(btn, "pampet", "[pet] 1; 0")
	end
	btn:Show()
	btn:EnableMouse(true)
	if btn.SetMouseClickThrough then
		btn:SetMouseClickThrough(true)
	end
	btn:SetAlpha(0)
	btn.PAMAfterSwitch = function()
		if C_Timer and C_Timer.After then
			C_Timer.After(0.15, CheckAggroStance)
		else
			CheckAggroStance()
		end
	end
	if SecureHandlerWrapScript then
		pcall(SecureHandlerWrapScript, btn, "PostClick", btn, [[
			self:CallMethod("PAMAfterSwitch")
		]])
	else
		btn:SetScript("PostClick", function()
			btn.PAMAfterSwitch()
		end)
	end
	aggroCheckPanel, aggroSwitchBtn = panel, btn
	return panel
end

local function ArmAggroSwitch(slot)
	if not aggroSwitchBtn or IsLockdown() then
		return
	end
	slot = tonumber(slot) or 9
	local body = "/click [nomod,pet] PetActionButton" .. slot
	aggroSwitchBtn:SetAttribute("type", "macro")
	aggroSwitchBtn:SetAttribute("type1", "macro")
	aggroSwitchBtn:SetAttribute("macrotext", body)
	aggroSwitchBtn:SetAttribute("macrotext1", body)
end

CheckAggroStance = function()
	if not hunter then
		return
	end
	EnsureDB()
	if not HasActivePet() then
		pendingAggroCheck = false
		HideAggroCheck()
		return
	end
	local ready, found = PetOutStanceReady()
	if not ready then
		pendingAggroCheck = true
		return
	end
	if not db.aggroCheck then
		pendingAggroCheck = false
		HideAggroCheck()
		return
	end
	if aggroCheckParked then
		pendingAggroCheck = false
		HideAggroCheck()
		return
	end
	if not LiveIsAssist() then
		pendingAggroCheck = false
		HideAggroCheck()
		return
	end
	local now = (GetTime and GetTime()) or 0
	if syncSettleAt == 0 then
		syncSettleAt = now
		pendingAggroCheck = true
		if C_Timer and C_Timer.After then
			C_Timer.After(SYNC_SETTLE, CheckAggroStance)
		end
		return
	end
	if now - syncSettleAt < SYNC_SETTLE then
		pendingAggroCheck = true
		return
	end
	EnsureAggroCheck()
	if not aggroCheckPanel then
		pendingAggroCheck = true
		return
	end
	ArmAggroSwitch(DefensiveSlot(found))
	if aggroCheckPanel.body then
		aggroCheckPanel.body:SetText("Your pet is in aggressive stance.")
	end
	pendingAggroCheck = false
	aggroCheckPanel:SetAlpha(1)
	aggroCheckPanel:Show()
	SetAggroSwitchChrome(true)
end

local function FrameDebugName(frame)
	if type(frame) ~= "table" then
		return "?"
	end
	if frame.GetName then
		local ok, name = pcall(frame.GetName, frame)
		name = Readable(ok and name)
		if type(name) == "string" and name ~= "" then
			return name
		end
	end
	return tostring(frame)
end

local function FrameParentName(frame)
	if type(frame) ~= "table" or not frame.GetParent then
		return "-"
	end
	local ok, parent = pcall(frame.GetParent, frame)
	parent = Readable(ok and parent)
	return FrameDebugName(parent)
end

local function FrameAttr(frame, key)
	if type(frame) ~= "table" or not frame.GetAttribute then
		return nil
	end
	local ok, v = pcall(frame.GetAttribute, frame, key)
	if not ok then
		return nil
	end
	return Readable(v)
end

-- Only the pet token. UnitIsUnit("target","pet") is true while you target the pet
-- and pulls in Gamepad targeting bars / action buttons.
local function IsPlayerPetUnit(unit)
	unit = Readable(unit)
	if type(unit) ~= "string" or unit == "" then
		return false
	end
	local low = strlower(unit)
	if low == "pet" or low == "playerpet" then
		return true
	end
	return false
end

local function FrameLooksLikeActionChrome(frame)
	local name = strlower(FrameDebugName(frame) .. " " .. FrameParentName(frame))
	if name:find("actionbutton", 1, true) or name:find("actionbar", 1, true)
		or name:find("gamepad", 1, true) or name:find("targeting", 1, true)
		or name:find("petaction", 1, true) then
		return true, "name action/gamepad"
	end
	local typ = FrameAttr(frame, "type")
	if type(typ) == "string" then
		typ = strlower(typ)
		if typ == "action" or typ == "spell" or typ == "macro" or typ == "item" or typ == "click" then
			return true, "type=" .. typ
		end
	end
	return false
end

local function FrameIsShown(frame)
	if type(frame) ~= "table" or not frame.IsShown then
		return false
	end
	local ok, shown = pcall(frame.IsShown, frame)
	shown = Readable(ok and shown)
	return shown and true or false
end

local function FrameLooksLikeUiParent(frame)
	if type(frame) ~= "table" or not UIParent or not frame.GetWidth then
		return false
	end
	local okw, w = pcall(frame.GetWidth, frame)
	local okh, h = pcall(frame.GetHeight, frame)
	w, h = Readable(okw and w), Readable(okh and h)
	local pw, ph = UIParent:GetWidth(), UIParent:GetHeight()
	if type(w) ~= "number" or type(h) ~= "number" or type(pw) ~= "number" or type(ph) ~= "number" then
		return false
	end
	return w >= pw * 0.9 and h >= ph * 0.9
end

local function PetPortraitShown()
	if FrameIsShown(_G.PetFrame) then
		return true
	end
	for i = 1, #watchedPetFrames do
		if FrameIsShown(watchedPetFrames[i]) then
			return true
		end
	end
	return false
end

local function NotePetFrameHidden()
	if petFrameSeenOpen then
		petFrameSeenOpen = false
	end
	-- Missing portrait (SUF / tame) is not dismiss. Hide only when the pet is gone.
	if not HasActivePet() then
		HideAggroCheck()
		petComingOut = false
		petFrameAwaitShow = false
		newTameAssumeAssist = false
	end
end

local function NotePetFrameShown()
	if not petComingOut then
		return
	end
	if not HasActivePet() then
		return
	end
	if not petFrameSeenOpen then
		petFrameSeenOpen = true
	end
	if not petFrameAwaitShow then
		return
	end
	local now = (GetTime and GetTime()) or 0
	if now - lastPetFrameSyncAt < 1 then
		return
	end
	lastPetFrameSyncAt = now
	ScheduleGrowlMacroScan()
	CheckAggroStance()
	if PetOutStanceReady() then
		petFrameAwaitShow = false
		petComingOut = false
	end
end

local function PulsePetFrameWatch()
	if not hunter then
		return
	end
	if PetPortraitShown() then
		NotePetFrameShown()
	else
		NotePetFrameHidden()
		if HasActivePet() and (petComingOut or pendingAggroCheck) then
			CheckAggroStance()
		end
	end
end

local function RememberPetWatchFrame(frame)
	if type(frame) ~= "table" or not frame.HookScript then
		return
	end
	if frame == UIParent or frame == WorldFrame then
		return
	end
	local unit = FrameAttr(frame, "unit")
	if FrameLooksLikeUiParent(frame) then
		return
	end
	if FrameLooksLikeActionChrome(frame) then
		return
	end
	if not IsPlayerPetUnit(unit) and frame ~= _G.PetFrame then
		return
	end
	for i = 1, #watchedPetFrames do
		if watchedPetFrames[i] == frame then
			return
		end
	end
	watchedPetFrames[#watchedPetFrames + 1] = frame
	pcall(frame.HookScript, frame, "OnShow", function()
		NotePetFrameShown()
	end)
	pcall(frame.HookScript, frame, "OnHide", function()
		if not PetPortraitShown() then
			NotePetFrameHidden()
		end
	end)
end

local function ScanForPetWatchFrames(frame, depth)
	if depth > 6 or type(frame) ~= "table" then
		return
	end
	if frame.GetAttribute then
		local unit = FrameAttr(frame, "unit")
		if IsPlayerPetUnit(unit) then
			RememberPetWatchFrame(frame)
		end
	end
	if not frame.GetChildren then
		return
	end
	local ok, kids = pcall(function()
		return { frame:GetChildren() }
	end)
	if not ok or type(kids) ~= "table" then
		return
	end
	for i = 1, #kids do
		ScanForPetWatchFrames(kids[i], depth + 1)
	end
end

local function OnRegisterUnitWatch(frame)
	if type(frame) ~= "table" or not frame.GetAttribute then
		return
	end
	local unit = FrameAttr(frame, "unit")
	if IsPlayerPetUnit(unit) then
		RememberPetWatchFrame(frame)
	end
end

local function HookPetPortraitFrame()
	RememberPetWatchFrame(_G.PetFrame)
	if UIParent then
		ScanForPetWatchFrames(UIParent, 0)
	end
end

local function StartPetFrameWatch()
	-- 2026-12-07: outing is HasActivePet (UnitExists pet, not dead), not frame watch.
	if not petFrameWatchHooked and hooksecurefunc and RegisterUnitWatch then
		petFrameWatchHooked = true
		pcall(hooksecurefunc, "RegisterUnitWatch", OnRegisterUnitWatch)
	end
	HookPetPortraitFrame()
	if petFrameWatchTicker or not (C_Timer and C_Timer.NewTicker) then
		return
	end
	petFrameWatchTicker = C_Timer.NewTicker(1, PulsePetFrameWatch)
end

local function IsPlayerPetEventUnit(unit)
	unit = Readable(unit)
	if unit == nil or unit == "" or unit == "player" or unit == "pet" then
		return true
	end
	if type(unit) ~= "string" then
		return true
	end
	if UnitIsUnit then
		local ok, same = pcall(UnitIsUnit, unit, "player")
		if ok and Readable(same) then
			return true
		end
		ok, same = pcall(UnitIsUnit, unit, "pet")
		if ok and Readable(same) then
			return true
		end
	end
	return false
end

-- Slot 1 = pet out. Slots 2–3 = stable. Only petNumber is static (not GUID).
local function SlotPetNumber(slot)
	if not (C_StableInfo and C_StableInfo.GetStablePetInfo) then
		return
	end
	local ok, info = pcall(C_StableInfo.GetStablePetInfo, slot)
	if not ok or (issecretvalue and issecretvalue(info)) then
		return
	end
	if type(info) ~= "table" then
		return
	end
	if canaccesstable then
		local openOk, open = pcall(canaccesstable, info)
		if not openOk or (issecretvalue and issecretvalue(open)) or not open then
			return
		end
	end
	return tonumber(Readable(info.petNumber))
end

local function KnownPetBox()
	EnsureDB()
	if type(db.knownPetNumbers) ~= "table" then
		db.knownPetNumbers = {}
	end
	return db.knownPetNumbers
end

local function SnapshotStableNumbers()
	local found = {}
	for slot = 1, 3 do
		local n = SlotPetNumber(slot)
		if n then
			found[n] = true
		end
	end
	return found
end

local function BoxHasPetNumber(box, n)
	if box[n] or box[tostring(n)] then
		return true
	end
	return false
end

local function ConsumeNewStablePets()
	local box = KnownPetBox()
	local snap = SnapshotStableNumbers()
	local hadAny
	for _ in pairs(box) do
		hadAny = true
		break
	end
	if not hadAny then
		for n in pairs(snap) do
			box[n] = true
		end
		return false
	end
	local added
	for n in pairs(snap) do
		if not BoxHasPetNumber(box, n) then
			box[n] = true
			added = true
		end
	end
	return added and true or false
end

local function BeginPetOuting()
	petComingOut = true
	petFrameAwaitShow = true
	syncSettleAt = 0
	hadPet = true
	CheckAggroStance()
end

local function SeedKnownPetNumbers()
	local box = KnownPetBox()
	local snap = SnapshotStableNumbers()
	for n in pairs(snap) do
		box[n] = true
	end
end

-- Successful Tame Beast (1515): wait 1s, then scan stable petNumber and Aggro Check.
local function ScheduleNewStableAggro()
	if not hunter then
		return
	end
	stableScanGen = stableScanGen + 1
	local gen = stableScanGen
	local function AfterTameLanded()
		ConsumeNewStablePets()
		if not HasActivePet() and not SlotPetNumber(1) then
			return false
		end
		Print("new pet detected")
		StanceReport("Detecting pets stance")
		fromNewTame = true
		ReportNewTameStance()
		-- Aggro Check popup is separate. Parked Ignore stays until Call Pet / reload.
		petComingOut = true
		petFrameAwaitShow = true
		hadPet = true
		syncSettleAt = (GetTime and GetTime() or 0) - SYNC_SETTLE
		CheckAggroStance()
		return true
	end
	if not (C_Timer and C_Timer.After) then
		AfterTameLanded()
		return
	end
	C_Timer.After(1, function()
		if gen ~= stableScanGen then
			return
		end
		if AfterTameLanded() then
			return
		end
		-- Pet number can lag past 1s; one more look.
		C_Timer.After(1, function()
			if gen ~= stableScanGen then
				return
			end
			AfterTameLanded()
		end)
	end)
end

local function TameBeastName()
	if C_Spell and C_Spell.GetSpellName then
		local ok, name = pcall(C_Spell.GetSpellName, TAME_BEAST)
		name = ok and Readable(name)
		if type(name) == "string" and name ~= "" then
			return name
		end
	end
	if GetSpellInfo then
		local name = Readable(GetSpellInfo(TAME_BEAST))
		if type(name) == "string" and name ~= "" then
			return name
		end
	end
	return "Tame Beast"
end

local function ValueIsTameBeast(v)
	v = Readable(v)
	if tonumber(v) == TAME_BEAST then
		return true
	end
	if type(v) ~= "string" then
		return false
	end
	local s = strlower(strtrim(v))
	return s == "tame beast" or s == strlower(TameBeastName())
end

local function CastIsTameBeast(unit, ...)
	if ValueIsTameBeast(unit) then
		return true
	end
	local n = select("#", ...)
	local saw
	for i = 1, n do
		if ValueIsTameBeast(select(i, ...)) then
			saw = true
			break
		end
	end
	if not saw then
		return false
	end
	unit = Readable(unit)
	if type(unit) == "string" and unit ~= "" and unit ~= "player" then
		return false
	end
	return true
end

local function SpellNameById(id, fallback)
	if C_Spell and C_Spell.GetSpellName then
		local ok, name = pcall(C_Spell.GetSpellName, id)
		name = ok and Readable(name)
		if type(name) == "string" and name ~= "" then
			return name
		end
	end
	if GetSpellInfo then
		local name = Readable(GetSpellInfo(id))
		if type(name) == "string" and name ~= "" then
			return name
		end
	end
	return fallback
end

local function ValueIsCallOrRevive(v)
	v = Readable(v)
	local id = tonumber(v)
	if id == CALL_PET or id == REVIVE_PET then
		return true
	end
	if type(v) ~= "string" then
		return false
	end
	local s = strlower(strtrim(v))
	if s == "call pet" or s == "revive pet" then
		return true
	end
	if s == strlower(SpellNameById(CALL_PET, "Call Pet")) then
		return true
	end
	if s == strlower(SpellNameById(REVIVE_PET, "Revive Pet")) then
		return true
	end
	return false
end

local function CastIsCallOrRevive(unit, ...)
	if ValueIsCallOrRevive(unit) then
		return true
	end
	local n = select("#", ...)
	local saw
	for i = 1, n do
		if ValueIsCallOrRevive(select(i, ...)) then
			saw = true
			break
		end
	end
	if not saw then
		return false
	end
	unit = Readable(unit)
	if type(unit) == "string" and unit ~= "" and unit ~= "player" then
		return false
	end
	return true
end

local function NoteCallOrReviveSuccess()
	StanceReport("Detecting pets stance")
	aggroCheckParked = false
	syncSettleAt = 0
	petComingOut = true
	pendingAggroCheck = true
	if HasActivePet() then
		hadPet = true
	end
	CheckAggroStance()
	if C_Timer and C_Timer.After then
		C_Timer.After(0.4, CheckAggroStance)
	end
end

local function PlayerChannelingTame()
	if not UnitChannelInfo then
		return false
	end
	local ok, name, _, _, _, _, _, _, spellId = pcall(UnitChannelInfo, "player")
	if not ok then
		return false
	end
	if tonumber(Readable(spellId)) == TAME_BEAST then
		return true
	end
	name = Readable(name)
	if type(name) == "string" and strlower(name) == strlower(TameBeastName()) then
		return true
	end
	return false
end

local function NoteTameBeastSuccess()
	tameChannelOpen = false
	tameInterrupted = false
	ScheduleNewStableAggro()
end

local function NotePetRoster()
	if not hunter then
		return
	end
	if not HasActivePet() then
		hadPet = false
		petComingOut = false
		petFrameAwaitShow = false
		NotePetFrameHidden()
		return
	end
	if not hadPet then
		BeginPetOuting()
		return
	end
	hadPet = true
	if pendingAggroCheck or petComingOut then
		CheckAggroStance()
	end
end

local function SchedulePingSavedStance()
	NotePetRoster()
end

local function HolderOffset()
	EnsureDB()
	local p = db.pos
	if type(p) == "table" and type(p.x) == "number" then
		return p.x, p.y or 0
	end
	return defaults.pos.x, defaults.pos.y
end

local function SaveHolderCenter()
	if not holder then
		return
	end
	local cx, cy = holder:GetCenter()
	local px, py = UIParent:GetCenter()
	if not cx or not px then
		return
	end
	if issecretvalue and (issecretvalue(cx) or issecretvalue(cy) or issecretvalue(px) or issecretvalue(py)) then
		return
	end
	EnsureDB()
	db.pos = { x = cx - px, y = cy - py }
	_G.PetAbilityMonitorDB = db
end

local function SetLayoutControlsLocked(locked)
	if ns.LockOptionControls then
		ns.LockOptionControls(locked)
	end
end

local function PlaceHolder(scale)
	if not holder or IsLockdown() then
		return
	end
	scale = scale or 1
	local size = TRACKER_SIZE * scale
	local gap = TRACKER_GAP * scale
	local x, y = HolderOffset()
	holder:SetScale(1)
	holder:SetSize(size * 2 + gap, size)
	holder:ClearAllPoints()
	holder:SetPoint("CENTER", UIParent, "CENTER", x, y)
	if growlIcon then
		growlIcon:SetScale(1)
		growlIcon:SetSize(size, size)
		growlIcon:ClearAllPoints()
		growlIcon:SetPoint("LEFT", holder, "LEFT", 0, 0)
	end
	if stanceIcon then
		stanceIcon:SetScale(1)
		stanceIcon:SetSize(size, size)
		stanceIcon:ClearAllPoints()
		stanceIcon:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
	end
end

local function SetIconMouse(frame, unlocked)
	if not frame then
		return
	end
	if unlocked then
		frame:EnableMouse(true)
		frame:SetMovable(true)
		frame:RegisterForDrag("LeftButton")
		frame:SetScript("OnDragStart", function()
			if IsLockdown() or not holder then
				return
			end
			holder:StartMoving()
		end)
		frame:SetScript("OnDragStop", function()
			if IsLockdown() or not holder then
				return
			end
			holder:StopMovingOrSizing()
			SaveHolderCenter()
			PlaceHolder(db.scale or 1)
		end)
	else
		frame:StopMovingOrSizing()
		frame:SetScript("OnDragStart", nil)
		frame:SetScript("OnDragStop", nil)
		frame:EnableMouse(false)
		frame:SetMovable(false)
	end
end

local function MakeIcon(name, parent)
	local f = CreateFrame("Frame", name, parent or UIParent, "BackdropTemplate")
	f:SetSize(TRACKER_SIZE, TRACKER_SIZE)
	f:SetFrameStrata("MEDIUM")
	f:EnableMouse(false)
	local tex = f:CreateTexture(nil, "ARTWORK")
	tex:SetAllPoints()
	f.icon = tex
	f:Hide()
	return f
end

local function ApplyVisibility()
	if not holder then
		return
	end
	EnsureDB()
	local show = db.enabled and HasActivePet()
	local function vis(frame, on)
		if not frame or FrameCombatLocked(frame) then
			return
		end
		if on then
			frame:Show()
		else
			frame:Hide()
		end
	end
	vis(growlIcon, show)
	vis(stanceIcon, show)
	vis(holder, show)
end

local function EnsureFrames()
	if holder then
		return
	end
	holder = CreateFrame("Frame", "PetAbilityMonitorHolder", UIParent)
	holder:SetSize(TRACKER_SIZE * 2 + TRACKER_GAP, TRACKER_SIZE)
	holder:SetFrameStrata("MEDIUM")
	holder:SetClampedToScreen(true)
	holder:SetMovable(true)
	holder:EnableMouse(false)
	growlIcon = MakeIcon("PetAbilityMonitorGrowl", holder)
	stanceIcon = MakeIcon("PetAbilityMonitorStance", holder)
	PlaceHolder(1)
end

local function Refresh()
	EnsureDB()
	if ns.opt and ns.opt.assistLieCheck and ns.opt.assistLieCheck.Refresh then
		ns.opt.assistLieCheck:Refresh()
	end
	if not growlIcon then
		return
	end
	local unlocked = db.unlocked and true or false
	local alpha = db.alpha or 1
	local scale = db.scale or 1
	if alpha < 0.2 then
		alpha = 0.2
	end
	if alpha > 1 then
		alpha = 1
	end
	if scale < 0.5 then
		scale = 0.5
	end
	if scale > 1.5 then
		scale = 1.5
	end
	ApplyVisibility()
	if not IsLockdown() then
		SetLayoutControlsLocked(false)
		PlaceHolder(scale)
		SetIconMouse(growlIcon, unlocked)
		SetIconMouse(stanceIcon, unlocked)
		if holder then
			holder:SetAlpha(alpha)
		end
	end

	growlIcon.icon:SetTexture(GROWL_TEX)
	if FindGrowlOnBar() and GrowlAutocastOn() then
		growlIcon.icon:SetDesaturated(false)
		growlIcon.icon:SetVertexColor(1, 1, 1)
	else
		growlIcon.icon:SetDesaturated(true)
		growlIcon.icon:SetVertexColor(0.6, 0.6, 0.6)
	end

	stanceIcon.icon:SetTexture(STANCE_TEX[FindPetStance()] or STANCE_TEX.defensive)
	stanceIcon.icon:SetDesaturated(false)
	stanceIcon.icon:SetVertexColor(1, 1, 1)
	if ns.ThreatRefresh then
		ns.ThreatRefresh()
	end
end

local function SetEnabled(on)
	EnsureDB()
	db.enabled = on and true or false
	EnsureFrames()
	Refresh()
	if ns.RefreshOptionControls then
		ns.RefreshOptionControls()
	end
end

local function SetUnlocked(on)
	if IsLockdown() then
		Print("Leave combat to lock, unlock, or move the icons.")
		return false
	end
	EnsureDB()
	db.unlocked = on and true or false
	EnsureFrames()
	Refresh()
	return true
end

local function FitMinimapIcon(btn)
	if not btn or not btn.icon then
		return
	end
	btn.icon:ClearAllPoints()
	btn.icon:SetSize(13, 13)
	btn.icon:SetPoint("CENTER", 0, 0)
end

local function OpenOptions()
	if IsLockdown() then
		Print("Leave combat to open options.")
		return
	end
	if ns.settingsCategory and Settings and Settings.OpenToCategory then
		pcall(Settings.OpenToCategory, ns.settingsCategory:GetID())
	end
end

local function SetupMinimap()
	if minimapPlugin then
		return
	end
	EnsureDB()
	if IsLockdown() then
		return
	end
	local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
	local icon = LibStub and LibStub("LibDBIcon-1.0", true)
	if not ldb or not icon then
		return
	end
	minimapPlugin = ldb:NewDataObject("PetAbilityMonitor", {
		type = "launcher",
		label = "Pet Ability Monitor",
		icon = MINIMAP_ICON,
		OnClick = function(_, button)
			if GameTooltip then
				GameTooltip:Hide()
			end
			if button == "RightButton" then
				OpenOptions()
				return
			end
			EnsureDB()
			if IsShiftKeyDown and IsShiftKeyDown() then
				if SetUnlocked(not db.unlocked) then
					Print(db.unlocked and "Icons unlocked. Drag to move." or "Icons locked.")
				end
				return
			end
			SetEnabled(not db.enabled)
		end,
		OnTooltipShow = function(tt)
			tt:AddLine("Pet Ability Monitor", 0.67, 0.83, 0.45)
			EnsureDB()
			tt:AddLine("Left-click: " .. (db.enabled and "Hide icons" or "Show icons"), 0.8, 0.8, 0.8)
			tt:AddLine("Shift-click: " .. (db.unlocked and "Lock icons" or "Unlock icons"), 0.8, 0.8, 0.8)
			tt:AddLine("Right-click: Options", 0.8, 0.8, 0.8)
		end,
	})
	icon:Register("PetAbilityMonitor", minimapPlugin, db.minimapIcon)
	FitMinimapIcon(icon.GetMinimapButton and icon:GetMinimapButton("PetAbilityMonitor"))
end

ns.Print = Print
ns.IsLockdown = IsLockdown
ns.Refresh = Refresh
ns.SetEnabled = SetEnabled
ns.SetupMinimap = SetupMinimap
ns.HideAggroCheck = HideAggroCheck
ns.HideLearnPopup = HideLearnPopup
ns.ApplyLearnPopupLayout = ApplyLearnPopupLayout
ns.ApplyLearnPopupCombat = ApplyLearnPopupCombat
ns.PreviewLearnPopup = PreviewLearnPopup
ns.EndLearnPopupPreview = EndLearnPopupPreview
ns.CreateGrowlToggleMacro = CreateGrowlToggleMacro
ns.HasExtLearnedOgg = HasExtLearnedOgg
ns.GROWL_MACRO_NAME = GROWL_MACRO_NAME
ns.IsLearnPopupPreview = function()
	return learnPopupPreview and true or false
end

_G.SLASH_PETABILITYMONITOR1 = "/pam"
_G.SLASH_PETABILITYMONITOR2 = "/petabilitymonitor"
_G.SlashCmdList.PETABILITYMONITOR = function(msg)
	if not hunter then
		Print("Hunters only.")
		return
	end
	msg = Readable(msg)
	if type(msg) ~= "string" then
		msg = ""
	end
	msg = strtrim(strlower(msg))
	EnsureDB()
	if msg == "" or msg == "options" then
		OpenOptions()
		return
	end
	if msg == "help" then
		Print("/pam  (options)  |  show | hide | lock | unlock | sound | stance | feed")
		return
	end
	if msg == "stance" then
		local n, name, family
		if C_StableInfo and C_StableInfo.GetStablePetInfo then
			local ok, info = pcall(C_StableInfo.GetStablePetInfo, 1)
			if ok and type(info) == "table" then
				n = tonumber(Readable(info.petNumber))
				name = Readable(info.name)
				family = Readable(info.familyName or info.family)
			end
		end
		local petOut = "no"
		if UnitFlag(UnitExists, "pet") then
			if UnitFlag(UnitIsDeadOrGhost, "pet") or UnitFlag(UnitIsDead, "pet") then
				petOut = "dead"
			else
				petOut = "yes"
			end
		end
		Print(string.format("slot1 petNumber=%s name=%s family=%s petOut=%s", tostring(n or "-"), tostring(name or "-"), tostring(family or "-"), petOut))
		local _, kind, slot = ScanStanceMap()
		Print(string.format("slot1 stance=%s kind=%s barSlot=%s", StanceChatLabel(kind), tostring(kind or "-"), tostring(slot or "-")))
		if AllStanceSlotsInactive() then
			Print("8/9/10 all inactive → fallback Defensive (icon); Aggro Check Switch clicks bar 9")
		end
		for i = 8, 10 do
			local aName, _, isToken, isActive = CallPetActionInfo(i)
			Print(string.format("bar %d name=%s token=%s active=%s kind=%s", i, tostring(aName or "-"), tostring(isToken), tostring(isActive), tostring(StanceKind(aName, isToken) or "-")))
		end
		return
	end
	if msg == "sound" then
		db.sound = not db.sound
		Print("Learn sound " .. (db.sound and "on" or "off") .. ".")
		return
	end
	if msg == "show" then
		SetEnabled(true)
		Print("Icons shown (pet out).")
		return
	end
	if msg == "hide" then
		SetEnabled(false)
		Print("Icons hidden.")
		return
	end
	if msg == "toggle" then
		SetEnabled(not db.enabled)
		Print(db.enabled and "Icons shown (pet out)." or "Icons hidden.")
		return
	end
	if msg == "lock" then
		if SetUnlocked(false) then
			Print("Icons locked.")
		end
		return
	end
	if msg == "unlock" then
		if SetUnlocked(true) then
			Print("Icons unlocked. Drag to move.")
		end
		return
	end
	if msg == "feed" then
		if ns.AutoFeedOpenSnack then
			ns.AutoFeedOpenSnack()
		end
		return
	end
	Print("/pam  (options)  |  show | hide | lock | unlock | sound | stance | feed")
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_LOGOUT")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:SetScript("OnEvent", function(self, event, ...)
	if event == "ADDON_LOADED" then
		local name = ...
		if name == ADDON then
			EnsureDB()
		end
	elseif event == "PLAYER_LOGOUT" then
		if hunter then
			SaveHolderCenter()
		end
		EnsureDB()
	elseif event == "PLAYER_LOGIN" then
		local _, class = UnitClass("player")
		hunter = class == "HUNTER"
		if not hunter then
			self:UnregisterEvent("PLAYER_REGEN_ENABLED")
			self:UnregisterEvent("PLAYER_REGEN_DISABLED")
			return
		end
		self:RegisterEvent("PET_BAR_UPDATE")
		self:RegisterEvent("UNIT_PET")
		self:RegisterEvent("CHAT_MSG_SYSTEM")
		pcall(self.RegisterEvent, self, "PET_STABLE_UPDATE")
		pcall(self.RegisterEvent, self, "PET_STABLE_CLOSED")
		pcall(self.RegisterEvent, self, "PET_STABLE_SHOW")
		pcall(self.RegisterEvent, self, "UNIT_SPELLCAST_SUCCEEDED")
		pcall(self.RegisterEvent, self, "UNIT_SPELLCAST_INTERRUPTED")
		pcall(self.RegisterEvent, self, "UNIT_SPELLCAST_FAILED")
		pcall(self.RegisterEvent, self, "UNIT_SPELLCAST_CHANNEL_START")
		pcall(self.RegisterEvent, self, "UNIT_SPELLCAST_CHANNEL_STOP")
		EnsureDB()
		SeedKnownPetNumbers()
		ProbeExtLearned()
		if db and db.soundKind == EXT_LEARNED_KIND and extLearnedKnown == false then
			db.soundKind = "default"
		end
		if ns.ProbeExtAggro then
			ns.ProbeExtAggro()
		end
		if db and db.threatAlertExt and ns.HasExtAggroOgg and not ns.HasExtAggroOgg() then
			db.threatAlertExt = false
		end
		SetupMinimap()
		if ns.BuildOptions then
			ns.BuildOptions()
		end
		EnsureFrames()
		EnsureAggroCheck()
		HookAssistLieTooltip()
		DetectClientNamesAggressive()
		Refresh()
		ScheduleGrowlMacroScan()
		SchedulePingSavedStance()
	elseif event == "PLAYER_REGEN_DISABLED" then
		SetLayoutControlsLocked(true)
		ApplyLearnPopupCombat()
	elseif event == "PLAYER_REGEN_ENABLED" then
		SetLayoutControlsLocked(false)
		ApplyLearnPopupCombat()
		EnsureDB()
		SetupMinimap()
		EnsureFrames()
		Refresh()
		if aggroSwitchBtn then
			SetAggroSwitchChrome(aggroCheckPanel and aggroCheckPanel:IsShown() and true or false)
		end
		ScheduleGrowlMacroScan()
		if pendingAggroCheck or petComingOut then
			CheckAggroStance()
		end
	elseif event == "PET_BAR_UPDATE" then
		Refresh()
		SyncGrowlMacro()
		if pendingAggroCheck or petComingOut then
			CheckAggroStance()
		elseif HasActivePet() and not hadPet then
			NotePetRoster()
		end
	elseif event == "UNIT_PET" then
		local unit = ...
		if IsPlayerPetEventUnit(unit) then
			Refresh()
			ScheduleGrowlMacroScan()
			NotePetRoster()
		end
	elseif event == "PET_STABLE_UPDATE" then
		-- Tame writes the stable. Do not HideAggroCheck here — that ate the popup.
		ScheduleGrowlMacroScan()
		NotePetRoster()
	elseif event == "PET_STABLE_CLOSED" or event == "PET_STABLE_SHOW" then
		ScheduleGrowlMacroScan()
		if not HasActivePet() then
			hadPet = false
			petComingOut = false
			petFrameAwaitShow = false
			NotePetFrameHidden()
		end
	elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
		if CastIsTameBeast(...) then
			tameChannelOpen = true
			tameInterrupted = false
		end
	elseif event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_FAILED" then
		if CastIsTameBeast(...) then
			tameInterrupted = true
			tameChannelOpen = false
		end
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		if CastIsCallOrRevive(...) then
			NoteCallOrReviveSuccess()
		end
		-- Channeled Tame Beast often fires SUCCEEDED at channel start. Finish only when the channel is done.
		if CastIsTameBeast(...) then
			if PlayerChannelingTame() then
				tameChannelOpen = true
				tameInterrupted = false
			elseif not tameInterrupted then
				NoteTameBeastSuccess()
			end
		end
	elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
		if not tameInterrupted and (tameChannelOpen or CastIsTameBeast(...)) then
			NoteTameBeastSuccess()
		end
		tameChannelOpen = false
		tameInterrupted = false
	elseif event == "CHAT_MSG_SYSTEM" then
		OnSystemMessage(...)
	end
end)
