-- Tracker Selector. Bar seat: #showtooltip + /cast selected Track + /click to open the list.
-- PAM names only. Do not copy Unfold frames or macros.

local ADDON, ns = ...

local TRACK_ORDER = { 1494, 19878, 19879, 19880, 19882, 19883, 19884, 19885 }
local TRACK_IDS = {}
for i = 1, #TRACK_ORDER do
	TRACK_IDS[TRACK_ORDER[i]] = true
end
local MACRO_NAME = "ZPAM"
local OLD_MACROS = { "PAM Tracking", "ZPAM-PROXY" }
local CLICKER_NAME = "PetAbilityMonitorFlyoutClick"
local SLOT_SIZE = 36
local SLOT_GAP = 6
local MAX_SLOT = 12
local ARROW_ATLAS = {
	normal = "UI-HUD-ActionBar-Flyout",
	over = "UI-HUD-ActionBar-Flyout-Mouseover",
}
local ARROW_FALLBACK = "Interface\\Buttons\\ActionBarFlyoutButton"
local DIRS = {
	up = { point = "BOTTOM", rel = "TOP", x = 0, y = 1, rot = 0 },
	down = { point = "TOP", rel = "BOTTOM", x = 0, y = -1, rot = math.pi },
	left = { point = "RIGHT", rel = "LEFT", x = -1, y = 0, rot = math.pi / 2 },
	right = { point = "LEFT", rel = "RIGHT", x = 1, y = 0, rot = -math.pi / 2 },
}
local BAR_PREFIX = {
	"ActionButton",
	"BonusActionButton",
	"MultiBarBottomLeftButton",
	"MultiBarBottomRightButton",
	"MultiBarRightButton",
	"MultiBarLeftButton",
	"MultiBar5Button",
	"MultiBar6Button",
	"MultiBar7Button",
}

local clicker
local fly
local arrow
local spellBtns = {}
local anchor
local pending
local markedName
local arrowHooked = {}
local ours
local queued
local scrubbed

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

local function Locked()
	if ns.IsLockdown then
		return ns.IsLockdown()
	end
	if not InCombatLockdown then
		return false
	end
	local ok, v = pcall(InCombatLockdown)
	if not ok then
		return true
	end
	return Readable(v) and true or false
end

local function DB()
	if ns.EnsureDB then
		return ns.EnsureDB()
	end
	return _G.PetAbilityMonitorDB
end

local function SpellName(spellId)
	if type(spellId) ~= "number" then
		return ""
	end
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, spellId)
		if ok and type(info) == "table" then
			local name = Readable(info.name)
			if type(name) == "string" then
				return name
			end
		end
	end
	if GetSpellInfo then
		local ok, name = pcall(GetSpellInfo, spellId)
		if ok then
			name = Readable(name)
			if type(name) == "string" then
				return name
			end
		end
	end
	return ""
end

local function SpellIcon(spellId)
	if type(spellId) ~= "number" then
		return 132328
	end
	if C_Spell and C_Spell.GetSpellTexture then
		local ok, tex = pcall(C_Spell.GetSpellTexture, spellId)
		if ok then
			tex = Readable(tex)
			if tex then
				return tex
			end
		end
	end
	if GetSpellTexture then
		local ok, tex = pcall(GetSpellTexture, spellId)
		if ok then
			tex = Readable(tex)
			if tex then
				return tex
			end
		end
	end
	return 132328
end

local function SpellKnown(spellId)
	if IsSpellKnownOrOverridesKnown then
		local ok, v = pcall(IsSpellKnownOrOverridesKnown, spellId)
		if ok and Readable(v) then
			return true
		end
	end
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, v = pcall(C_SpellBook.IsSpellKnown, spellId)
		if ok and Readable(v) then
			return true
		end
	end
	if IsPlayerSpell then
		local ok, v = pcall(IsPlayerSpell, spellId)
		if ok and Readable(v) then
			return true
		end
	end
	return false
end

local function BuffAt(i)
	local CU = C_UnitAuras
	if not CU then
		return nil
	end
	if CU.GetBuffDataByIndex then
		local ok, aura = pcall(CU.GetBuffDataByIndex, "player", i)
		if ok then
			return aura
		end
	end
	if CU.GetAuraDataByIndex then
		local ok, aura = pcall(CU.GetAuraDataByIndex, "player", i, "HELPFUL")
		if ok then
			return aura
		end
	end
