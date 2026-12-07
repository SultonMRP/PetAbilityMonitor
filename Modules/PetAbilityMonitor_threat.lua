-- Combat-only pet vs player threat %. Left of Growl.
-- Own math from UnitDetailedThreatSituation(pet/player, mob). No Details. No combat log.
local ADDON, ns = ...

local POLL = 0.2
local ALERT_GAP = 8
local BLINK = 0.35
local ALERT_SOUND = (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959
local EXT_AGGRO_FILE = "Interface\\AddOns\\" .. ADDON .. "\\Media\\aggro.ogg"
local EXT_AGGRO_FILE_FWD = "Interface/AddOns/" .. ADDON .. "/Media/aggro.ogg"
-- nil = not probed. GetFileIDFromPath misses loose addon .ogg; Lueur uses PlaySoundFile.
local extAggroKnown

local hunter
local fs
local pollAcc = 0
local blinkAcc = 0
local blinkDim
local alertShown
local lastAlertAt = 0
local polling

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

local function DiskSaysExtAggro()
	if GetFileIDFromPath then
		local id = GetFileIDFromPath(EXT_AGGRO_FILE_FWD) or GetFileIDFromPath(EXT_AGGRO_FILE)
		if type(id) == "number" and id > 0 then
			return true
		end
	end
	local fsapi = C_FileSystem
	if type(fsapi) == "table" then
		local fn = fsapi.FileExists or fsapi.DoesFileExist or fsapi.Exists
		if type(fn) == "function" then
			local ok, v = pcall(fn, EXT_AGGRO_FILE)
			if ok and v then
				return true
			end
			ok, v = pcall(fn, EXT_AGGRO_FILE_FWD)
			if ok and v then
				return true
			end
		end
	end
	return false
end

local function TryPlayExtAggro()
	local play = _G.PlaySoundFile
	if type(play) ~= "function" then
		return nil
	end
	local function one(channel)
		local ok, willPlay, handle = pcall(play, EXT_AGGRO_FILE, channel)
		if ok and willPlay and handle then
			return handle
		end
		ok, willPlay, handle = pcall(play, EXT_AGGRO_FILE_FWD, channel)
		if ok and willPlay and handle then
			return handle
		end
	end
	return one("Dialog") or one("Master")
end

function ns.ProbeExtAggro()
	if extAggroKnown ~= nil then
		return extAggroKnown
	end
	if DiskSaysExtAggro() then
		extAggroKnown = true
		return true
	end
	local handle = TryPlayExtAggro()
	if handle then
		extAggroKnown = true
		if StopSound then
			pcall(StopSound, handle)
		end
		return true
	end
	extAggroKnown = false
	return false
end

function ns.HasExtAggroOgg()
	if extAggroKnown == true or DiskSaysExtAggro() then
		extAggroKnown = true
		return true
	end
	if extAggroKnown == false then
		return false
	end
	return ns.ProbeExtAggro()
end

local function DB()
	local sv = _G.PetAbilityMonitorDB
	if type(sv) == "table" then
		return sv
	end
end

local function Exists(unit)
	if not UnitExists then
		return false
	end
	local ok, v = pcall(UnitExists, unit)
	if not ok then
		return false
	end
	return Readable(v) and true or false
end

local function Hostile(unit)
	if not Exists(unit) then
		return false
	end
	if UnitIsFriend then
		local ok, v = pcall(UnitIsFriend, "player", unit)
		if ok then
			v = Readable(v)
			if v then
				return false
			end
		end
	end
	return true
end

local function InCombat()
	local function affecting(unit)
		if not UnitAffectingCombat then
			return false
		end
		local ok, v = pcall(UnitAffectingCombat, unit)
		if not ok then
			return false
		end
		return Readable(v) and true or false
	end
	return affecting("player") or affecting("pet")
end

local function InGroup()
	if IsInGroup then
		local ok, v = pcall(IsInGroup)
		if ok and Readable(v) then
			return true
		end
	end
	if IsInRaid then
		local ok, v = pcall(IsInRaid)
		if ok and Readable(v) then
			return true
		end
	end
	return false
end

local function ThreatMob()
	if Hostile("target") then
		return "target"
	end
	if Hostile("pettarget") then
		return "pettarget"
	end
end

local function WantPoll()
	if not hunter then
		return false
	end
	local db = DB()
	if not db or not db.threatWatch then
		return false
	end
	if db.enabled == false then
		return false
	end
	if db.threatWatchHideGroup and InGroup() then
		return false
	end
	return InCombat() and Exists("pet")
end

local function ShouldShow()
	return WantPoll() and ThreatMob() and true or false
end

local function Plain(v)
	if v == nil then
		return nil
	end
	if issecretvalue and issecretvalue(v) then
		return nil
	end
	return v
end

-- isTanking, status, threatpct, rawthreatpct, threatvalue
local function ThreatOn(unit, mob)
	if not UnitDetailedThreatSituation or not mob then
		return
	end
	local ok, isTanking, status, threatpct, _, threatvalue = pcall(UnitDetailedThreatSituation, unit, mob)
	if not ok then
		return
	end
	isTanking = Plain(isTanking)
	status = Plain(status)
	threatpct = Plain(threatpct)
	threatvalue = Plain(threatvalue)
	if status == nil then
		return
	end
	if type(threatpct) ~= "number" then
		threatpct = 0
	end
	if type(threatvalue) ~= "number" then
		threatvalue = nil
	end
	return isTanking and true or false, threatpct, threatvalue
end

local function SignedLead(a, b)
	if type(a) ~= "number" or type(b) ~= "number" then
		return
	end
	local lead = a
	if b > lead then
		lead = b
	end
	if lead <= 0 then
		return
	end
	return (a - b) / lead * 100
end

-- pct = pet lead over you. playerAggro when you tank or you are ahead of the pet.
local function Slack(mob)
	local _, petPct, petVal = ThreatOn("pet", mob)
	local playerTank, playerPct, playerVal = ThreatOn("player", mob)
	if playerTank then
		return 0, true
	end
	local n = SignedLead(petVal, playerVal)
	if type(n) ~= "number" then
		n = SignedLead(petPct, playerPct)
	end
	if type(n) ~= "number" then
		return
	end
	if n < 0 then
		return n, true
	end
	return n, false
end

-- Player threat % vs the current tank. Aggro only when you are tanking.
local function PlayerThreat(mob)
	local playerTank, playerPct, playerVal = ThreatOn("player", mob)
	if playerTank then
		return 0, true
	end
	if type(playerPct) == "number" then
		return playerPct, false
	end
	local _, _, petVal = ThreatOn("pet", mob)
	if type(playerVal) == "number" and type(petVal) == "number" then
		local cap = petVal
		if playerVal > cap then
			cap = playerVal
		end
		if cap > 0 then
			return playerVal / cap * 100, false
		end
	end
end

local function ThreatAlpha()
	local db = DB()
	local a = db and db.threatAlpha
	if type(a) ~= "number" then
		a = 1
	end
	if a < 0.2 then
		a = 0.2
	end
	if a > 1 then
		a = 1
	end
	return a
end

local function ApplyTextAlpha()
	if not fs then
		return
	end
	local a = ThreatAlpha()
	fs:SetAlpha(blinkDim and (a * 0.2) or a)
end

function ns.ThreatApplyAlpha()
	ApplyTextAlpha()
end

local function EnsureText()
	if fs then
		return fs
	end
	local growl = _G.PetAbilityMonitorGrowl
	-- UIParent so icon alpha does not multiply the number.
	if type(UIParent) ~= "table" or type(UIParent.CreateFontString) ~= "function" then
		return
	end
	if type(growl) == "table" and type(growl.SetClipsChildren) == "function" then
		growl:SetClipsChildren(false)
	end
	fs = UIParent:CreateFontString("PetAbilityMonitorThreat", "OVERLAY", "GameFontNormal")
	fs:SetDrawLayer("OVERLAY", 7)
	if type(growl) == "table" then
		fs:SetPoint("RIGHT", growl, "LEFT", -4, 0)
	else
		fs:SetPoint("CENTER", UIParent, "CENTER", -178, 0)
	end
	fs:SetJustifyH("RIGHT")
	ApplyTextAlpha()
	fs:Hide()
	return fs
end

local function HideText()
	blinkDim = false
	blinkAcc = 0
	alertShown = false
	if fs then
		ApplyTextAlpha()
		fs:Hide()
	end
end

local function PlayAlert()
	local db = DB()
	if not db or not db.threatAlertSound then
		return
	end
	local now = GetTime and GetTime() or 0
	if now - lastAlertAt < ALERT_GAP then
		return
	end
	lastAlertAt = now
	if db.threatAlertExt and ns.HasExtAggroOgg() then
		local handle = TryPlayExtAggro()
		if handle then
			return
		end
	end
	local play = _G.PlaySound
	if type(play) ~= "function" then
		return
	end
	local ok, willPlay = pcall(play, ALERT_SOUND, "Dialog")
	if ok and willPlay then
		return
	end
	pcall(play, ALERT_SOUND, "Master")
end

-- rising: player threat (high is bad). else pet lead (high is good). Same 50 / 30 / 10 bands.
local function Paint(pct, playerAggro, rising)
	local label = EnsureText()
	if not label then
		return
	end
	if playerAggro then
		label:SetText("Aggro")
		label:SetTextColor(1, 0.15, 0.15)
		label:Show()
		alertShown = true
		PlayAlert()
		ApplyTextAlpha()
		return
	end
	if pct > 100 then
		pct = 100
	elseif pct < 0 then
		pct = 0
	end
	label:SetFormattedText("%.1f%%", pct)
	local r, g, b, alert
	if rising then
		if pct < 50 then
			r, g, b = 0.15, 1, 0.15
		elseif pct < 70 then
			r, g, b = 1, 0.82, 0
		else
			r, g, b = 1, 0.15, 0.15
		end
		alert = pct >= 90
	else
		if pct > 50 then
			r, g, b = 0.15, 1, 0.15
		elseif pct > 30 then
			r, g, b = 1, 0.82, 0
		else
			r, g, b = 1, 0.15, 0.15
		end
		alert = pct <= 10
	end
	label:SetTextColor(r, g, b)
	label:Show()
	if alert then
		alertShown = true
		PlayAlert()
	else
		alertShown = false
		blinkDim = false
		blinkAcc = 0
	end
	ApplyTextAlpha()
end

local pollFrame = CreateFrame("Frame")

local function SetPolling(on)
	if on and not polling then
		polling = true
		pollAcc = 0
		pollFrame:SetScript("OnUpdate", function(_, elapsed)
			pollAcc = pollAcc + elapsed
			blinkAcc = blinkAcc + elapsed
			if fs and fs:IsShown() and alertShown and blinkAcc >= BLINK then
				blinkAcc = 0
				blinkDim = not blinkDim
				ApplyTextAlpha()
			end
			if pollAcc < POLL then
				return
			end
			pollAcc = 0
			ns.ThreatRefresh()
		end)
	elseif not on and polling then
		polling = false
		pollFrame:SetScript("OnUpdate", nil)
	end
end

function ns.ThreatRefresh()
	if not ShouldShow() then
		HideText()
		SetPolling(WantPoll())
		return
	end
	SetPolling(true)
	local mob = ThreatMob()
	local db = DB()
	local rising = db and db.threatShowPlayer and true or false
	local pct, playerAggro
	if rising then
		pct, playerAggro = PlayerThreat(mob)
	else
		pct, playerAggro = Slack(mob)
	end
	if playerAggro then
		Paint(0, true)
		return
	end
	if type(pct) ~= "number" then
		HideText()
		return
	end
	Paint(pct, false, rising)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, ...)
	if event == "PLAYER_LOGIN" then
		local _, class = UnitClass("player")
		hunter = class == "HUNTER"
		if not hunter then
			return
		end
		self:RegisterEvent("PLAYER_REGEN_DISABLED")
		self:RegisterEvent("PLAYER_REGEN_ENABLED")
		self:RegisterEvent("PLAYER_TARGET_CHANGED")
		self:RegisterEvent("UNIT_PET")
		self:RegisterEvent("UNIT_TARGET")
		self:RegisterEvent("GROUP_ROSTER_UPDATE")
		ns.ProbeExtAggro()
		ns.ThreatRefresh()
	elseif event == "UNIT_PET" then
		local unit = ...
		if unit == "player" or unit == "pet" then
			ns.ThreatRefresh()
		end
	elseif event == "UNIT_TARGET" then
		local unit = ...
		if unit == "pet" or unit == "player" then
			ns.ThreatRefresh()
		end
	else
		ns.ThreatRefresh()
	end
end)
