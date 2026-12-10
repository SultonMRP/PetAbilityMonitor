-- Esc → AddOns canvas. Lua 5.1: ≤200 locals per function, ≤60 upvalues.
-- Widgets live on ns.opt. One pane fill function each — do not dump the whole page into ns.BuildOptions.
local ADDON, ns = ...

local OPT_NAV_CATALOG = {
	{ id = "look", title = "Pet status icons", blurb = "Growl and stance icons. Show or hide, fade, and size." },
	{ id = "sound", title = "Sound", blurb = "Learn ping. Checkbox on plays the selected list item." },
	{ id = "popup", title = "Pop-up", blurb = "Learn toast. Scale resizes from center." },
	{ id = "stance", title = "Stance", blurb = "Aggro Check when a pet comes out on Assist, and the Assist tooltip." },
	{ id = "threat", title = "Threat", blurb = "Combat percent left of Growl: how far ahead the pet is of you." },
	{ id = "autofeed", title = "Auto Feed", blurb = "Hunger popup with a Feed button. Disable Auto Feed Pet if both addons are loaded." },
	{ id = "beasttrain", title = "Beast Training", blurb = "Search on the Beast Training spell window." },
	{ id = "flyout", title = "Tracker Selector", blurb = "Put Tracker Selector on a bar. Left-click uses the selected Track. Right-click opens the list. Shift-right-click keeps the list open until you right-click the bar icon again. Remove it from the bar when you do not want it." },
	{ id = "macros", title = "Macros", blurb = "Character macro to toggle Growl autocast. Bind it yourself." },
}

local opt = {}
ns.opt = opt
local sliderSeq = 0

local function DB()
	if ns.EnsureDB then
		return ns.EnsureDB()
	end
	return _G.PetAbilityMonitorDB
end

local function Locked()
	return ns.IsLockdown and ns.IsLockdown()
end

local function OptNavKnown(id)
	for i = 1, #OPT_NAV_CATALOG do
		if OPT_NAV_CATALOG[i].id == id then
			return OPT_NAV_CATALOG[i]
		end
	end
end

function ns.NormalizeOptNavOrder(sv)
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

function ns.LockOptionControls(locked)
	SetSliderUsable(opt.alphaWrap, not locked)
	SetSliderUsable(opt.scaleWrap, not locked)
	SetSliderUsable(opt.popupScaleWrap, not locked)
	SetSliderUsable(opt.threatAlphaWrap, not locked)
	local btn = opt.growlToggleBtn
	if btn then
		if locked then
			if btn.Disable then
				btn:Disable()
			end
		elseif btn.Enable then
			btn:Enable()
		end
	end
	local reset = opt.autoFeedResetBtn
	if reset then
		if locked then
			if reset.Disable then
				reset:Disable()
			end
		elseif reset.Enable then
			reset:Enable()
		end
	end
	local place = opt.trackingFlyoutPlaceBtn
	if place then
		if locked then
			if place.Disable then
				place:Disable()
			end
		elseif place.Enable then
			place:Enable()
		end
	end
end

local function Tip(frame, title, body)
	frame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(title, 1, 1, 1)
		GameTooltip:AddLine(body, nil, nil, nil, true)
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", GameTooltip_Hide)
end

local function CheckLabel(cb, parent, text)
	local fs = cb.Text or cb.text
	if not fs then
		fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		cb.Text = fs
	elseif fs.SetFontObject and GameFontHighlight then
		fs:SetFontObject(GameFontHighlight)
	end
	fs:ClearAllPoints()
	fs:SetPoint("LEFT", cb, "RIGHT", 8, 0)
	fs:SetJustifyH("LEFT")
	fs:SetText(text)
	fs:SetTextColor(1, 1, 1)
	return fs
end

local function MakeCheck(parent, text, after, yOff)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	cb:SetSize(26, 26)
	if after then
		cb:SetPoint("TOPLEFT", after, "BOTTOMLEFT", 0, yOff or -8)
	else
		cb:SetPoint("TOPLEFT", parent.heading, "BOTTOMLEFT", -4, -16)
	end
	cb.label = CheckLabel(cb, parent, text)
	return cb