end

local function FindBuffIndex(spellId)
	for i = 1, 40 do
		local aura = BuffAt(i)
		if not aura then
			break
		end
		if Readable(aura.spellId) == spellId then
			return i
		end
	end
end

local function HasTrackAura(spellId)
	if type(spellId) ~= "number" then
		return false
	end
	local CU = C_UnitAuras
	if CU and CU.GetPlayerAuraBySpellID then
		local ok, aura = pcall(CU.GetPlayerAuraBySpellID, spellId)
		if ok and aura then
			return true
		end
	end
	return FindBuffIndex(spellId) ~= nil
end

local function CancelTrack(spellId)
	local i = FindBuffIndex(spellId)
	if i then
		pcall(CancelUnitBuff, "player", i)
	end
end

local function KnownTracks()
	local rows = {}
	for i = 1, #TRACK_ORDER do
		local id = TRACK_ORDER[i]
		if SpellKnown(id) then
			local name = SpellName(id)
			if name ~= "" then
				rows[#rows + 1] = {
					id = id,
					name = name,
					sortName = strlower(name),
					icon = SpellIcon(id),
				}
			end
		end
	end
	table.sort(rows, function(a, b)
		if a.sortName == b.sortName then
			return a.id < b.id
		end
		if strcmputf8i then
			return strcmputf8i(a.name, b.name) < 0
		end
		return a.sortName < b.sortName
	end)
	return rows
end

local function SelectedSpell()
	local sv = DB()
	local want = sv and sv.trackingFlyoutSpell
	local rows = KnownTracks()
	if type(want) == "number" then
		for i = 1, #rows do
			if rows[i].id == want then
				return rows[i], rows
			end
		end
	end
	if rows[1] then
		if sv then
			sv.trackingFlyoutSpell = rows[1].id
		end
		return rows[1], rows
	end
	return nil, rows
end

local function SetSelected(spellId)
	local sv = DB()
	if sv and type(spellId) == "number" then
		sv.trackingFlyoutSpell = spellId
	end
end

local function PrepCast(btn, spellId)
	if not btn or type(spellId) ~= "number" then
		return
	end
	local name = SpellName(spellId)
	if TRACK_IDS[spellId] and HasTrackAura(spellId) then
		if Locked() then
			if name ~= "" then
				btn:SetAttribute("type", "macro")
				btn:SetAttribute("macrotext", "/cancelaura " .. name)
			else
				btn:SetAttribute("type", nil)
			end
		else
			CancelTrack(spellId)
			btn:SetAttribute("type", nil)
		end
		return
	end
	if name == "" then
		return
	end
	btn:SetAttribute("macrotext", nil)
	btn:SetAttribute("type", "spell")
	btn:SetAttribute("spell", name)
end

local function MacroIndex(name)
	if not GetMacroIndexByName then
		return 0
	end
	local ok, found = pcall(GetMacroIndexByName, name)
	found = ok and Readable(found)
	if type(found) == "number" and found > 0 then
		return found
	end
	return 0
end

local function OpenClicks()
	return "/click [btn:2,mod:shift] " .. CLICKER_NAME .. " RightButton\n/click [btn:2,nomod:shift] " .. CLICKER_NAME .. " LeftButton"
end

local function MacroBody()
	local row = SelectedSpell()
	local name = row and row.name or ""
	if name == "" then
		return OpenClicks()
	end
	local left = "/cast [btn:1] " .. name
	if TRACK_IDS[row.id] and HasTrackAura(row.id) then
		left = "/cancelaura [btn:1] " .. name
	end
	return "#showtooltip " .. name .. "\n" .. left .. "\n" .. OpenClicks()
end

local function MacroIcon()
	local row = SelectedSpell()
	return row and row.icon or "Ability_Tracking"
end

local function WriteMacro(body, make)
	if Locked() or not body then
		return MacroIndex(MACRO_NAME)
	end
	local idx = MacroIndex(MACRO_NAME)
	local icon = MacroIcon()
	ours = true
	if idx == 0 then
		if not make or not CreateMacro then
			ours = false
			return 0
		end
		local n = 0
		if GetNumMacros then
			n = tonumber(Readable(GetNumMacros())) or 0
		end
		if n >= (MAX_ACCOUNT_MACROS or 120) then
			ours = false
			return 0
		end
		pcall(CreateMacro, MACRO_NAME, icon, body)
		ours = false
		return MacroIndex(MACRO_NAME)
	end
	if EditMacro then
		local ok, _, _, cur = pcall(GetMacroInfo, idx)
		cur = ok and Readable(cur)
		if cur ~= body then
			pcall(EditMacro, idx, MACRO_NAME, icon, body)
		end
	end
	ours = false
	return idx
