-- Hunger popup + secure Feed Pet click. Port of AutoFeedPet 1.1.3 (owned).
-- Do not edit AutoFeedPet\. Disable that addon after PAM Auto Feed is on.
-- Combat: fake hide (alpha 0 + click-through). Lua Hide/Show/SetAttribute fail-closed.
local ADDON, ns = ...

local FEED_PET = 6991
local FEED_EFFECT = 1539
local FEED_FALLBACK = 20
local MAX_FOODS = 5
local ALERT_SOUND = "Interface\\AddOns\\" .. ADDON .. "\\Media\\feednow.mp3"

BINDING_HEADER_PETABILITYMONITOR = "Pet Ability Monitor"
_G["BINDING_NAME_CLICK PAMAutoFeedButton:LeftButton"] = "Feed Pet"

local DEFAULT_BLACKLIST = {
	[6522] = true,
	[6657] = true,
	[251525] = true,
}
ns.AUTO_FEED_BLACKLIST = DEFAULT_BLACKLIST

local ITEM_NAMES = {
	[6522] = "Deviate Fish",
	[6657] = "Savory Deviate Delight",
	[251525] = "Savory Whimsyfin Delight",
}

local MAGE_FOOD = {
	[5349] = true,
	[1113] = true,
	[1114] = true,
	[1487] = true,
	[8075] = true,
	[8076] = true,
	[22895] = true,
}

-- UI-PetHappiness: happy | content | unhappy left→right (PetFrame / oUF).
local FACE = {
	[1] = { "Unhappy", 1, 0.25, 0.2, 0.375, 0.5625, 0, 0.359375 },
	[2] = { "Content", 1, 0.82, 0.1, 0.1875, 0.375, 0, 0.359375 },
	[3] = { "Happy", 0.35, 1, 0.35, 0, 0.1875, 0, 0.359375 },
}

local hunter
local db
local panel
local pending
local feedBtns = {}
local snooze
local snoozeNeedFood
local snackOpen
local wasEating
local eatWatch
local cachedExpire = 0
local sawPublicExpire
local regenCombat
local headerDragging
local DismissUntilFood
local conjuredCache = {}
local blacklistFrame
local selectedBag
local selectedBl
local bagRows, blRows = {}, {}
local bagScrollChild, blScrollChild
local queryTip
local afpWarn
local pendingAfpWarn
local HidePopup, WatchEatEnd, Schedule

local function AF()
	if ns.EnsureDB then
		ns.EnsureDB()
	end
	local sv = PetAbilityMonitorDB
	if type(sv) ~= "table" then
		return nil
	end
	if type(sv.autoFeed) ~= "table" then
		sv.autoFeed = {}
	end
	db = sv.autoFeed
	return db
end

local function Secret(value)
	return issecretvalue ~= nil and issecretvalue(value)
end

local function PublicBool(value)
	if value == nil or Secret(value) then
		return false
	end
	return value == true
end

local function Locked()
	local ok, value = pcall(InCombatLockdown)
	if not ok or Secret(value) then
		return true
	end
	return value == true
end

-- Protected panel (Secure Feed children): Lua Hide in combat is BLOCKED.
-- Fake hide: alpha 0 + click-through. Same as Aggro Check Switch.
local function FakeHideWidget(frame, hide)
	if not frame then
		return
	end
	pcall(frame.SetAlpha, frame, hide and 0 or 1)
	if frame.SetMouseClickThrough then
		pcall(frame.SetMouseClickThrough, frame, hide and true or false)
	end
	if Locked() then
		return
	end
	if frame.SetHitRectInsets then
		if hide then
			pcall(frame.SetHitRectInsets, frame, 200, 200, 200, 200)
		else
			pcall(frame.SetHitRectInsets, frame, 0, 0, 0, 0)
		end
	end
end

local function EachFeedWidget(fn)
	if panel then
		fn(panel)
		fn(panel.close)
	end
	for i = 1, MAX_FOODS do
		local row = feedBtns[i]
		if row then
			fn(row)
			fn(row.btn)
			fn(row.hit)
		end
	end
end

local function ParkHungerForCombat()
	EachFeedWidget(function(frame)
		FakeHideWidget(frame, true)
	end)
end

local function RestoreHungerChrome()
	EachFeedWidget(function(frame)
		FakeHideWidget(frame, false)
	end)
end

local function UnitFlag(fn, unit)
	if not fn then
		return false
	end
	local ok, value = pcall(fn, unit)
	return ok and PublicBool(value)
end

local function SpellName(spellID)
	if C_Spell and C_Spell.GetSpellName then
		local ok, name = pcall(C_Spell.GetSpellName, spellID)
		if ok and not Secret(name) and type(name) == "string" and name ~= "" then
			return name
		end
	end
	if GetSpellInfo then
		local n = GetSpellInfo(spellID)
		if not Secret(n) and type(n) == "string" and n ~= "" then
			return n
		end
	end
end

local function HasHunterPet()
	if not UnitFlag(UnitExists, "pet") or UnitFlag(UnitIsDead, "pet") or UnitFlag(UnitIsDeadOrGhost, "player") then
		return false
	end
	if HasPetUI then
		local ok, hasUI, isHunterPet = pcall(HasPetUI)
		if ok and not Secret(hasUI) and hasUI ~= nil then
			return PublicBool(isHunterPet)
		end
	end
	return hunter and true or false
end