end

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
		if Locked() then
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
		SetSliderUsable(wrap, not Locked())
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

function ns.RefreshOptionControls()
	local sv = DB()
	if not sv then
		return
	end
	local function bump(w)
		if w and w.Refresh then
			w:Refresh()
		end
	end
	bump(opt.showIconsCheck)
	if opt.alphaWrap and opt.alphaWrap.Refresh then
		opt.alphaWrap.Refresh()
	end
	if opt.scaleWrap and opt.scaleWrap.Refresh then
		opt.scaleWrap.Refresh()
	end
	bump(opt.soundCb)
	if opt.soundDrop and opt.soundDrop.Refresh then
		opt.soundDrop:Refresh()
	end
	bump(opt.popupCb)
	if opt.popupScaleWrap and opt.popupScaleWrap.Refresh then
		opt.popupScaleWrap.Refresh()
	end
	bump(opt.stanceCheckCb)
	bump(opt.stanceReportCb)
	bump(opt.assistLieCheck)
	bump(opt.threatCb)
	bump(opt.threatGroupCb)
	bump(opt.threatPlayerCb)
	bump(opt.threatAlertCb)
	bump(opt.threatExtCb)
	if opt.threatAlphaWrap and opt.threatAlphaWrap.Refresh then
		opt.threatAlphaWrap.Refresh()
	end
	bump(opt.autoFeedCb)
	bump(opt.autoFeedYellowCb)
	bump(opt.autoFeedSoundCb)
	bump(opt.autoFeedChatCb)
	ns.LockOptionControls(Locked())
	if ns.ApplyLearnPopupCombat then
		ns.ApplyLearnPopupCombat()
	end
end

local function FillLook(body)
	local cb = MakeCheck(body, "Show/Hide")
	opt.showIconsCheck = cb
	cb:SetScript("OnClick", function(self)
		if ns.SetEnabled then
			ns.SetEnabled(self:GetChecked() and true or false)
		end
	end)
	Tip(cb, "Show/Hide", "When checked, the Growl and stance icons show while a pet is out. Unchecked hides them.")
	cb.Refresh = function(self)
		self:SetChecked(DB().enabled and true or false)
	end
	cb:SetScript("OnShow", cb.Refresh)
	cb:Refresh()
	local alpha = MakeSlider(body, "Alpha", 0.2, 1, 0.05, function()
		return DB().alpha
	end, function(v)
		if Locked() then
			return
		end
		local sv = DB()
		sv.alpha = math.max(0.2, math.min(1, v))
		if ns.Refresh then
			ns.Refresh()
		end
	end)
	alpha:SetPoint("TOPLEFT", cb, "BOTTOMLEFT", 4, -8)
	opt.alphaWrap = alpha
	local scale = MakeSlider(body, "Scale", 0.5, 1.5, 0.05, function()
		return DB().scale
	end, function(v)
		if Locked() then
			return
		end
		local sv = DB()
		sv.scale = math.max(0.5, math.min(1.5, v))
		if ns.Refresh then
			ns.Refresh()
		end
	end)
	scale:SetPoint("TOPLEFT", alpha, "BOTTOMLEFT", 0, -8)
	opt.scaleWrap = scale
end