end

local function EnsureMacro(make)
	if make or MacroIndex(MACRO_NAME) > 0 then
		return WriteMacro(MacroBody(), true)
	end
	return 0
end

local function ScrubOldMacros()
	if Locked() or not DeleteMacro then
		return
	end
	for i = 1, #OLD_MACROS do
		if MacroIndex(OLD_MACROS[i]) > 0 then
			pcall(DeleteMacro, OLD_MACROS[i])
		end
	end
end

local function ActionSlot(btn)
	local slot = btn.action
	if type(slot) ~= "number" and btn.GetAttribute then
		local ok, v = pcall(btn.GetAttribute, btn, "action")
		if ok then
			slot = tonumber(Readable(v))
		end
	end
	if type(slot) == "number" then
		return slot
	end
end

local function SlotMacroName(slot)
	if type(slot) ~= "number" then
		return
	end
	if GetActionText then
		local ok, v = pcall(GetActionText, slot)
		v = ok and Readable(v)
		if type(v) == "string" and v ~= "" then
			return v
		end
	end
	if not GetActionInfo then
		return
	end
	local ok, kind, id = pcall(GetActionInfo, slot)
	if not ok then
		return
	end
	kind, id = Readable(kind), Readable(id)
	if kind == "macro" and type(id) == "number" and GetMacroInfo then
		local ok2, n = pcall(GetMacroInfo, id)
		if ok2 then
			return Readable(n)
		end
	end
end