local function Happiness()
	local function one(fn)
		if not fn then
			return
		end
		local ok, h = pcall(fn)
		if not ok or Secret(h) or type(h) ~= "number" then
			return
		end
		return h
	end
	return one(C_PetInfo and C_PetInfo.GetPetHappiness) or one(GetPetHappiness)
end

local function KnowsFeedPet()
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, known = pcall(C_SpellBook.IsSpellKnown, FEED_PET)
		if ok then
			return PublicBool(known)
		end
	end
	if IsPlayerSpell then
		local ok, known = pcall(IsPlayerSpell, FEED_PET)
		if ok then
			return PublicBool(known)
		end
	end
	return true
end

local function TableOpen(t)
	if type(t) ~= "table" then
		return false
	end
	if canaccesstable then
		local ok, open = pcall(canaccesstable, t)
		if not ok or Secret(open) or not open then
			return false
		end
	end
	return true
end

local function PublicNumber(value)
	if value == nil or Secret(value) then
		return nil
	end
	if type(value) == "number" then
		return value
	end
end

local function Now()
	local tok, now = pcall(GetTime)
	return PublicNumber(tok and now or nil)
end

local function RemainingFromCache()
	local now = Now()
	if not now or cachedExpire <= 0 then
		return 0
	end
	local left = cachedExpire - now
	if type(left) ~= "number" or left < 0 then
		return 0
	end
	return left
end

-- Last resort when 1539 is up (or Feed was clicked) but expire is secret.
local function EnsureFallbackExpire()
	local left = RemainingFromCache()
	if left > 0 then
		return left
	end
	local now = Now()
	if now then
		cachedExpire = now + FEED_FALLBACK
	end
	return RemainingFromCache()
end

-- Scan pet HELPFUL for 1539. hit / blocked / miss.
-- blocked = tainted/secret: keep cachedExpire. miss = public walk, buff gone.
local function ScanPetFeedEffect()
	local blocked = false
	local found = false
	local expire
	if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		for i = 1, 40 do
			local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, "pet", i, "HELPFUL")
			if not ok then
				blocked = true
				break
			end
			if Secret(data) then
				blocked = true
			elseif not data then
				break
			elseif TableOpen(data) and PublicNumber(data.spellId) == FEED_EFFECT then
				found = true
				expire = PublicNumber(data.expirationTime)
				break
			end
		end
	end
	if not found and UnitBuff then
		for i = 1, 40 do
			local ok, name, _, _, _, _, r6, r7, _, _, r10, r11 = pcall(UnitBuff, "pet", i)
			if not ok then
				blocked = true
				break
			end
			if Secret(name) then
				blocked = true
			elseif not name then
				break
			elseif PublicNumber(r11) == FEED_EFFECT then
				found = true
				expire = PublicNumber(r7)
				break
			elseif PublicNumber(r10) == FEED_EFFECT then
				found = true
				expire = PublicNumber(r6)
				break
			end
		end
	end
	return found, blocked, expire
end

-- Cache last public expiration so combat/taint still reports eating.
local function GetPetFeedingStatus()
	if not UnitFlag(UnitExists, "pet") then
		cachedExpire = 0
		sawPublicExpire = false
		return false, 0
	end
	local found, blocked, expire = ScanPetFeedEffect()
	if found then
		if expire then
			cachedExpire = expire
			sawPublicExpire = true
		else
			EnsureFallbackExpire()
		end
		return true, RemainingFromCache()
	end
	if blocked or Locked() then
		local left = RemainingFromCache()
		return left > 0, left
	end
	-- Public miss: if we had a real expire, the buff is gone. If we only have the
	-- 20s click fallback, keep it so Refresh does not reopen before 1539 lands.
	if sawPublicExpire then
		sawPublicExpire = false
		cachedExpire = 0
		return false, 0
	end
	local left = RemainingFromCache()
	if left > 0 then
		return true, left
	end
	cachedExpire = 0
	return false, 0
end

local function PetIsEating()
	local eating = GetPetFeedingStatus()
	return eating
end

local function PlayerIsAFK()
	return UnitFlag(UnitIsAFK, "player")
end

local function NeedsFood()
	local h = Happiness()
	if not h then
		return false
	end
	if h <= 1 then
		return true
	end
	return h == 2 and db and db.feedOnYellow
end

local function IsBlacklisted(itemID)
	return db and db.blacklist and itemID and db.blacklist[itemID] and true or false
end

local function TooltipIsConjured(itemID)
	if conjuredCache[itemID] ~= nil then
		return conjuredCache[itemID]
	end
	if not (ITEM_CONJURED and C_TooltipInfo and C_TooltipInfo.GetItemByID) then
		return false
	end
	local ok, data = pcall(C_TooltipInfo.GetItemByID, itemID)
	if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then
		return false
	end
	if Secret(data) or not TableOpen(data) then
		return false
	end
	for _, line in ipairs(data.lines) do
		if not Secret(line) and type(line) == "table" and not Secret(line.leftText) and line.leftText == ITEM_CONJURED then
			conjuredCache[itemID] = true
			return true
		end
	end
	conjuredCache[itemID] = false
	return false
end

local function IsMageFood(itemID, info)
	if MAGE_FOOD[itemID] then
		return true
	end
	if info and info.isConjured then
		return true
	end
	local name = info and info.itemName
	if not Secret(name) and type(name) == "string" and name:find("Conjured", 1, true) then
		return true
	end
	return TooltipIsConjured(itemID)