local function FillSound(body)
	local cb = MakeCheck(body, "Learn sound")
	opt.soundCb = cb
	cb:SetScript("OnClick", function(self)
		DB().sound = self:GetChecked() and true or false
		if cb.SyncDrop then
			cb.SyncDrop()
		end
	end)
	Tip(cb, "Learn sound", "When checked, plays the sound selected in the list (Default SFX or WoW TTS).")
	cb.Refresh = function(self)
		self:SetChecked(DB().sound and true or false)
		if self.SyncDrop then
			self.SyncDrop()
		end
	end
	cb:SetScript("OnShow", cb.Refresh)
	local kindLabel = { default = "Default", tts = "WoW TTS", ext = "ext. learned.ogg" }
	local dropLabel = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	dropLabel:SetPoint("TOPLEFT", cb, "BOTTOMLEFT", 4, -10)
	dropLabel:SetText("Sound")
	local function KindText()
		return kindLabel[DB().soundKind] or kindLabel.default
	end
	local drop
	local okDrop, dropFrame = pcall(CreateFrame, "DropdownButton", "PAMSoundKindDrop", body, "WowStyle1DropdownTemplate")
	if okDrop then
		drop = dropFrame
	end
	if drop and drop.SetupMenu then
		drop:SetPoint("LEFT", dropLabel, "RIGHT", 4, 0)
		drop:SetWidth(160)
		drop:SetupMenu(function(_, root)
			local function IsSelected(kind)
				return DB().soundKind == kind
			end
			local function SetSelected(kind)
				DB().soundKind = kind
			end
			root:CreateRadio("Default", IsSelected, SetSelected, "default")
			root:CreateRadio("WoW TTS", IsSelected, SetSelected, "tts")
			if ns.HasExtLearnedOgg and ns.HasExtLearnedOgg() then
				root:CreateRadio("ext. learned.ogg", IsSelected, SetSelected, "ext")
			end
		end)
		drop.Refresh = function(self)
			if self.SetDefaultText then
				self:SetDefaultText(KindText())
			end
		end
	elseif UIDropDownMenu_Initialize then
		drop = CreateFrame("Frame", "PAMSoundKindDrop", body, "UIDropDownMenuTemplate")
		drop:SetPoint("LEFT", dropLabel, "RIGHT", -12, -2)
		UIDropDownMenu_SetWidth(drop, 120)
		UIDropDownMenu_Initialize(drop, function()
			local sv = DB()
			local function AddKind(kind, label)
				local info = UIDropDownMenu_CreateInfo()
				info.text = label
				info.checked = sv.soundKind == kind
				info.func = function()
					DB().soundKind = kind
					UIDropDownMenu_SetText(drop, label)
				end
				UIDropDownMenu_AddButton(info)
			end
			AddKind("default", "Default")
			AddKind("tts", "WoW TTS")
			if ns.HasExtLearnedOgg and ns.HasExtLearnedOgg() then
				AddKind("ext", "ext. learned.ogg")
			end
		end)
		drop.Refresh = function()
			UIDropDownMenu_SetText(drop, KindText())
		end
	else
		drop = CreateFrame("Button", "PAMSoundKindDrop", body, "UIPanelButtonTemplate")
		drop:SetSize(140, 22)
		drop:SetPoint("LEFT", dropLabel, "RIGHT", 8, 0)
		drop:SetScript("OnClick", function(self)
			local sv = DB()
			if sv.soundKind == "default" then
				sv.soundKind = "tts"
			elseif sv.soundKind == "tts" and ns.HasExtLearnedOgg and ns.HasExtLearnedOgg() then
				sv.soundKind = "ext"
			else
				sv.soundKind = "default"
			end
			self:SetText(KindText())
		end)
		drop.Refresh = function(self)
			self:SetText(KindText())
		end
	end
	Tip(drop, "Learn sound", "One at a time. Default: kit SFX. WoW TTS: speaks the line. ext. learned.ogg: file in Media.")
	drop:SetScript("OnShow", drop.Refresh)
	drop:Refresh()
	opt.soundDrop = drop
	cb.SyncDrop = function()
		local on = DB().sound and true or false
		if drop.SetEnabled then
			drop:SetEnabled(on)
		elseif on and drop.Enable then
			drop:Enable()
		elseif (not on) and drop.Disable then
			drop:Disable()
		end
		if on then
			dropLabel:SetTextColor(1, 1, 1)
		else
			dropLabel:SetTextColor(0.5, 0.5, 0.5)
		end
	end
	cb:Refresh()
end