local function Candidates()
	local list, seen = {}, {}
	local function add(btn)
		if btn and not seen[btn] then
			seen[btn] = true
			list[#list + 1] = btn
		end
	end
	for p = 1, #BAR_PREFIX do
		for i = 1, 12 do
			add(_G[BAR_PREFIX[p] .. i])
		end
	end
	for i = 1, 120 do
		add(_G["BT4Button" .. i])
		add(_G["DominosActionButton" .. i])
	end
	if EnumerateFrames then
		local f = EnumerateFrames()
		while f do
			if type(rawget(f, "action")) == "number" then
				add(f)
			end
			f = EnumerateFrames(f)
		end
	end
	return list
end

local function FindAnchor()
	for _, btn in ipairs(Candidates()) do
		if btn.IsVisible and btn:IsVisible() and SlotMacroName(ActionSlot(btn)) == MACRO_NAME then
			return btn
		end
	end
end

local function Child(btn, key, suffix)
	local obj = rawget(btn, key)
	if type(obj) == "table" then
		return obj
	end
	if btn.GetName then
		local n = btn:GetName()
		if type(n) == "string" then
			return _G[n .. suffix]
		end
	end
end

local function PaintAnchor()
	local row = SelectedSpell()
	local icon = Child(anchor, "icon", "Icon") or Child(anchor, "Icon", "Icon")
	if icon and icon.SetTexture and row then
		pcall(icon.SetTexture, icon, row.icon)
	end
end

local function MarkName(btn)
	if markedName and markedName ~= btn then
		local old = Child(markedName, "Name", "Name")
		if old and old.SetAlpha then
			old:SetAlpha(1)
		end
	end
	markedName = btn
	if btn then
		local fs = Child(btn, "Name", "Name")
		if fs and fs.SetAlpha then
			fs:SetAlpha(0)
		end
	end
end

local function Skin(b)
	b:SetSize(SLOT_SIZE, SLOT_SIZE)
	if not b.icon then
		b.icon = b:CreateTexture(nil, "BACKGROUND")
		b.icon:SetAllPoints()
		b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	end
	if not b.nt then
		local n = b:CreateTexture(nil, "ARTWORK")
		n:SetTexture("Interface\\Buttons\\UI-Quickslot2")
		n:SetPoint("CENTER")
		n:SetSize(SLOT_SIZE * 64 / 36, SLOT_SIZE * 64 / 36)
		b.nt = n
	end
	b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
	b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
end

local function NormDir(d)
	if type(d) == "string" then
		d = strlower(d)
		if DIRS[d] then
			return d
		end
	end
end

local function AskDir(obj)
	if type(obj) ~= "table" then
		return
	end
	local function take(ok, v)
		if ok then
			return NormDir(Readable(v))
		end
	end
	if obj.GetAttribute then
		local d = take(pcall(obj.GetAttribute, obj, "flyoutDirection"))
		if d then
			return d
		end
	end
	if obj.GetSpellFlyoutDirection then
		local d = take(pcall(obj.GetSpellFlyoutDirection, obj))
		if d then
			return d
		end
	end
	if obj.GetPopupDirection then
		local d = take(pcall(obj.GetPopupDirection, obj))
		if d then
			return d
		end
	end
end

local function InferDir(btn)
	if type(btn) ~= "table" or not btn.GetCenter then
		return "up"
	end
	local ok, cx, cy = pcall(btn.GetCenter, btn)
	if not ok then
		return "up"
	end
	cx, cy = Readable(cx), Readable(cy)
	local ux
	if UIParent.GetCenter then
		local ok2, a = pcall(UIParent.GetCenter, UIParent)
		if ok2 then
			ux = Readable(a)
		end
	end
	local parent = btn.GetParent and btn:GetParent()
	local vertical
	if parent and parent.GetWidth and parent.GetHeight then
		local w, h = parent:GetWidth(), parent:GetHeight()
		vertical = type(w) == "number" and type(h) == "number" and h > (w * 1.4)
	end
	local name = btn.GetName and btn:GetName()
	if not vertical and type(name) == "string" then
		vertical = name:find("MultiBarRight", 1, true) or name:find("MultiBarLeft", 1, true)
	end
	if vertical then
		if type(cx) == "number" and type(ux) == "number" and cx > ux then
			return "left"
		end
		return "right"
	end
	if type(cx) == "number" and type(cy) == "number" then
		local uw, uh = UIParent:GetWidth() or 0, UIParent:GetHeight() or 0
		local fromRight, fromLeft = uw - cx, cx
		local fromTop, fromBottom = uh - cy, cy
		local m = math.min(fromLeft, fromRight, fromTop, fromBottom)
		if m == fromRight then
			return "left"
		end
		if m == fromLeft then
			return "right"
		end
		if m == fromTop then
			return "down"
		end
	end
	return "up"
end

local function FlyDir(btn)
	local d = AskDir(btn)
	if d then
		return d
	end
	if type(btn) == "table" then
		local parent
		if btn.GetParent then
			local ok, v = pcall(btn.GetParent, btn)
			if ok then
				parent = v
			end
		end
		d = AskDir(btn.bar) or AskDir(btn.header) or AskDir(parent)
		if d then
			return d
		end
	end
	return InferDir(btn)
end

local function PaintArrow(tex, atlas)
	if not tex then
		return
	end
	if tex.SetAtlas and type(atlas) == "string" and pcall(tex.SetAtlas, tex, atlas, true) then
		return
	end
	if tex.SetTexture then
		pcall(tex.SetTexture, tex, ARROW_FALLBACK)
	end
end

local function HideStockArrow(btn)
	if Locked() or type(btn) ~= "table" then
		return
	end
	local function hide(obj)
		if obj and obj.Hide then
			pcall(obj.Hide, obj)
		end
	end
	hide(btn.Arrow)
	hide(btn.FlyoutArrow)
	local box = btn.FlyoutArrowContainer
	if type(box) == "table" then
		hide(box)
		hide(box.FlyoutArrowNormal)
		hide(box.FlyoutArrowPushed)
		hide(box.FlyoutArrowHighlight)
	end
end

local function PlaceArrow()
	if not arrow then
		return
	end
	if not anchor then
		arrow:Hide()
		return
	end
	local dir = DIRS[FlyDir(anchor)] or DIRS.up
	local open = fly and fly.IsShown and fly:IsShown()
	local over = not open and anchor.IsMouseOver and anchor:IsMouseOver()
	PaintArrow(arrow.tex, over and ARROW_ATLAS.over or ARROW_ATLAS.normal)
	local w, h = arrow.tex:GetSize()
	if type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then
		arrow:SetSize(w, h)
	end
	local rot = dir.rot or 0
	if open then
		rot = rot + math.pi
	end
	if arrow.tex.SetRotation then
		pcall(arrow.tex.SetRotation, arrow.tex, rot)
	end
	if open then
		arrow:SetFrameStrata("DIALOG")
		arrow:SetFrameLevel(20)
	else
		arrow:SetFrameStrata("HIGH")
	end
	local dist = open and -2 or 1
	arrow:ClearAllPoints()
	arrow:SetPoint("CENTER", anchor, dir.rel, dir.x * dist, dir.y * dist)
	arrow:Show()
	HideStockArrow(anchor)
end

local function WatchAnchor(btn)
	if type(btn) ~= "table" or arrowHooked[btn] or not btn.HookScript then
		return
	end
	arrowHooked[btn] = true
	pcall(btn.HookScript, btn, "OnEnter", PlaceArrow)
	pcall(btn.HookScript, btn, "OnLeave", PlaceArrow)
end

local function EnsureUI()
	if clicker then
		return
	end
	clicker = CreateFrame("Button", CLICKER_NAME, UIParent, "SecureHandlerClickTemplate")
	clicker:SetSize(1, 1)
	clicker:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", -10, -10)
	clicker:EnableMouse(false)
	clicker:RegisterForClicks("AnyUp", "AnyDown")
	fly = CreateFrame("Frame", "PetAbilityMonitorFlyoutMenu", UIParent)
	fly:Hide()
	fly:SetFrameStrata("DIALOG")
	fly:SetSize(SLOT_SIZE, SLOT_SIZE)
	fly:SetScript("OnShow", PlaceArrow)
	fly:SetScript("OnHide", PlaceArrow)
	local bg = fly:CreateTexture(nil, "BACKGROUND")
	if bg.SetAtlas then
		bg:SetAtlas("common-dropdown-bg")
	end
	bg:SetPoint("TOPLEFT", -11, 8)
	bg:SetPoint("BOTTOMRIGHT", 11, -13)
	bg:SetAlpha(0.5)
	arrow = CreateFrame("Frame", "PetAbilityMonitorFlyoutArrow", UIParent)
	arrow:Hide()
	arrow:SetSize(16, 16)
	arrow:SetFrameStrata("HIGH")
	arrow:EnableMouse(false)
	arrow.tex = arrow:CreateTexture(nil, "OVERLAY")
	arrow.tex:SetAllPoints()
	PaintArrow(arrow.tex, ARROW_ATLAS.normal)
	if SecureHandlerSetFrameRef then
		SecureHandlerSetFrameRef(clicker, "fly", fly)
	end
	clicker:SetAttribute("_onclick", [[
		local mine = self:GetFrameRef("fly")
		if not mine then
			return
		end
		if button == "RightButton" then
			self:SetAttribute("pinned", 1)
			mine:Show()
			return
		end
		self:SetAttribute("pinned", nil)
		if mine:IsShown() then
			mine:Hide()
		else
			mine:Show()
		end
	]])
	for i = 1, MAX_SLOT do
		local s = CreateFrame("Button", "PetAbilityMonitorFlyoutSlot" .. i, fly, "SecureActionButtonTemplate")
		Skin(s)
		s:RegisterForClicks("AnyUp", "AnyDown")
		s:SetAttribute("type", "spell")
		s:SetScript("PreClick", function(self, button, down)
			if down == false or button ~= "LeftButton" then
				return
			end
			PrepCast(self, self.pamSpellId)
		end)
		s:SetScript("OnMouseDown", function(self, button)
			if button ~= "RightButton" or type(self.pamSpellId) ~= "number" then
				return
			end
			SetSelected(self.pamSpellId)
			PaintAnchor()
			if not Locked() then
				EnsureMacro(true)
			end
		end)
		if SecureHandlerWrapScript then
			SecureHandlerWrapScript(s, "OnClick", clicker, [[
				if button == "RightButton" then
					return false
				end
				return nil, down and "down" or "up"
			]], [[
				if message == "up" then
					if owner:GetAttribute("pinned") then
						return
					end
					local mine = owner:GetFrameRef("fly")
					if mine then
						mine:Hide()
					end
				end
			]])
		end
		s:SetScript("OnEnter", function(self)
			if not self.pamSpellId then
				return
			end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if not pcall(GameTooltip.SetSpellByID, GameTooltip, self.pamSpellId) then
				GameTooltip:SetText(self.pamName or "")
			end
			GameTooltip:AddLine("Left-click uses this. Right-click selects it.", nil, nil, nil, true)
			GameTooltip:Show()
		end)
		s:SetScript("OnLeave", GameTooltip_Hide)
		s:Hide()
		spellBtns[i] = s
	end
end

local function LayoutFly()
	if Locked() then
		return
	end
	EnsureUI()
	local _, rows = SelectedSpell()
	rows = rows or {}
	local n = #rows
	if n < 1 then
		n = 1
	end
	local dir = DIRS[FlyDir(anchor)] or DIRS.up
	local long = n * SLOT_SIZE + (n - 1) * SLOT_GAP
	if dir.x ~= 0 then
		fly:SetSize(long, SLOT_SIZE)
	else
		fly:SetSize(SLOT_SIZE, long)
	end
	for i = 1, MAX_SLOT do
		local s = spellBtns[i]
		local row = rows[i]
		if row then
			s:ClearAllPoints()
			if i == 1 then
				s:SetPoint(dir.point, fly, dir.point, 0, 0)
			else
				s:SetPoint(dir.point, spellBtns[i - 1], dir.rel, dir.x * SLOT_GAP, dir.y * SLOT_GAP)
			end
			s.pamSpellId = row.id
			s.pamName = row.name
			s:SetAttribute("type", "spell")
			s:SetAttribute("spell", row.name)
			s.icon:SetTexture(row.icon)
			s:Show()
		else
			s.pamSpellId = nil
			s:SetAttribute("spell", nil)
			s:Hide()
		end
	end
	fly:ClearAllPoints()
	if anchor then
		fly:SetPoint(dir.point, anchor, dir.rel, dir.x * SLOT_GAP, dir.y * SLOT_GAP)
	else
		fly:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 180)
	end
	PlaceArrow()