end

local function UsedCount(itemID)
	return (db and db.used and db.used[itemID]) or 0
end

local function FindFoods()
	if not (C_PetInfo and C_PetInfo.CanPetEatItem and C_Container and C_Container.GetContainerNumSlots) then
		return {}
	end
	local okLv, petLevel = pcall(UnitLevel, "pet")
	petLevel = (okLv and PublicNumber(petLevel)) or 1
	local getInfo = C_Item and C_Item.GetItemInfo
	local byID = {}
	for bag = 0, (NUM_BAG_SLOTS or 4) do
		local ok, slots = pcall(C_Container.GetContainerNumSlots, bag)
		for slot = 1, (ok and slots or 0) do
			local okID, itemID = pcall(C_Container.GetContainerItemID, bag, slot)
			itemID = okID and PublicNumber(itemID)
			if itemID and not IsBlacklisted(itemID) then
				local okEat, canEat = pcall(C_PetInfo.CanPetEatItem, itemID)
				if okEat and PublicBool(canEat) then
					local okInfo, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
					if not okInfo or Secret(info) or type(info) ~= "table" then
						info = {}
					end
					local count = PublicNumber(info.stackCount) or 1
					local name, itemLevel
					if getInfo then
						local okN, n, _, _, ilvl = pcall(getInfo, itemID)
						if okN then
							if not Secret(n) and type(n) == "string" then
								name = n
							end
							itemLevel = PublicNumber(ilvl)
						end
					end
					local mage = IsMageFood(itemID, info)
					local score = math.abs((itemLevel or petLevel) - petLevel)
					local cur = byID[itemID]
					if not name then
						local iname = info.itemName
						if not Secret(iname) and type(iname) == "string" then
							name = iname
						else
							name = "#" .. itemID
						end
					end
					if not cur then
						byID[itemID] = {
							bag = bag,
							slot = slot,
							itemID = itemID,
							count = count,
							icon = info.iconFileID,
							name = name,
							mage = mage,
							score = score,
							used = UsedCount(itemID),
						}
					else
						cur.count = cur.count + count
					end
				end
			end
		end
	end
	local list = {}
	for _, e in pairs(byID) do
		table.insert(list, e)
	end
	table.sort(list, function(a, b)
		if a.used ~= b.used then
			return a.used > b.used
		end
		if a.mage ~= b.mage then
			return a.mage
		end
		if a.score ~= b.score then
			return a.score < b.score
		end
		return a.count > b.count
	end)
	local out = {}
	for i = 1, math.min(MAX_FOODS, #list) do
		out[i] = list[i]
	end
	return out
end

local function ApplyPosition()
	if not panel then
		return
	end
	panel:ClearAllPoints()
	local p = db and db.pos
	if p and p[1] then
		panel:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
	else
		panel:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
	end
end

local function SavePosition()
	if not panel or not db then
		return
	end
	local point, _, relPoint, x, y = panel:GetPoint(1)
	db.pos = { point, relPoint, x, y }
end

local function PlayAlertSound()
	if not db or not db.sound then
		return
	end
	if PlaySoundFile then
		local played = PlaySoundFile(ALERT_SOUND, "Dialog")
		if not played then
			played = PlaySoundFile(ALERT_SOUND, "Master")
		end
		if not played then
			pcall(PlaySoundFile, ALERT_SOUND)
		end
	end
end

local function ResetPosition()
	if db then
		db.pos = nil
	end
	if Locked() then
		if ns.Print then
			ns.Print("Leave combat to reset Auto Feed position.")
		end
		return
	end
	ApplyPosition()
	if ns.Print then
		ns.Print("Hunger popup moved back to center.")
	end
end

local function NoteFeedClick(self)
	if self.itemID and db then
		db.used = db.used or {}
		db.used[self.itemID] = (db.used[self.itemID] or 0) + 1
	end
	sawPublicExpire = false
	wasEating = true
	WatchEatEnd(EnsureFallbackExpire())
	HidePopup()
end

local function SetFeedMacro(btn, spell, bag, slot, itemID)
	if not btn or Locked() then
		return
	end
	if spell and bag and slot then
		btn.itemID = itemID
		local body = "/cast " .. spell .. "\n/use " .. bag .. " " .. slot
		btn:SetAttribute("type", "macro")
		btn:SetAttribute("type1", "macro")
		btn:SetAttribute("macrotext", body)
		btn:SetAttribute("macrotext1", body)
		btn:Show()
	else
		btn.itemID = nil
		btn:SetAttribute("type", nil)
		btn:SetAttribute("type1", nil)
		btn:SetAttribute("macrotext", "")
		btn:SetAttribute("macrotext1", "")
		btn:Hide()
	end
end

local function FoodTip(self)
	if not self.itemID then
		return
	end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID)
	GameTooltip:Show()
end

local function ArmSecureFeed(btn)
	if not btn then
		return
	end
	btn:RegisterForClicks("LeftButtonUp")
	btn:SetAttribute("useOnKeyDown", false)
	btn:SetScript("PostClick", NoteFeedClick)
	btn:SetScript("OnEnter", FoodTip)
	btn:SetScript("OnLeave", GameTooltip_Hide)
end