local function FillPopup(body)
	local note = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	note:SetPoint("TOPLEFT", body.heading, "BOTTOMLEFT", 0, -8)
	note:SetPoint("RIGHT", body, "RIGHT", -12, 0)
	note:SetJustifyH("LEFT")
	note:SetWordWrap(true)
	note:SetText("A test toast stays up while this page is open.")
	body.note = note
	local cb = CreateFrame("CheckButton", nil, body, "UICheckButtonTemplate")
	cb:SetSize(26, 26)
	cb:SetPoint("TOPLEFT", note, "BOTTOMLEFT", -4, -12)
	CheckLabel(cb, body, "Learn popup")
	opt.popupCb = cb
	cb:SetScript("OnClick", function(self)
		local sv = DB()
		sv.learnPopup = self:GetChecked() and true or false
		if not sv.learnPopup and ns.HideLearnPopup and not (ns.IsLearnPopupPreview and ns.IsLearnPopupPreview()) then
			ns.HideLearnPopup()
		end
	end)
	Tip(cb, "Learn popup", "Shows the chat learn line with the current pet portrait. Click the panel to close. A test toast stays up while this page is open.")
	cb.Refresh = function(self)
		self:SetChecked(DB().learnPopup and true or false)
	end
	cb:SetScript("OnShow", cb.Refresh)
	cb:Refresh()
	local scale = MakeSlider(body, "Scale", 0.5, 1.5, 0.05, function()
		return DB().popupScale
	end, function(v)
		if Locked() then
			return
		end
		DB().popupScale = math.max(0.5, math.min(1.5, v))
		if ns.ApplyLearnPopupLayout then
			ns.ApplyLearnPopupLayout()
		end
	end)
	scale:SetPoint("TOPLEFT", cb, "BOTTOMLEFT", 4, -8)
	opt.popupScaleWrap = scale
end

local function FillStance(body)
	local aggro = MakeCheck(body, "Aggro Check")
	opt.stanceCheckCb = aggro
	aggro:SetScript("OnClick", function(self)
		DB().aggroCheck = self:GetChecked() and true or false
		if not DB().aggroCheck and ns.HideAggroCheck then
			ns.HideAggroCheck()
		end
	end)
	Tip(aggro, "Aggro Check", "When a pet is summoned or revived on Assist, ask to switch to Defensive. After Tame Beast finishes, waits one second, checks the stable for a new pet, then asks. Ignore parks this until you log in, /reload, Call Pet, or Revive Pet. Passive is left alone.")
	aggro.Refresh = function(self)
		self:SetChecked(DB().aggroCheck and true or false)
	end
	aggro:SetScript("OnShow", aggro.Refresh)
	aggro:Refresh()
	local report = MakeCheck(body, "Stance report", aggro)
	opt.stanceReportCb = report
	report:SetScript("OnClick", function(self)
		DB().stanceReport = self:GetChecked() and true or false
	end)
	Tip(report, "Stance report", "Prints Detecting pets stance in chat when Aggro Check runs after Call Pet, Revive Pet, or a new tame. Off stays quiet.")
	report.Refresh = function(self)
		self:SetChecked(DB().stanceReport and true or false)
	end
	report:SetScript("OnShow", report.Refresh)
	report:Refresh()
	local lie = MakeCheck(body, "Disable Assist is a lie! tooltip", report)
	opt.assistLieCheck = lie
	opt.assistLieCheckLabel = lie.label
	lie:SetScript("OnClick", function(self)
		DB().hideAssistLie = self:GetChecked() and true or false
	end)
	Tip(lie, "Disable Assist is a lie! tooltip", "Hide the red line on the Assist/Aggressive pet stance tooltip.")
	lie.Refresh = function(self)
		local sv = DB()
		local needed = not sv.clientNamesAggressive
		self:SetChecked(sv.hideAssistLie and true or false)
		local fs = opt.assistLieCheckLabel
		if needed then
			self:Enable()
			if fs then
				fs:SetTextColor(1, 1, 1)
			end
		else
			self:Disable()
			if fs then
				fs:SetTextColor(0.5, 0.5, 0.5)
			end
		end
	end
	lie:SetScript("OnShow", lie.Refresh)
	lie:Refresh()
end