end

local function Apply()
	if Locked() then
		pending = true
		return
	end
	pending = false
	EnsureUI()
	if not scrubbed then
		scrubbed = true
		ScrubOldMacros()
	end
	EnsureMacro(true)
	anchor = FindAnchor()
	if not anchor then
		if fly then
			fly:Hide()
		end
		if clicker then
			clicker:SetAttribute("pinned", nil)
		end
		if arrow then
			arrow:Hide()
		end
		MarkName(nil)
		return
	end
	MarkName(anchor)
	WatchAnchor(anchor)
	PaintAnchor()
	LayoutFly()
end

local function ApplySoon()
	if queued then
		return
	end
	queued = true
	local function run()
		queued = false
		Apply()
	end
	if C_Timer and C_Timer.After then
		C_Timer.After(0.4, run)
	else
		run()
	end
end

function ns.PickupTrackingFlyout()
	if Locked() then
		if ns.Print then
			ns.Print("Leave combat first.")
		end
		return
	end
	EnsureUI()
	local idx = EnsureMacro(true)
	if idx > 0 and PickupMacro then
		ClearCursor()
		pcall(PickupMacro, idx)
		if ns.Print then
			ns.Print("Drop Tracker Selector on an action bar. Left-click uses the selected Track. Right-click opens the list. Shift-right-click keeps it open.")
		end
	elseif ns.Print then
		ns.Print("Could not make the Tracker Selector macro (account macro slots full?).")
	end
end

ns.ApplyTrackingFlyout = ApplySoon

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(self, event, unit)
	if event == "PLAYER_ENTERING_WORLD" then
		self:RegisterEvent("SPELLS_CHANGED")
		self:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
		self:RegisterEvent("ACTIONBAR_PAGE_CHANGED")
		self:RegisterEvent("UPDATE_MACROS")
		self:RegisterEvent("PLAYER_REGEN_ENABLED")
		self:RegisterEvent("UNIT_AURA")
		ApplySoon()
	elseif event == "PLAYER_REGEN_ENABLED" then
		if pending then
			ApplySoon()
		else
			EnsureMacro()
		end
	elseif event == "UPDATE_MACROS" then
		if ours then
			return
		end
		ApplySoon()
	elseif event == "UNIT_AURA" then
		if Readable(unit) ~= "player" then
			return
		end
		if Locked() then
			pending = true
			return
		end
		ApplySoon()
	else
		if Locked() then
			pending = true
			return
		end
		ApplySoon()
	end
end)