local function SetRow(row, item, spell)
	if not row then
		return
	end
	if item then
		row.itemID = item.itemID
		if item.icon then
			row.icon:SetTexture(item.icon)
			row.icon:Show()
		else
			row.icon:Hide()
		end
		row.label:SetText(string.format("%s x%d", item.name, item.count))
		row:Show()
		SetFeedMacro(row.btn, spell, item.bag, item.slot, item.itemID)
		SetFeedMacro(row.hit, spell, item.bag, item.slot, item.itemID)
	else
		row.itemID = nil
		row:Hide()
		SetFeedMacro(row.btn)
		SetFeedMacro(row.hit)
	end
end

local function Build()
	if panel or Locked() then
		return
	end
	panel = CreateFrame("Frame", "PAMAutoFeedFrame", UIParent, "BackdropTemplate")
	panel:SetSize(260, 58)
	panel:SetFrameStrata("HIGH")
	panel:SetClampedToScreen(true)
	panel:SetMovable(true)
	if panel.SetBackdrop then
		panel:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true,
			tileSize = 16,
			edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		panel:SetBackdropColor(0.05, 0.04, 0.02, 0.94)
		panel:SetBackdropBorderColor(0.55, 0.45, 0.2, 1)
	end
	local header = CreateFrame("Frame", nil, panel)
	header:SetPoint("TOPLEFT", 4, -4)
	header:SetPoint("TOPRIGHT", -4, -4)
	header:SetHeight(36)
	header:EnableMouse(true)
	header:RegisterForDrag("LeftButton", "RightButton")
	header:SetScript("OnDragStart", function()
		headerDragging = true
		panel:StartMoving()
	end)
	header:SetScript("OnDragStop", function()
		panel:StopMovingOrSizing()
		SavePosition()
	end)
	header:SetScript("OnMouseUp", function()
		if headerDragging then
			headerDragging = false
			return
		end
		DismissUntilFood()
	end)
	header:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Click to hide until you have food. Drag to move. Feed hides this until Feed Pet Effect ends.", 1, 1, 1)
		GameTooltip:Show()
	end)
	header:SetScript("OnLeave", GameTooltip_Hide)
	panel.header = header
	panel.face = header:CreateTexture(nil, "ARTWORK")
	panel.face:SetTexture("Interface\\PetPaperDollFrame\\UI-PetHappiness")
	panel.face:SetSize(24, 24)
	panel.face:SetPoint("LEFT", 6, 0)
	panel.pet = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	panel.pet:SetPoint("TOPLEFT", 36, -2)
	panel.pet:SetPoint("RIGHT", -4, 0)
	panel.pet:SetJustifyH("LEFT")
	panel.mood = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.mood:SetPoint("TOPLEFT", panel.pet, "BOTTOMLEFT", 0, -1)
	panel.mood:SetPoint("RIGHT", -4, 0)
	panel.mood:SetJustifyH("LEFT")
	panel.status = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.status:SetPoint("TOPLEFT", panel.mood, "BOTTOMLEFT", 0, -1)
	panel.status:SetPoint("RIGHT", -4, 0)
	panel.status:SetJustifyH("LEFT")
	local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)
	close:SetScript("OnClick", function()
		DismissUntilFood()
	end)
	panel.close = close
	panel:EnableMouse(true)
	panel:RegisterForDrag("LeftButton", "RightButton")
	panel:SetScript("OnDragStart", panel.StartMoving)
	panel:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		SavePosition()
	end)
	for i = 1, MAX_FOODS do
		local row = CreateFrame("Frame", nil, panel)
		row:SetHeight(22)
		row:Hide()
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(18, 18)
		row.icon:SetPoint("LEFT", 2, 0)
		row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.label:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
		row.label:SetPoint("RIGHT", -64, 0)
		row.label:SetJustifyH("LEFT")
		row:EnableMouse(false)
		feedBtns[i] = row
	end
	ApplyPosition()
	panel:Hide()
end

local function BuildFeed()
	if Locked() or not panel then
		return
	end
	for i = 1, MAX_FOODS do
		local row = feedBtns[i]
		if row and not row.btn then
			local name = (i == 1) and "PAMAutoFeedButton" or ("PAMAutoFeedButton" .. i)
			local btn = CreateFrame("Button", name, row, "SecureActionButtonTemplate, UIPanelButtonTemplate")
			btn:SetSize(56, 20)
			btn:SetPoint("RIGHT", 0, 0)
			btn:SetText("Feed")
			ArmSecureFeed(btn)
			btn:Hide()
			row.btn = btn
			local hit = CreateFrame("Button", name .. "Hit", row, "SecureActionButtonTemplate")
			hit:SetPoint("TOPLEFT", 0, 0)
			hit:SetPoint("BOTTOMRIGHT", btn, "BOTTOMLEFT", -2, 0)
			ArmSecureFeed(hit)
			hit:Hide()
			row.hit = hit
		end
	end
end

local function EnsureFrames()
	Build()
	BuildFeed()
end

local function InCombat()
	if regenCombat or Locked() then
		return true
	end
	return UnitFlag(UnitAffectingCombat, "player")
end

function HidePopup()
	if not panel then
		return
	end
	if Locked() then
		return
	end
	snackOpen = false
	for i = 1, MAX_FOODS do
		SetRow(feedBtns[i], nil)
	end
	panel:Hide()
end

DismissUntilFood = function()
	local foods = FindFoods()
	snooze = true
	snoozeNeedFood = #foods == 0
	HidePopup()
end