local function FillThreat(body)
	local watch = MakeCheck(body, "Enable threat watch")
	opt.threatCb = watch
	watch:SetScript("OnClick", function(self)
		DB().threatWatch = self:GetChecked() and true or false
		if ns.ThreatRefresh then
			ns.ThreatRefresh()
		end
	end)
	Tip(watch, "Enable threat watch", "Shows a percent to the left of Growl while you are in combat. Off hides it.")
	watch.Refresh = function(self)
		self:SetChecked(DB().threatWatch and true or false)
	end
	watch:SetScript("OnShow", watch.Refresh)
	watch:Refresh()
	local group = MakeCheck(body, "Disable while in party/raid", watch)
	opt.threatGroupCb = group
	group:SetScript("OnClick", function(self)
		DB().threatWatchHideGroup = self:GetChecked() and true or false
		if ns.ThreatRefresh then
			ns.ThreatRefresh()
		end
	end)
	Tip(group, "Disable while in party/raid", "Hides the threat percent in a group. Unchecked keeps it in party and raid.")
	group.Refresh = function(self)
		self:SetChecked(DB().threatWatchHideGroup and true or false)
	end
	group:SetScript("OnShow", group.Refresh)
	group:Refresh()
	local player = MakeCheck(body, "Show player threat", group)
	opt.threatPlayerCb = player
	player:SetScript("OnClick", function(self)
		DB().threatShowPlayer = self:GetChecked() and true or false
		if ns.ThreatRefresh then
			ns.ThreatRefresh()
		end
	end)
	Tip(player, "Show player threat", "Shows your threat on the mob instead of how far ahead the pet is. Green when you are low, red as you climb. Aggro when you have the mob.")
	player.Refresh = function(self)
		self:SetChecked(DB().threatShowPlayer and true or false)
	end
	player:SetScript("OnShow", player.Refresh)
	player:Refresh()
	local alert = MakeCheck(body, "Threat alert sound", player)
	opt.threatAlertCb = alert
	alert:SetScript("OnClick", function(self)
		DB().threatAlertSound = self:GetChecked() and true or false
	end)
	Tip(alert, "Threat alert sound", "Plays a warning when you are about to pull, or you already have aggro. Off keeps the blink and skips the sound.")
	alert.Refresh = function(self)
		self:SetChecked(DB().threatAlertSound and true or false)
	end
	alert:SetScript("OnShow", alert.Refresh)
	alert:Refresh()
	local ext = MakeCheck(body, "External sound", alert)
	opt.threatExtCb = ext
	ext:SetScript("OnClick", function(self)
		local sv = DB()
		if ns.HasExtAggroOgg and not ns.HasExtAggroOgg() then
			self:SetChecked(false)
			sv.threatAlertExt = false
			return
		end
		sv.threatAlertExt = self:GetChecked() and true or false
	end)
	Tip(ext, "External sound", "When the alert sound is on, play aggro.ogg from Media instead of the kit beep. Gray if that file is missing. Drop aggro.ogg in Media and /reload.")
	ext.Refresh = function(self)
		local sv = DB()
		local have = ns.HasExtAggroOgg and ns.HasExtAggroOgg()
		local fs = self.label
		if have then
			self:Enable()
			if fs then
				fs:SetTextColor(1, 1, 1)
			end
			self:SetChecked(sv.threatAlertExt and true or false)
		else
			sv.threatAlertExt = false
			self:SetChecked(false)
			self:Disable()
			if fs then
				fs:SetTextColor(0.5, 0.5, 0.5)
			end
		end
	end
	ext:SetScript("OnShow", ext.Refresh)
	ext:Refresh()
	local alpha = MakeSlider(body, "Alpha", 0.2, 1, 0.05, function()
		return DB().threatAlpha
	end, function(v)
		if Locked() then
			return
		end
		DB().threatAlpha = math.max(0.2, math.min(1, v))
		if ns.ThreatApplyAlpha then
			ns.ThreatApplyAlpha()
		end
	end)
	alpha:SetPoint("TOPLEFT", ext, "BOTTOMLEFT", 4, -8)
	opt.threatAlphaWrap = alpha
end

