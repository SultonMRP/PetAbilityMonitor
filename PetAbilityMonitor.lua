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
local EXT_LEARNED_FILE = "Interface\\AddOns\\" .. ADDON .. "\\learned.ogg"
local EXT_LEARNED_FILE_FWD = "Interface/AddOns/" .. ADDON .. "/learned.ogg"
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

local OPT_NAV_CATALOG = {
	{ id = "look", title = "Pet status icons", blurb = "Growl and stance icons. Show or hide, fade, and size." },
	{ id = "sound", title = "Sound", blurb = "Learn ping. Checkbox on plays the selected list item." },
	{ id = "popup", title = "Pop-up", blurb = "Learn toast. Scale resizes from center." },
	{ id = "stance", title = "Stance", blurb = "Aggro Check when a pet comes out on Assist, and the Assist tooltip." },
	{ id = "macros", title = "Macros", blurb = "Character macro to toggle Growl autocast. Bind it yourself." },
}

local function OptNavKnown(id)
	for i = 1, #OPT_NAV_CATALOG do
		if OPT_NAV_CATALOG[i].id == id then
			return OPT_NAV_CATALOG[i]
		end
	end
end

local function NormalizeOptNavOrder(sv)
	local have, out = {}, {}
	if type(sv.optNavOrder) == "table" then
		for i = 1, #sv.optNavOrder do
			local id = sv.optNavOrder[i]
			if type(id) == "string" and OptNavKnown(id) and not have[id] then
				out[#out + 1] = id
				have[id] = true
			end
		end
	end
	for i = 1, #OPT_NAV_CATALOG do
		local id = OPT_NAV_CATALOG[i].id
		if not have[id] then
			out[#out + 1] = id
			have[id] = true
		end
	end
	sv.optNavOrder = out
	return out
end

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
	hideAssistLie = false,
	clientNamesAggressive = false,
	pos = { x = -178, y = 0 },
	minimapIcon = { hide = false },
	optNavOrder = { "look", "sound", "popup", "stance", "macros" },
}

local db
local hunter = false
local holder, growlIcon, stanceIcon, minimapPlugin, settingsCategory, learnPopupFrame
local aggroCheckPanel, aggroSwitchBtn, pendingAggroCheck, aggroIgnoreOuting
local CheckAggroStance
local syncSettleAt = 0
local SYNC_SETTLE = 0.4
local petFrameAwaitShow = true
local petComingOut = false
local hadPet
local lastPetFrameSyncAt = 0
local petFrameWatchTicker
local petFrameWatchHooked
local petFrameSeenOpen
local watchedPetFrames = {}
local alphaWrap, scaleWrap, popupScaleWrap, assistLieCheck, assistLieCheckLabel, growlToggleBtn, showIconsCheck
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

local function HasActivePet()
	if not UnitExists then
		return false
	end
	local ok, exists = pcall(UnitExists, "pet")
	if not ok then
		return false
	end
	exists = Readable(exists)
	return exists and true or false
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
	if type(sv.hideAssistLie) ~= "boolean" then
		sv.hideAssistLie = defaults.hideAssistLie
	end
	if type(sv.clientNamesAggressive) ~= "boolean" then
		sv.clientNamesAggressive = defaults.clientNamesAggressive
	end
	if type(sv.minimapIcon) ~= "table" then
		sv.minimapIcon = { hide = false }
	end
	NormalizeOptNavOrder(sv)
	db = sv
	return sv
end

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cffaad372Pet Ability Monitor|r: " .. msg)
end

local function UnpackPetAction(ok, a, b, c, d, e, f, g)
	if not ok then
		return
	end
	if type(a) == "table" then
		if canaccesstable then
			local openOk, open = pcall(canaccesstable, a)
			if not openOk or not open then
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
	if assistLieCheck and assistLieCheck.Refresh then
		assistLieCheck:Refresh()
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
		if not ok or not open then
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
	return found, kind, slot
end

local function DefensiveSlot(found)
	found = found or select(1, ScanStanceMap())
	return found.defensive or 9
end

local function LiveIsAssist()
	local _, kind = ScanStanceMap()
	return kind == "aggressive"
end

local function PetOutStanceReady()
	if not HasActivePet() then
		return false
	end
	local found, kind, slot = ScanStanceMap()
	if not kind or not slot then
		return false
	end
	if not (found.aggressive or found.defensive or found.passive) then
		return false
	end
	return true, found, kind, slot
end

local function FindPetStance()
	local _, kind = ScanStanceMap()
	return kind or "defensive"
end

-- Aggro Check: dialog class 1, Switch class 2. Spec: ui/frame_combat_check.txt
-- Panel CENTER UIParent 0,80 size 320x108; Switch BOTTOMLEFT = that + (14, 12).
local AGGRO_SWITCH_OX, AGGRO_SWITCH_OY = -146, 38

local function SetAggroSwitchChrome(visible)
	local btn = aggroSwitchBtn
	if not btn then
		return
	end
	btn:SetAlpha(visible and 1 or 0)
	if btn.SetMouseClickThrough then
		btn:SetMouseClickThrough(not visible)
	end
	if FrameCombatLocked(btn) then
		return
	end
	btn:Show()
	btn:EnableMouse(true)
end

local function HideAggroCheck()
	syncSettleAt = 0
	if aggroCheckPanel then
		aggroCheckPanel:Hide()
	end
	SetAggroSwitchChrome(false)
end

local function IgnoreAggroCheck()
	aggroIgnoreOuting = true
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
	btn:RegisterForClicks("AnyDown")
	btn:SetAttribute("type", "macro")
	btn:SetAttribute("macrotext", "/click [pet] PetActionButton9")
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
	aggroSwitchBtn:SetAttribute("type", "macro")
	aggroSwitchBtn:SetAttribute("macrotext", "/click [pet] PetActionButton" .. slot)
end

CheckAggroStance = function()
	if not hunter then
		return
	end
	EnsureDB()
	if not db.aggroCheck then
		pendingAggroCheck = false
		HideAggroCheck()
		return
	end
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
	if not LiveIsAssist() then
		pendingAggroCheck = false
		HideAggroCheck()
		return
	end
	if aggroIgnoreOuting then
		pendingAggroCheck = false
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
	HideAggroCheck()
	if not HasActivePet() then
		petComingOut = false
		petFrameAwaitShow = false
		aggroIgnoreOuting = false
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

local function SchedulePingSavedStance()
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
		petComingOut = true
		petFrameAwaitShow = true
	end
	hadPet = true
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

local function SetSliderUsable(wrap, usable)
	if not wrap or not wrap.slider then
		return
	end
	local s = wrap.slider
	if usable then
		if s.Enable then
			s:Enable()
		end
		s:EnableMouse(true)
	else
		if s.Disable then
			s:Disable()
		end
		s:EnableMouse(false)
	end
end

local function SetLayoutControlsLocked(locked)
	SetSliderUsable(alphaWrap, not locked)
	SetSliderUsable(scaleWrap, not locked)
	SetSliderUsable(popupScaleWrap, not locked)
	if growlToggleBtn then
		if locked then
			if growlToggleBtn.Disable then
				growlToggleBtn:Disable()
			end
		elseif growlToggleBtn.Enable then
			growlToggleBtn:Enable()
		end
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
	if assistLieCheck and assistLieCheck.Refresh then
		assistLieCheck:Refresh()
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
end

local function SetEnabled(on)
	EnsureDB()
	db.enabled = on and true or false
	EnsureFrames()
	Refresh()
	if showIconsCheck and showIconsCheck.Refresh then
		showIconsCheck:Refresh()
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
	if settingsCategory and Settings and Settings.OpenToCategory then
		pcall(Settings.OpenToCategory, settingsCategory:GetID())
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

local function BuildOptions()
	if settingsCategory then
		return
	end
	if not (Settings and Settings.RegisterCanvasLayoutCategory) then
		return
	end
	local panel = CreateFrame("Frame")
	panel.name = "Pet Ability Monitor"
	local RefreshOptionControls
	panel:SetScript("OnShow", function()
		if RefreshOptionControls then
			RefreshOptionControls()
		end
	end)
	panel:SetScript("OnHide", function()
		EndLearnPopupPreview()
	end)
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("Pet Ability Monitor")
	local sub = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
	sub:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
	sub:SetJustifyH("LEFT")
	sub:SetText("Growl and stance icons (visual, click-through).")

	local sliderSeq = 0
	local function MakeSlider(parent, label, minV, maxV, step, getter, setter)
		local wrap = CreateFrame("Frame", nil, parent)
		wrap:SetSize(280, 44)
		sliderSeq = sliderSeq + 1
		local name = "PAMOptSlider" .. sliderSeq
		local s = CreateFrame("Slider", name, wrap, "OptionsSliderTemplate")
		if not s or not s.SetMinMaxValues then
			s = CreateFrame("Slider", name, wrap, "UISliderTemplate")
		end
		s:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, -16)
		s:SetWidth(220)
		s:SetMinMaxValues(minV, maxV)
		s:SetValueStep(step or 0.05)
		if s.SetObeyStepOnDrag then
			s:SetObeyStepOnDrag(true)
		end
		local cap = _G[name .. "Text"] or s.Text
		if not cap then
			cap = wrap:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		end
		cap:ClearAllPoints()
		cap:SetPoint("BOTTOMLEFT", s, "TOPLEFT", 0, 2)
		cap:SetJustifyH("LEFT")
		cap:SetText(label)
		local low = _G[name .. "Low"]
		local high = _G[name .. "High"]
		if low then
			low:SetText(string.format("%.0f%%", minV * 100))
		end
		if high then
			high:SetText(string.format("%.0f%%", maxV * 100))
		end
		local val = wrap:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		val:SetPoint("TOP", s, "BOTTOM", 0, 0)
		s:SetScript("OnValueChanged", function(self, value)
			if self._silent then
				return
			end
			if IsLockdown() then
				local cur = getter()
				if type(cur) == "number" then
					self._silent = true
					self:SetValue(cur)
					self._silent = false
				end
				return
			end
			setter(value)
			val:SetText(string.format("%.0f%%", value * 100))
		end)
		wrap.Refresh = function()
			local v = getter()
			if type(v) ~= "number" then
				v = minV
			end
			s._silent = true
			s:SetValue(minV)
			s:SetValue(v)
			s._silent = false
			local thumb = s.Thumb or s.thumb or _G[name .. "Thumb"]
			if thumb and thumb.Show then
				thumb:Show()
			end
			val:SetText(string.format("%.0f%%", v * 100))
			SetSliderUsable(wrap, not IsLockdown())
		end
		wrap:SetScript("OnShow", wrap.Refresh)
		s:SetScript("OnSizeChanged", function()
			wrap.Refresh()
		end)
		wrap.Refresh()
		if C_Timer and C_Timer.After then
			C_Timer.After(0, wrap.Refresh)
		end
		wrap.slider = s
		wrap.title = cap
		wrap.val = val
		return wrap
	end

	local function SkinInset(frame)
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
			pcall(frame.SetBackdropColor, frame, 0, 0, 0, 0.35)
		end
		if frame.SetBackdropBorderColor then
			pcall(frame.SetBackdropBorderColor, frame, 0.4, 0.4, 0.4, 1)
		end
	end

	local split = CreateFrame("Frame", "PetAbilityMonitorOptSplit", panel)
	split:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -12)
	split:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -16, 16)

	local nav = CreateFrame("Frame", "PetAbilityMonitorOptNav", split, "BackdropTemplate")
	nav:SetPoint("TOPLEFT", split, "TOPLEFT", 0, 0)
	nav:SetPoint("BOTTOMLEFT", split, "BOTTOMLEFT", 0, 0)
	nav:SetWidth(200)
	SkinInset(nav)

	local bodyHost = CreateFrame("Frame", "PetAbilityMonitorOptBody", split, "BackdropTemplate")
	bodyHost:SetPoint("TOPLEFT", nav, "TOPRIGHT", 8, 0)
	bodyHost:SetPoint("BOTTOMRIGHT", split, "BOTTOMRIGHT", 0, 0)
	SkinInset(bodyHost)

	EnsureDB()
	local groups = {}
	for i = 1, #db.optNavOrder do
		local spec = OptNavKnown(db.optNavOrder[i])
		if spec then
			groups[#groups + 1] = spec
		end
	end
	local bodiesById, navBtns = {}, {}
	local function SelectPane(i)
		for n = 1, #groups do
			local spec = groups[n]
			local body = spec and bodiesById[spec.id]
			if body then
				body:SetShown(n == i)
			end
			local b = navBtns[n]
			if b and b.label then
				if n == i then
					b.label:SetTextColor(1, 1, 1)
					if b.sel then
						b.sel:Show()
					end
				else
					b.label:SetTextColor(1, 0.82, 0)
					if b.sel then
						b.sel:Hide()
					end
				end
			end
		end
		if groups[i] and groups[i].id == "popup" then
			PreviewLearnPopup()
		else
			EndLearnPopupPreview()
		end
		if RefreshOptionControls then
			RefreshOptionControls()
		end
	end
	local function LayoutNav()
		for i = 1, #navBtns do
			local btn = navBtns[i]
			btn.pos = i
			btn:ClearAllPoints()
			if i == 1 then
				btn:SetPoint("TOPLEFT", nav, "TOPLEFT", 6, -8)
			else
				btn:SetPoint("TOPLEFT", navBtns[i - 1], "BOTTOMLEFT", 0, -2)
			end
			btn:SetPoint("RIGHT", nav, "RIGHT", -6, 0)
		end
	end
	local function SaveOptNavOrder()
		EnsureDB()
		local order = {}
		for i = 1, #groups do
			order[i] = groups[i].id
		end
		db.optNavOrder = order
	end
	local function MoveNav(i, dir)
		local j = i + dir
		if j < 1 or j > #groups then
			return
		end
		groups[i], groups[j] = groups[j], groups[i]
		navBtns[i], navBtns[j] = navBtns[j], navBtns[i]
		SaveOptNavOrder()
		LayoutNav()
		SelectPane(j)
	end
	for i = 1, #groups do
		local g = groups[i]
		local btn = CreateFrame("Button", "PetAbilityMonitorOptNav" .. g.id, nav)
		btn:SetHeight(22)
		local sel = btn:CreateTexture(nil, "BACKGROUND")
		sel:SetAllPoints()
		sel:SetColorTexture(1, 1, 1, 0.12)
		sel:Hide()
		btn.sel = sel
		local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		fs:SetPoint("LEFT", btn, "LEFT", 6, 0)
		fs:SetJustifyH("LEFT")
		fs:SetText(g.title)
		btn.label = fs
		btn:SetScript("OnClick", function(self)
			local pos = self.pos or 1
			if IsShiftKeyDown and IsShiftKeyDown() then
				MoveNav(pos, -1)
				return
			end
			if IsAltKeyDown and IsAltKeyDown() then
				MoveNav(pos, 1)
				return
			end
			SelectPane(pos)
		end)
		btn:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(g.title, 1, 1, 1)
			GameTooltip:AddLine("Shift-click: move up. Alt-click: move down. Order is saved; new pages append, removed pages drop.", nil, nil, nil, true)
			GameTooltip:Show()
		end)
		btn:SetScript("OnLeave", GameTooltip_Hide)
		navBtns[i] = btn

		local body = CreateFrame("Frame", "PetAbilityMonitorOptPane" .. g.id, bodyHost)
		body:SetAllPoints()
		local head = body:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		head:SetPoint("TOPLEFT", body, "TOPLEFT", 12, -12)
		head:SetPoint("RIGHT", body, "RIGHT", -12, 0)
		head:SetJustifyH("LEFT")
		head:SetText(g.blurb)
		body.heading = head
		body:Hide()
		bodiesById[g.id] = body
	end
	LayoutNav()
	SelectPane(1)
	local lookBody, soundBody, popupBody, stanceBody, macrosBody = bodiesById.look, bodiesById.sound, bodiesById.popup, bodiesById.stance, bodiesById.macros

	local popupNote = popupBody:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	popupNote:SetPoint("TOPLEFT", popupBody.heading, "BOTTOMLEFT", 0, -8)
	popupNote:SetPoint("RIGHT", popupBody, "RIGHT", -12, 0)
	popupNote:SetJustifyH("LEFT")
	popupNote:SetWordWrap(true)
	popupNote:SetText("A test toast stays up while this page is open.")
	popupBody.note = popupNote

	showIconsCheck = CreateFrame("CheckButton", nil, lookBody, "UICheckButtonTemplate")
	showIconsCheck:SetSize(26, 26)
	showIconsCheck:SetPoint("TOPLEFT", lookBody.heading, "BOTTOMLEFT", -4, -16)
	local showIconsFs = showIconsCheck.Text or showIconsCheck.text
	if not showIconsFs then
		showIconsFs = lookBody:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		showIconsCheck.Text = showIconsFs
	end
	showIconsFs:ClearAllPoints()
	showIconsFs:SetPoint("LEFT", showIconsCheck, "RIGHT", 8, 0)
	showIconsFs:SetText("Show/Hide")
	showIconsCheck:SetScript("OnClick", function(self)
		SetEnabled(self:GetChecked() and true or false)
	end)
	showIconsCheck:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Show/Hide", 1, 1, 1)
		GameTooltip:AddLine("When checked, the Growl and stance icons show while a pet is out. Unchecked hides them.", nil, nil, nil, true)
		GameTooltip:Show()
	end)
	showIconsCheck:SetScript("OnLeave", GameTooltip_Hide)
	showIconsCheck.Refresh = function(self)
		self:SetChecked(EnsureDB().enabled and true or false)
	end
	showIconsCheck:SetScript("OnShow", showIconsCheck.Refresh)
	showIconsCheck:Refresh()

	alphaWrap = MakeSlider(lookBody, "Alpha", 0.2, 1, 0.05, function()
		return EnsureDB().alpha
	end, function(v)
		if IsLockdown() then
			return
		end
		EnsureDB()
		db.alpha = math.max(0.2, math.min(1, v))
		Refresh()
	end)
	alphaWrap:SetPoint("TOPLEFT", showIconsCheck, "BOTTOMLEFT", 4, -8)

	scaleWrap = MakeSlider(lookBody, "Scale", 0.5, 1.5, 0.05, function()
		return EnsureDB().scale
	end, function(v)
		if IsLockdown() then
			return
		end
		EnsureDB()
		db.scale = math.max(0.5, math.min(1.5, v))
		Refresh()
	end)
	scaleWrap:SetPoint("TOPLEFT", alphaWrap, "BOTTOMLEFT", 0, -8)

	local soundCb = CreateFrame("CheckButton", nil, soundBody, "UICheckButtonTemplate")
	soundCb:SetSize(26, 26)
	soundCb:SetPoint("TOPLEFT", soundBody.heading, "BOTTOMLEFT", -4, -16)
	local soundFs = soundCb.Text or soundCb.text
	if not soundFs then
		soundFs = soundBody:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		soundCb.Text = soundFs
	end
	soundFs:ClearAllPoints()
	soundFs:SetPoint("LEFT", soundCb, "RIGHT", 8, 0)
	soundFs:SetText("Learn sound")
	soundCb:SetScript("OnClick", function(self)
		EnsureDB()
		db.sound = self:GetChecked() and true or false
		if soundCb.SyncDrop then
			soundCb.SyncDrop()
		end
	end)
	soundCb:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Learn sound", 1, 1, 1)
		GameTooltip:AddLine("When checked, plays the sound selected in the list (Default SFX or WoW TTS).", nil, nil, nil, true)
		GameTooltip:Show()
	end)
	soundCb:SetScript("OnLeave", GameTooltip_Hide)
	soundCb.Refresh = function(self)
		self:SetChecked(EnsureDB().sound and true or false)
		if self.SyncDrop then
			self.SyncDrop()
		end
	end
	soundCb:SetScript("OnShow", soundCb.Refresh)

	local SOUND_KIND_LABEL = { default = "Default", tts = "WoW TTS", [EXT_LEARNED_KIND] = "ext. learned.ogg" }
	local soundDropLabel = soundBody:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	soundDropLabel:SetPoint("TOPLEFT", soundCb, "BOTTOMLEFT", 4, -10)
	soundDropLabel:SetText("Sound")

	local function SoundKindText()
		return SOUND_KIND_LABEL[EnsureDB().soundKind] or SOUND_KIND_LABEL.default
	end

	local soundDrop
	local okDrop, dropFrame = pcall(CreateFrame, "DropdownButton", "PAMSoundKindDrop", soundBody, "WowStyle1DropdownTemplate")
	if okDrop then
		soundDrop = dropFrame
	end
	if soundDrop and soundDrop.SetupMenu then
		soundDrop:SetPoint("LEFT", soundDropLabel, "RIGHT", 4, 0)
		soundDrop:SetWidth(160)
		soundDrop:SetupMenu(function(_, root)
			EnsureDB()
			local function IsSelected(kind)
				return EnsureDB().soundKind == kind
			end
			local function SetSelected(kind)
				EnsureDB()
				db.soundKind = kind
			end
			root:CreateRadio("Default", IsSelected, SetSelected, "default")
			root:CreateRadio("WoW TTS", IsSelected, SetSelected, "tts")
			if HasExtLearnedOgg() then
				root:CreateRadio("ext. learned.ogg", IsSelected, SetSelected, EXT_LEARNED_KIND)
			end
		end)
		soundDrop.Refresh = function(self)
			if self.SetDefaultText then
				self:SetDefaultText(SoundKindText())
			end
		end
	elseif UIDropDownMenu_Initialize then
		soundDrop = CreateFrame("Frame", "PAMSoundKindDrop", soundBody, "UIDropDownMenuTemplate")
		soundDrop:SetPoint("LEFT", soundDropLabel, "RIGHT", -12, -2)
		UIDropDownMenu_SetWidth(soundDrop, 120)
		UIDropDownMenu_Initialize(soundDrop, function()
			EnsureDB()
			local function AddKind(kind, label)
				local info = UIDropDownMenu_CreateInfo()
				info.text = label
				info.checked = db.soundKind == kind
				info.func = function()
					EnsureDB()
					db.soundKind = kind
					UIDropDownMenu_SetText(soundDrop, label)
				end
				UIDropDownMenu_AddButton(info)
			end
			AddKind("default", "Default")
			AddKind("tts", "WoW TTS")
			if HasExtLearnedOgg() then
				AddKind(EXT_LEARNED_KIND, "ext. learned.ogg")
			end
		end)
		soundDrop.Refresh = function()
			UIDropDownMenu_SetText(soundDrop, SoundKindText())
		end
	else
		soundDrop = CreateFrame("Button", "PAMSoundKindDrop", soundBody, "UIPanelButtonTemplate")
		soundDrop:SetSize(140, 22)
		soundDrop:SetPoint("LEFT", soundDropLabel, "RIGHT", 8, 0)
		soundDrop:SetScript("OnClick", function(self)
			EnsureDB()
			if db.soundKind == "default" then
				db.soundKind = "tts"
			elseif db.soundKind == "tts" and HasExtLearnedOgg() then
				db.soundKind = EXT_LEARNED_KIND
			else
				db.soundKind = "default"
			end
			self:SetText(SoundKindText())
		end)
		soundDrop.Refresh = function(self)
			self:SetText(SoundKindText())
		end
	end
	soundDrop:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Learn sound", 1, 1, 1)
		GameTooltip:AddLine("One at a time. Default: kit SFX. WoW TTS: speaks the line. ext. learned.ogg: file in the addon folder (same as Lueur detection.ogg).", nil, nil, nil, true)
		GameTooltip:Show()
	end)
	soundDrop:SetScript("OnLeave", GameTooltip_Hide)
	soundDrop:SetScript("OnShow", soundDrop.Refresh)
	soundDrop:Refresh()
	soundCb.SyncDrop = function()
		EnsureDB()
		local on = db.sound and true or false
		if soundDrop.SetEnabled then
			soundDrop:SetEnabled(on)
		elseif on and soundDrop.Enable then
			soundDrop:Enable()
		elseif (not on) and soundDrop.Disable then
			soundDrop:Disable()
		end
		if on then
			soundDropLabel:SetTextColor(1, 1, 1)
		else
			soundDropLabel:SetTextColor(0.5, 0.5, 0.5)
		end
	end
	soundCb:Refresh()

	local popupCb = CreateFrame("CheckButton", nil, popupBody, "UICheckButtonTemplate")
	popupCb:SetSize(26, 26)
	popupCb:SetPoint("TOPLEFT", popupBody.note, "BOTTOMLEFT", -4, -12)
	local popupFs = popupCb.Text or popupCb.text
	if not popupFs then
		popupFs = popupBody:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		popupCb.Text = popupFs
	end
	popupFs:ClearAllPoints()
	popupFs:SetPoint("LEFT", popupCb, "RIGHT", 8, 0)
	popupFs:SetText("Learn popup")
	popupCb:SetScript("OnClick", function(self)
		EnsureDB()
		db.learnPopup = self:GetChecked() and true or false
		if not db.learnPopup and not learnPopupPreview then
			HideLearnPopup()
		end
	end)
	popupCb:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Learn popup", 1, 1, 1)
		GameTooltip:AddLine("Shows the chat learn line with the current pet portrait. Click the panel to close. A test toast stays up while this page is open.", nil, nil, nil, true)
		GameTooltip:Show()
	end)
	popupCb:SetScript("OnLeave", GameTooltip_Hide)
	popupCb.Refresh = function(self)
		self:SetChecked(EnsureDB().learnPopup and true or false)
	end
	popupCb:SetScript("OnShow", popupCb.Refresh)
	popupCb:Refresh()

	popupScaleWrap = MakeSlider(popupBody, "Scale", 0.5, 1.5, 0.05, function()
		return EnsureDB().popupScale
	end, function(v)
		if IsLockdown() then
			return
		end
		EnsureDB()
		db.popupScale = math.max(0.5, math.min(1.5, v))
		ApplyLearnPopupLayout()
	end)
	popupScaleWrap:SetPoint("TOPLEFT", popupCb, "BOTTOMLEFT", 4, -8)

	local stanceCheckCb = CreateFrame("CheckButton", nil, stanceBody, "UICheckButtonTemplate")
	stanceCheckCb:SetSize(26, 26)
	stanceCheckCb:SetPoint("TOPLEFT", stanceBody.heading, "BOTTOMLEFT", -4, -16)
	local stanceCheckFs = stanceCheckCb.Text or stanceCheckCb.text
	if not stanceCheckFs then
		stanceCheckFs = stanceBody:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		stanceCheckCb.Text = stanceCheckFs
	end
	stanceCheckFs:ClearAllPoints()
	stanceCheckFs:SetPoint("LEFT", stanceCheckCb, "RIGHT", 8, 0)
	stanceCheckFs:SetText("Aggro Check")
	stanceCheckCb:SetScript("OnClick", function(self)
		EnsureDB()
		db.aggroCheck = self:GetChecked() and true or false
		if not db.aggroCheck then
			HideAggroCheck()
		end
	end)
	stanceCheckCb:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Aggro Check", 1, 1, 1)
		GameTooltip:AddLine("When a pet is summoned, revived, or tamed on Assist, ask to switch to Defensive. Ignore waits until the next time the pet comes out. Passive is left alone.", nil, nil, nil, true)
		GameTooltip:Show()
	end)
	stanceCheckCb:SetScript("OnLeave", GameTooltip_Hide)
	stanceCheckCb.Refresh = function(self)
		self:SetChecked(EnsureDB().aggroCheck and true or false)
	end
	stanceCheckCb:SetScript("OnShow", stanceCheckCb.Refresh)
	stanceCheckCb:Refresh()

	local lieCb = CreateFrame("CheckButton", nil, stanceBody, "UICheckButtonTemplate")
	lieCb:SetSize(26, 26)
	lieCb:SetPoint("TOPLEFT", stanceCheckCb, "BOTTOMLEFT", 0, -8)
	local lieFs = lieCb.Text or lieCb.text
	if not lieFs then
		lieFs = stanceBody:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		lieCb.Text = lieFs
	end
	lieFs:ClearAllPoints()
	lieFs:SetPoint("LEFT", lieCb, "RIGHT", 8, 0)
	lieFs:SetText("Disable Assist is a lie! tooltip")
	assistLieCheck, assistLieCheckLabel = lieCb, lieFs
	lieCb:SetScript("OnClick", function(self)
		EnsureDB()
		db.hideAssistLie = self:GetChecked() and true or false
	end)
	lieCb:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Disable Assist is a lie! tooltip", 1, 1, 1)
		GameTooltip:AddLine("Hide the red line on the Assist/Aggressive pet stance tooltip.", nil, nil, nil, true)
		GameTooltip:Show()
	end)
	lieCb:SetScript("OnLeave", GameTooltip_Hide)
	lieCb.Refresh = function(self)
		EnsureDB()
		local needed = not db.clientNamesAggressive
		self:SetChecked(db.hideAssistLie and true or false)
		if needed then
			self:Enable()
			if assistLieCheckLabel then
				assistLieCheckLabel:SetTextColor(1, 1, 1)
			end
		else
			self:Disable()
			if assistLieCheckLabel then
				assistLieCheckLabel:SetTextColor(0.5, 0.5, 0.5)
			end
		end
	end
	lieCb:SetScript("OnShow", lieCb.Refresh)
	lieCb:Refresh()

	growlToggleBtn = CreateFrame("Button", GROWL_MACRO_NAME, macrosBody, "UIPanelButtonTemplate")
	growlToggleBtn:SetSize(160, 24)
	growlToggleBtn:SetPoint("TOPLEFT", macrosBody.heading, "BOTTOMLEFT", 0, -16)
	growlToggleBtn:SetText(GROWL_MACRO_NAME)
	growlToggleBtn:SetScript("OnClick", function()
		CreateGrowlToggleMacro()
	end)
	growlToggleBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(GROWL_MACRO_NAME, 1, 1, 1)
		GameTooltip:AddLine("Creates a character macro named Growl Toggle. Bind a key to it to right-click Growl on the pet bar. If the macro already exists, this updates the pet-bar slot. Leave combat first. It will not change while a macro is running.", nil, nil, nil, true)
		GameTooltip:Show()
	end)
	growlToggleBtn:SetScript("OnLeave", GameTooltip_Hide)

	RefreshOptionControls = function()
		EnsureDB()
		if showIconsCheck and showIconsCheck.Refresh then
			showIconsCheck:Refresh()
		end
		if alphaWrap and alphaWrap.Refresh then
			alphaWrap.Refresh()
		end
		if scaleWrap and scaleWrap.Refresh then
			scaleWrap.Refresh()
		end
		if soundCb.Refresh then
			soundCb:Refresh()
		end
		if soundDrop and soundDrop.Refresh then
			soundDrop:Refresh()
		end
		if popupCb.Refresh then
			popupCb:Refresh()
		end
		if popupScaleWrap and popupScaleWrap.Refresh then
			popupScaleWrap.Refresh()
		end
		if stanceCheckCb.Refresh then
			stanceCheckCb:Refresh()
		end
		if lieCb.Refresh then
			lieCb:Refresh()
		end
		SetLayoutControlsLocked(IsLockdown())
		ApplyLearnPopupCombat()
	end
	RefreshOptionControls()
	if C_Timer and C_Timer.After then
		C_Timer.After(0, RefreshOptionControls)
	end

	settingsCategory = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
	if settingsCategory and Settings.RegisterAddOnCategory then
		Settings.RegisterAddOnCategory(settingsCategory)
	end