local function ShouldShow()
	if not hunter then
		return false
	end
	if not db or not db.enabled then
		return false
	end
	if InCombat() then
		return false
	end
	if PlayerIsAFK() and not snackOpen then
		return false
	end
	if not HasHunterPet() or not KnowsFeedPet() then
		if not HasHunterPet() then
			snooze = false
			snoozeNeedFood = false
			snackOpen = false
		end
		return false
	end
	if PetIsEating() then
		return false
	end
	if snackOpen then
		return true
	end
	if not NeedsFood() then
		snooze = false
		snoozeNeedFood = false
		return false
	end
	if snooze then
		if snoozeNeedFood and #FindFoods() > 0 then
			snooze = false
			snoozeNeedFood = false
		else
			return false
		end
	end
	return true
end

local function Refresh()
	AF()
	if regenCombat or Locked() then
		return
	end
	EnsureFrames()
	if not panel then
		return
	end
	local show = ShouldShow()
	if not show then
		HidePopup()
		return
	end
	local h = Happiness() or 2
	local face = FACE[h] or FACE[2]
	local r, g, b = face[2], face[3], face[4]
	local petName = UnitName("pet")
	if type(petName) ~= "string" or Secret(petName) or petName == "" then
		petName = "?"
	end
	panel.pet:SetText(petName)
	panel.mood:SetText(string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, face[1]))
	panel.face:SetTexCoord(face[5], face[6], face[7], face[8])
	if panel.SetBackdropBorderColor then
		panel:SetBackdropBorderColor(r, g, b, 1)
	end
	local foods = FindFoods()
	local n = #foods > 0 and #foods or 0
	if n == 0 then
		panel.status:SetText("|cffff6060No food in bags|r")
	else
		panel.status:SetText("")
	end
	local justOpened = not panel:IsShown()
	if not Locked() then
		panel:SetWidth(280)
		panel:SetHeight(44 + 24 * math.max(n, 1))
		panel:Show()
	elseif not panel:IsShown() then
		return
	end
	if justOpened and not snackOpen then
		PlayAlertSound()
		if db and db.chat and ns.Print then
			ns.Print("Pet is hungry — click Feed.")
		end
	end
	if not Locked() then
		BuildFeed()
		local spell = SpellName(FEED_PET)
		if Secret(spell) or type(spell) ~= "string" or spell == "" then
			spell = "Feed Pet"
		end
		for i = 1, MAX_FOODS do
			local row = feedBtns[i]
			if row then
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", 10, -40 - (i - 1) * 24)
				row:SetPoint("TOPRIGHT", -10, -40 - (i - 1) * 24)
				if n > 0 and foods[i] then
					SetRow(row, foods[i], spell)
				else
					SetRow(row, nil)
				end
			end
		end
	end
end

-- Out of combat: real Hide first (still alpha 0, no flash), then chrome back to
-- normal, then Show only if still hungry.
local function AfterCombatHungerCheck()
	regenCombat = false
	if Locked() then
		return
	end
	AF()
	EnsureFrames()
	HidePopup()
	RestoreHungerChrome()
	if ShouldShow() then
		Refresh()
	end
end

function Schedule(delay)
	if regenCombat or Locked() then
		return
	end
	if pending then
		return
	end
	pending = true
	C_Timer.After(delay or 0.2, function()
		pending = false
		if regenCombat or Locked() then
			return
		end
		Refresh()
	end)
end

function WatchEatEnd(remaining)
	if eatWatch then
		return
	end
	local wait = PublicNumber(remaining) or 0
	if wait <= 0 then
		wait = FEED_FALLBACK
	elseif wait > 180 then
		wait = 180
	end
	eatWatch = true
	C_Timer.After(wait + 0.25, function()
		eatWatch = false
		local still = GetPetFeedingStatus()
		if still then
			WatchEatEnd(1)
			return
		end
		wasEating = false
		snooze = false
		snoozeNeedFood = false
		Schedule(0.2)
	end)
end

function ns.AutoFeedRefresh()
	Schedule(0.05)
end

function ns.AutoFeedOpenSnack()
	AF()
	if not hunter then
		if ns.Print then
			ns.Print("Hunters only.")
		end
		return
	end
	if regenCombat or Locked() then
		if ns.Print then
			ns.Print("Leave combat to feed.")
		end
		return
	end
	if not db or not db.enabled then
		if ns.Print then
			ns.Print("Turn on Auto Feed in options first.")
		end
		return
	end
	if not HasHunterPet() then
		if ns.Print then
			ns.Print("Pet is not out.")
		end
		return
	end
	if not KnowsFeedPet() then
		if ns.Print then
			ns.Print("You do not know Feed Pet.")
		end
		return
	end
	if PetIsEating() then
		if ns.Print then
			ns.Print("Pet is already eating.")
		end
		return
	end
	snackOpen = true
	snooze = false
	snoozeNeedFood = false
	Refresh()
end

function ns.AutoFeedResetPosition()
	AF()
	ResetPosition()
end

local function GetInfo(itemID)
	if C_Item and C_Item.GetItemInfo then
		return C_Item.GetItemInfo(itemID)
	end
end

local function ItemIsUnknown(itemID)
	if not itemID then
		return false
	end
	local name, _, _, _, _, _, _, _, _, icon = GetInfo(itemID)
	return not name or not icon
end