local function AF()
	local sv = DB()
	if type(sv) ~= "table" then
		return {}
	end
	if type(sv.autoFeed) ~= "table" then
		sv.autoFeed = {}
	end
	return sv.autoFeed
end

local function FillAutoFeed(body)
	local enable = MakeCheck(body, "Enable Auto Feed")
	opt.autoFeedCb = enable
	enable:SetScript("OnClick", function(self)
		AF().enabled = self:GetChecked() and true or false
		if ns.AutoFeedRefresh then
			ns.AutoFeedRefresh()
		end
	end)
	Tip(enable, "Enable Auto Feed", "Shows a hunger popup when the pet needs food. Click Feed on a food in the list. /pam feed opens the list any time as a snack; feeding still waits out Feed Pet Effect. Off keeps the pet as it is. If Auto Feed Pet is also loaded, disable that addon so you do not get two popups.")
	enable.Refresh = function(self)
		self:SetChecked(AF().enabled and true or false)
	end
	enable:SetScript("OnShow", enable.Refresh)
	enable:Refresh()
	local yellow = MakeCheck(body, "Show popup when pet is content (yellow)", enable)
	opt.autoFeedYellowCb = yellow
	yellow:SetScript("OnClick", function(self)
		AF().feedOnYellow = self:GetChecked() and true or false
		if ns.AutoFeedRefresh then
			ns.AutoFeedRefresh()
		end
	end)
	Tip(yellow, "Show popup when pet is content (yellow)", "Also pops when the pet is content, not only unhappy. Off waits until the pet is unhappy.")
	yellow.Refresh = function(self)
		self:SetChecked(AF().feedOnYellow and true or false)
	end
	yellow:SetScript("OnShow", yellow.Refresh)
	yellow:Refresh()
	local sound = MakeCheck(body, "Play sound when popup appears", yellow)
	opt.autoFeedSoundCb = sound
	sound:SetScript("OnClick", function(self)
		AF().sound = self:GetChecked() and true or false
	end)
	Tip(sound, "Play sound when popup appears", "Plays feednow.mp3 when the hunger popup opens. Off is silent.")
	sound.Refresh = function(self)
		self:SetChecked(AF().sound and true or false)
	end
	sound:SetScript("OnShow", sound.Refresh)
	sound:Refresh()
	local chat = MakeCheck(body, "Chat messages", sound)
	opt.autoFeedChatCb = chat
	chat:SetScript("OnClick", function(self)
		AF().chat = self:GetChecked() and true or false
	end)
	Tip(chat, "Chat messages", "Prints a line in chat when the hunger popup opens. Off stays quiet.")
	chat.Refresh = function(self)
		self:SetChecked(AF().chat and true or false)
	end
	chat:SetScript("OnShow", chat.Refresh)
	chat:Refresh()
	local bl = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
	bl:SetSize(140, 24)
	bl:SetPoint("TOPLEFT", chat, "BOTTOMLEFT", 4, -12)
	bl:SetText("Blacklist…")
	bl:SetScript("OnClick", function()
		if ns.AutoFeedToggleBlacklist then
			ns.AutoFeedToggleBlacklist()
		end
	end)
	Tip(bl, "Blacklist…", "Opens a list of pet food in bags and foods you never want the popup to offer. Select a bag item and add it, or select a blacklisted item and remove it.")
	opt.autoFeedBlBtn = bl
	local reset = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
	reset:SetSize(160, 24)
	reset:SetPoint("LEFT", bl, "RIGHT", 8, 0)
	reset:SetText("Reset hunger popup")
	reset:SetScript("OnClick", function()
		if ns.AutoFeedResetPosition then
			ns.AutoFeedResetPosition()
		end
	end)
	Tip(reset, "Reset hunger popup", "Moves the hunger popup back to the center of the screen. Leave combat first.")
	opt.autoFeedResetBtn = reset
end