end

_G.SLASH_PETABILITYMONITOR1 = "/pam"
_G.SLASH_PETABILITYMONITOR2 = "/petabilitymonitor"
_G.SlashCmdList.PETABILITYMONITOR = function(msg)
	if not hunter then
		Print("Hunters only.")
		return
	end
	msg = strtrim(strlower(msg or ""))
	EnsureDB()
	if msg == "" or msg == "options" then
		OpenOptions()
		return
	end
	if msg == "help" then
		Print("/pam  (options)  |  show | hide | lock | unlock | sound")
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
	Print("/pam  (options)  |  show | hide | lock | unlock | sound")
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
		EnsureDB()
		ProbeExtLearned()
		if db and db.soundKind == EXT_LEARNED_KIND and extLearnedKnown == false then
			db.soundKind = "default"
		end
		SetupMinimap()
		BuildOptions()
		EnsureFrames()
		EnsureAggroCheck()
		HookAssistLieTooltip()
		StartPetFrameWatch()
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
		ScheduleGrowlMacroScan()
		if pendingAggroCheck or petComingOut then
			CheckAggroStance()
		end
	elseif event == "PET_BAR_UPDATE" then
		Refresh()
		SyncGrowlMacro()
	elseif event == "UNIT_PET" then
		local unit = ...
		if unit == "player" or unit == "pet" then
			Refresh()
			ScheduleGrowlMacroScan()
			local out = HasActivePet()
			if out and not hadPet then
				SchedulePingSavedStance()
			elseif not out then
				hadPet = false
				petComingOut = false
				petFrameAwaitShow = false
				NotePetFrameHidden()
			end
		end
	elseif event == "PET_STABLE_UPDATE" or event == "PET_STABLE_CLOSED" or event == "PET_STABLE_SHOW" then
		HideAggroCheck()
		ScheduleGrowlMacroScan()
		if HasActivePet() then
			hadPet = false
			SchedulePingSavedStance()
		else
			hadPet = false
			petComingOut = false
			petFrameAwaitShow = false
			NotePetFrameHidden()
		end
	elseif event == "CHAT_MSG_SYSTEM" then
		OnSystemMessage(...)
	end
end)