local function QueryItemFromServer(itemID)
	if not itemID then
		return
	end
	if C_Item and C_Item.RequestLoadItemDataByID then
		pcall(C_Item.RequestLoadItemDataByID, itemID)
	end
	local link = "item:" .. itemID .. ":0:0:0:0:0:0:0"
	if not queryTip then
		queryTip = CreateFrame("GameTooltip", "PAMAutoFeedQueryTip", UIParent, "GameTooltipTemplate")
		queryTip:SetOwner(UIParent, "ANCHOR_NONE")
		queryTip:HookScript("OnTooltipSetItem", function()
			if ns.AutoFeedRefreshBlacklist then
				ns.AutoFeedRefreshBlacklist()
			end
		end)
	end
	queryTip:SetOwner(UIParent, "ANCHOR_NONE")
	pcall(queryTip.SetHyperlink, queryTip, link)
end

local function ItemName(itemID)
	local name, _, quality, _, _, _, _, _, _, icon = GetInfo(itemID)
	if not name and ITEM_NAMES[itemID] then
		name = ITEM_NAMES[itemID]
	end
	return name or ("#" .. itemID), icon or 134400, quality or 1
end

local function QualityColor(quality)
	if GetItemQualityColor then
		local r, g, b = GetItemQualityColor(quality)
		if r then
			return r, g, b
		end
	end
	return 1, 1, 1
end

local function SkinGold(frame)
	if not frame.SetBackdrop then
		return
	end
	frame:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true,
		tileSize = 16,
		edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	frame:SetBackdropColor(0.05, 0.04, 0.02, 0.96)
	frame:SetBackdropBorderColor(0.55, 0.45, 0.2, 1)
end