local function FillFlyout(body)
	local place = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
	place:SetSize(180, 24)
	place:SetPoint("TOPLEFT", body.heading, "BOTTOMLEFT", 0, -16)
	place:SetText("Put on action bar")
	place:SetScript("OnClick", function()
		if ns.PickupTrackingFlyout then
			ns.PickupTrackingFlyout()
		end
	end)
	Tip(place, "Put on action bar", "Picks up Tracker Selector for your bar. Drop it on a slot. Left-click uses the selected Track. Right-click opens the list. Shift-right-click keeps the list open; right-click the bar icon again to close it. Right-click a Track in the list to select it. Same Track again turns it off. Drag it off the bar when you do not want it. Leave combat first.")
	opt.trackingFlyoutPlaceBtn = place
end

local function FillMacros(body)
	local name = ns.GROWL_MACRO_NAME or "Growl Toggle"
	local btn = CreateFrame("Button", name, body, "UIPanelButtonTemplate")
	btn:SetSize(160, 24)
	btn:SetPoint("TOPLEFT", body.heading, "BOTTOMLEFT", 0, -16)
	btn:SetText(name)
	btn:SetScript("OnClick", function()
		if ns.CreateGrowlToggleMacro then
			ns.CreateGrowlToggleMacro()
		end
	end)
	Tip(btn, name, "Creates a character macro named Growl Toggle. Bind a key to it to right-click Growl on the pet bar. If the macro already exists, this updates the pet-bar slot. Leave combat first. It will not change while a macro is running.")
	opt.growlToggleBtn = btn
end

local function CopyShipped(sv, src)
	sv.enabled = src.enabled
	sv.unlocked = src.unlocked
	sv.alpha = src.alpha
	sv.scale = src.scale
	sv.sound = src.sound
	sv.soundKind = src.soundKind
	sv.learnPopup = src.learnPopup
	sv.popupScale = src.popupScale
	sv.aggroCheck = src.aggroCheck
	sv.stanceReport = src.stanceReport
	sv.threatWatch = src.threatWatch
	sv.threatWatchHideGroup = src.threatWatchHideGroup
	sv.threatShowPlayer = src.threatShowPlayer
	sv.threatAlertSound = src.threatAlertSound
	sv.threatAlertExt = src.threatAlertExt
	sv.threatAlpha = src.threatAlpha
	sv.hideAssistLie = src.hideAssistLie
	sv.pos = { x = src.pos.x, y = src.pos.y }
	if type(sv.minimapIcon) ~= "table" then
		sv.minimapIcon = { hide = false }
	else
		sv.minimapIcon.hide = src.minimapIcon.hide
	end
	local srcAF = src.autoFeed or {}
	sv.autoFeed = {
		enabled = srcAF.enabled,
		feedOnYellow = srcAF.feedOnYellow,
		sound = srcAF.sound,
		chat = srcAF.chat,
		pos = nil,
		used = {},
		blacklist = {},
	}
	local bl = ns.AUTO_FEED_BLACKLIST
	if type(bl) == "table" then
		for id in pairs(bl) do
			sv.autoFeed.blacklist[id] = true
		end
	end
	sv.optNavOrder = {}
	for i = 1, #src.optNavOrder do
		sv.optNavOrder[i] = src.optNavOrder[i]
	end
end

function ns.BuildOptions()
	if ns.settingsCategory then
		return
	end
	if not (Settings and Settings.RegisterCanvasLayoutCategory) then
		return
	end
	local panel = CreateFrame("Frame")
	panel.name = "Pet Ability Monitor"
	panel:SetScript("OnShow", function()
		ns.RefreshOptionControls()
	end)
	panel:SetScript("OnHide", function()
		if ns.EndLearnPopupPreview then
			ns.EndLearnPopupPreview()
		end
	end)
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("Pet Ability Monitor")
	local sub = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
	sub:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
	sub:SetJustifyH("LEFT")
	sub:SetText("Growl and stance icons (visual, click-through).")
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
	local sv = DB()
	ns.NormalizeOptNavOrder(sv)
	local groups, navBtns, bodiesById = {}, {}, {}
	opt.groups = groups
	opt.navBtns = navBtns
	opt.nav = nav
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
			if ns.PreviewLearnPopup then
				ns.PreviewLearnPopup()
			end
		elseif ns.EndLearnPopupPreview then
			ns.EndLearnPopupPreview()
		end
		ns.RefreshOptionControls()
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
	opt.SelectPane = SelectPane
	opt.LayoutNav = LayoutNav
	local function SaveOptNavOrder()
		local order = {}
		for i = 1, #groups do
			order[i] = groups[i].id
		end
		DB().optNavOrder = order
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
	for i = 1, #sv.optNavOrder do
		local spec = OptNavKnown(sv.optNavOrder[i])
		if spec then
			groups[#groups + 1] = spec
		end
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
		Tip(btn, g.title, "Shift-click: move up. Alt-click: move down. Order is saved; new pages append, removed pages drop.")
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
	FillLook(bodiesById.look)
	FillSound(bodiesById.sound)
	FillPopup(bodiesById.popup)
	FillStance(bodiesById.stance)
	FillThreat(bodiesById.threat)
	FillAutoFeed(bodiesById.autofeed)
	FillFlyout(bodiesById.flyout)
	FillMacros(bodiesById.macros)
	ns.RefreshOptionControls()
	if C_Timer and C_Timer.After then
		C_Timer.After(0, ns.RefreshOptionControls)
	end
	local defBtn = CreateFrame("Button", "PetAbilityMonitorOptDefaults", panel, "UIPanelButtonTemplate")
	defBtn:SetSize(96, 22)
	defBtn:SetText("Defaults")
	local function PlaceDefaults()
		local sp = _G.SettingsPanel
		local close = sp and (sp.CloseButton or sp.ClosePanelButton)
		if close then
			defBtn:SetParent(close:GetParent())
			defBtn:ClearAllPoints()
			defBtn:SetPoint("RIGHT", close, "LEFT", -8, 0)
			defBtn:SetFrameLevel((close.GetFrameLevel and close:GetFrameLevel() or 1) + 1)
		else
			defBtn:SetParent(panel)
			defBtn:ClearAllPoints()
			defBtn:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -16, 8)
		end
	end
	defBtn:SetScript("OnClick", function()
		if Locked() then
			if ns.Print then
				ns.Print("Leave combat to reset options.")
			end
			return
		end
		local shipped = ns.defaults
		if type(shipped) ~= "table" then
			return
		end
		local cur = DB()
		CopyShipped(cur, shipped)
		ns.NormalizeOptNavOrder(cur)
		if not cur.aggroCheck and ns.HideAggroCheck then
			ns.HideAggroCheck()
		end
		local byId = {}
		for i = 1, #groups do
			byId[groups[i].id] = { spec = groups[i], btn = navBtns[i] }
		end
		for i = 1, #cur.optNavOrder do
			local row = byId[cur.optNavOrder[i]]
			if row then
				groups[i] = row.spec
				navBtns[i] = row.btn
			end
		end
		LayoutNav()
		SelectPane(1)
		if ns.Refresh then
			ns.Refresh()
		end
		if ns.SetupMinimap then
			ns.SetupMinimap()
		end
		if ns.ThreatRefresh then
			ns.ThreatRefresh()
		end
		if ns.ThreatApplyAlpha then
			ns.ThreatApplyAlpha()
		end
		if ns.AutoFeedRefresh then
			ns.AutoFeedRefresh()
		end
		if ns.ApplyTrackingFlyout then
			ns.ApplyTrackingFlyout()
		end
		ns.RefreshOptionControls()
		if ns.Print then
			ns.Print("Options reset to defaults.")
		end
	end)
	Tip(defBtn, "Defaults", "Reset every Pet Ability Monitor option to the shipped settings. Leave combat first.")
	defBtn:Hide()
	panel:HookScript("OnShow", function()
		PlaceDefaults()
		defBtn:Show()
	end)
	panel:HookScript("OnHide", function()
		defBtn:Hide()
	end)
	ns.settingsCategory = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
	if ns.settingsCategory and Settings.RegisterAddOnCategory then
		Settings.RegisterAddOnCategory(ns.settingsCategory)
	end
end