local function MakeWindow(name, width, height, title)
	local frame = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
	frame:SetSize(width, height)
	frame:SetFrameStrata("DIALOG")
	frame:SetToplevel(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:SetClampedToScreen(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	SkinGold(frame)
	frame:SetPoint("CENTER")
	local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	text:SetPoint("TOP", 0, -12)
	text:SetText(title)
	frame.title = text
	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)
	frame.close = close
	frame:Hide()
	tinsert(UISpecialFrames, name)
	return frame
end

local function AddOnIsLoaded(name)
	if C_AddOns and C_AddOns.IsAddOnLoaded then
		local ok, v = pcall(C_AddOns.IsAddOnLoaded, name)
		if ok then
			return PublicBool(v)
		end
	end
	if IsAddOnLoaded then
		local ok, v = pcall(IsAddOnLoaded, name)
		if ok then
			return PublicBool(v)
		end
	end
	return false
end

local function ShowAfpWarn()
	if not afpWarn then
		local f = MakeWindow("PAMAutoFeedPetWarn", 340, 168, "Pet Ability Monitor")
		if f.close then
			f.close:Hide()
		end
		if f.title then
			f.title:ClearAllPoints()
			f.title:SetWidth(308)
			f.title:SetPoint("TOP", f, "TOP", 0, -12)
			f.title:SetText("Pet Ability Monitor")
			f.title:SetJustifyH("CENTER")
		end
		local function line(y, text)
			local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			fs:SetWidth(308)
			fs:SetHeight(18)
			fs:SetPoint("TOP", f, "TOP", 0, y)
			fs:SetText(text)
			fs:SetJustifyH("CENTER")
			fs:SetJustifyV("MIDDLE")
			return fs
		end
		line(-44, "Auto Feed Pet enabled")
		line(-68, "Addon incorporated into")
		line(-92, "Pet Ability Monitor please disable")
		local ok = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		ok:SetSize(80, 24)
		ok:SetPoint("BOTTOM", 0, 16)
		ok:SetText("OK")
		ok:SetScript("OnClick", function()
			f:Hide()
		end)
		afpWarn = f
	end
	pendingAfpWarn = false
	afpWarn:Show()
end

local function DisableStandaloneAutoFeedPet()
	local d
	if type(AutoFeedPet) == "table" and AutoFeedPet.GetDB then
		d = AutoFeedPet.GetDB()
	end
	if type(d) ~= "table" then
		d = _G.AutoFeedPetDB
	end
	if type(d) ~= "table" then
		_G.AutoFeedPetDB = {}
		d = _G.AutoFeedPetDB
	end
	d.enabled = false
	if type(AutoFeedPet) == "table" and AutoFeedPet.RefreshHunger then
		pcall(AutoFeedPet.RefreshHunger)
	end
end

local function WarnIfAutoFeedPet()
	if not hunter then
		return
	end
	if not AddOnIsLoaded("AutoFeedPet") then
		return
	end
	local d
	if type(AutoFeedPet) == "table" and AutoFeedPet.GetDB then
		d = AutoFeedPet.GetDB()
	end
	if type(d) ~= "table" then
		d = _G.AutoFeedPetDB
	end
	local on = true
	if type(d) == "table" and d.enabled == false then
		on = false
	end
	if not on then
		return
	end
	DisableStandaloneAutoFeedPet()
	if Locked() then
		pendingAfpWarn = true
		return
	end
	ShowAfpWarn()
end

local function ClearRows(list)
	for _, row in ipairs(list) do
		row:Hide()
	end
end

local function GetRow(list, parent, index, onClick)
	local row = list[index]
	if row then
		return row
	end
	row = CreateFrame("Button", nil, parent)
	row:SetHeight(22)
	row:SetPoint("LEFT", 2, 0)
	row:SetPoint("RIGHT", -2, 0)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(18, 18)
	row.icon:SetPoint("LEFT", 2, 0)
	row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.label:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
	row.label:SetPoint("RIGHT", -4, 0)
	row.label:SetJustifyH("LEFT")
	row.hl = row:CreateTexture(nil, "HIGHLIGHT")
	row.hl:SetAllPoints()
	row.hl:SetColorTexture(1, 0.82, 0.1, 0.18)
	row:SetScript("OnClick", function(self)
		if ItemIsUnknown(self.itemID) then
			QueryItemFromServer(self.itemID)
			if ns.Print then
				ns.Print(string.format("Querying item %s…", tostring(self.itemID)))
			end
		end
		onClick(self)
	end)
	row:SetScript("OnEnter", function(self)
		if not self.itemID then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if ItemIsUnknown(self.itemID) then
			GameTooltip:SetText(ItemName(self.itemID), 1, 1, 1)
			GameTooltip:AddLine("Unknown item. Click to query the server.", 1, 0.3, 0.3, true)
		else
			local ok = pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID)
			if not ok then
				GameTooltip:SetHyperlink("item:" .. self.itemID .. ":0:0:0:0:0:0:0")
			end
		end
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
	list[index] = row
	return row
end

local function FillList(child, rows, items, selectedID, setter)
	ClearRows(rows)
	local y = -2
	for i, entry in ipairs(items) do
		local row = GetRow(rows, child, i, function(self)
			setter(self.itemID)
		end)
		local name, icon, quality = ItemName(entry.id)
		local r, g, b = QualityColor(quality)
		row.itemID = entry.id
		row.icon:SetTexture(icon)
		if entry.count then
			row.label:SetText(string.format("%s  x%d", name, entry.count))
		else
			row.label:SetText(name)
		end
		row.label:SetTextColor(r, g, b)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 0, y)
		row:SetPoint("TOPRIGHT", 0, y)
		if selectedID and selectedID == entry.id then
			row:SetAlpha(1)
			if not row.sel then
				row.sel = row:CreateTexture(nil, "BACKGROUND")
				row.sel:SetAllPoints()
				row.sel:SetColorTexture(0.4, 0.7, 1, 0.25)
			end
			row.sel:Show()
		elseif row.sel then
			row.sel:Hide()
		end
		row:Show()
		y = y - 22
	end
	child:SetHeight(math.max(40, (#items * 22) + 8))
end

local function BagFoods()
	local seen, list = {}, {}
	if not (C_Container and C_Container.GetContainerNumSlots) then
		return list
	end
	for bag = 0, (NUM_BAG_SLOTS or 4) do
		local ok, slots = pcall(C_Container.GetContainerNumSlots, bag)
		for slot = 1, (ok and slots or 0) do
			local okID, itemID = pcall(C_Container.GetContainerItemID, bag, slot)
			itemID = okID and PublicNumber(itemID)
			if itemID and not seen[itemID] then
				local canEat
				if C_PetInfo and C_PetInfo.CanPetEatItem then
					local okEat, eat = pcall(C_PetInfo.CanPetEatItem, itemID)
					canEat = okEat and PublicBool(eat)
				end
				if canEat then
					seen[itemID] = true
					local okInfo, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
					if not okInfo or Secret(info) or type(info) ~= "table" then
						info = {}
					end
					table.insert(list, { id = itemID, count = PublicNumber(info.stackCount) or 1 })
				end
			elseif itemID and seen[itemID] then
				local okInfo, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
				if not okInfo or Secret(info) or type(info) ~= "table" then
					info = {}
				end
				local extra = PublicNumber(info.stackCount) or 1
				for _, e in ipairs(list) do
					if e.id == itemID then
						e.count = e.count + extra
						break
					end
				end
			end
		end
	end
	table.sort(list, function(a, b)
		local na = ItemName(a.id)
		local nb = ItemName(b.id)
		return na < nb
	end)
	return list
end

local function BlacklistItems()
	local d = AF()
	local list = {}
	if d and type(d.blacklist) == "table" then
		for id in pairs(d.blacklist) do
			if d.blacklist[id] then
				table.insert(list, { id = tonumber(id) or id })
			end
		end
	end
	table.sort(list, function(a, b)
		return ItemName(a.id) < ItemName(b.id)
	end)
	return list
end

local function RefreshBlacklistLists()
	if not blacklistFrame or not blScrollChild then
		return
	end
	FillList(blScrollChild, blRows, BlacklistItems(), selectedBl, function(id)
		selectedBl = id
		selectedBag = nil
		RefreshBlacklistLists()
	end)
	FillList(bagScrollChild, bagRows, BagFoods(), selectedBag, function(id)
		selectedBag = id
		selectedBl = nil
		RefreshBlacklistLists()
	end)
end
ns.AutoFeedRefreshBlacklist = RefreshBlacklistLists

local function MakeColumn(parent, title, x, y, w, h)
	local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	label:SetPoint("TOPLEFT", x, y)
	label:SetText(title)
	local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	box:SetPoint("TOPLEFT", x, y - 18)
	box:SetSize(w, h)
	SkinGold(box)
	local scroll = CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 6, -6)
	scroll:SetPoint("BOTTOMRIGHT", -28, 6)
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(w - 36, h)
	scroll:SetScrollChild(child)
	return child
end

local function BuildBlacklist()
	if blacklistFrame then
		return
	end
	blacklistFrame = MakeWindow("PAMAutoFeedBlacklist", 560, 420, "Food blacklist")
	blacklistFrame:SetPoint("CENTER", 40, -20)
	blScrollChild = MakeColumn(blacklistFrame, "Blacklisted", 14, -40, 250, 280)
	bagScrollChild = MakeColumn(blacklistFrame, "Food in bags", 292, -40, 250, 280)
	local add = CreateFrame("Button", nil, blacklistFrame, "UIPanelButtonTemplate")
	add:SetSize(160, 24)
	add:SetPoint("BOTTOMLEFT", 14, 44)
	add:SetText("Add to blacklist")
	add:SetScript("OnClick", function()
		local d = AF()
		if not d then
			return
		end
		local id = selectedBag
		if not id then
			if ns.Print then
				ns.Print("Select an item first.")
			end
			return
		end
		d.blacklist = d.blacklist or {}
		d.blacklist[id] = true
		selectedBl = id
		selectedBag = nil
		if ns.Print then
			ns.Print(string.format("Blacklisted %s.", ItemName(id)))
		end
		Schedule(0.05)
		RefreshBlacklistLists()
	end)
	local remove = CreateFrame("Button", nil, blacklistFrame, "UIPanelButtonTemplate")
	remove:SetSize(180, 24)
	remove:SetPoint("LEFT", add, "RIGHT", 8, 0)
	remove:SetText("Remove from blacklist")
	remove:SetScript("OnClick", function()
		local d = AF()
		if not d or not d.blacklist then
			return
		end
		local id = selectedBl or selectedBag
		if not id or not d.blacklist[id] then
			if ns.Print then
				ns.Print("Select an item first.")
			end
			return
		end
		d.blacklist[id] = nil
		if ns.Print then
			ns.Print(string.format("Removed %s from blacklist.", ItemName(id)))
		end
		selectedBl = nil
		Schedule(0.05)
		RefreshBlacklistLists()
	end)
	blacklistFrame:SetScript("OnShow", RefreshBlacklistLists)
	local ev = CreateFrame("Frame", nil, blacklistFrame)
	ev:RegisterEvent("BAG_UPDATE_DELAYED")
	ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	pcall(ev.RegisterEvent, ev, "ITEM_DATA_LOAD_RESULT")
	ev:SetScript("OnEvent", function()
		if blacklistFrame:IsShown() then
			RefreshBlacklistLists()
		end
	end)
end

function ns.AutoFeedToggleBlacklist()
	BuildBlacklist()
	if blacklistFrame:IsShown() then
		blacklistFrame:Hide()
		return
	end
	blacklistFrame:Show()
	RefreshBlacklistLists()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, event, arg1)
	if event == "PLAYER_LOGIN" then
		local _, class = UnitClass("player")
		hunter = class == "HUNTER"
		if not hunter then
			return
		end
		AF()
		if db then
			if type(db.blacklist) ~= "table" then
				db.blacklist = {}
				for id in pairs(DEFAULT_BLACKLIST) do
					db.blacklist[id] = true
				end
			end
			db.blacklist[43571] = nil
			if type(db.used) ~= "table" then
				db.used = {}
			end
		end
		ev:RegisterEvent("PLAYER_ENTERING_WORLD")
		ev:RegisterEvent("PLAYER_REGEN_ENABLED")
		ev:RegisterEvent("PLAYER_REGEN_DISABLED")
		ev:RegisterEvent("UNIT_HAPPINESS")
		ev:RegisterEvent("UNIT_PET")
		ev:RegisterEvent("PET_UI_UPDATE")
		ev:RegisterEvent("BAG_UPDATE_DELAYED")
		ev:RegisterEvent("PLAYER_FLAGS_CHANGED")
		ev:RegisterEvent("UNIT_AURA")
		if C_Timer and C_Timer.NewTicker then
			C_Timer.NewTicker(15, function()
				if not regenCombat and not Locked() then
					Refresh()
				end
			end)
		end
		regenCombat = Locked()
		if not regenCombat then
			Schedule(1)
		end
		if C_Timer and C_Timer.After then
			C_Timer.After(1.5, WarnIfAutoFeedPet)
		else
			WarnIfAutoFeedPet()
		end
		return
	end
	if not hunter then
		return
	end
	if event == "PLAYER_REGEN_DISABLED" then
		regenCombat = true
		ParkHungerForCombat()
		return
	end
	if event == "PLAYER_REGEN_ENABLED" then
		AfterCombatHungerCheck()
		if pendingAfpWarn then
			ShowAfpWarn()
		end
		return
	end
	if event == "UNIT_AURA" then
		if Secret(arg1) or arg1 ~= "pet" then
			return
		end
		local eating, remaining = GetPetFeedingStatus()
		if eating then
			wasEating = true
			if not regenCombat and not Locked() then
				HidePopup()
			end
			WatchEatEnd(remaining)
			return
		end
		if wasEating then
			wasEating = false
			snooze = false
			snoozeNeedFood = false
			if not regenCombat and not Locked() then
				Schedule(0.2)
			end
			return
		end
		if regenCombat or Locked() then
			return
		end
	end
	if regenCombat or Locked() then
		return
	end
	if event == "UNIT_PET" and arg1 ~= "player" then
		return
	end
	if event == "PLAYER_FLAGS_CHANGED" and arg1 and arg1 ~= "player" then
		return
	end
	Schedule(event == "PLAYER_ENTERING_WORLD" and 3 or 0.2)
end)
