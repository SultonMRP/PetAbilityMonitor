-- Beast Training spell window (5149), not the NPC vendor. Stock ClassTrainerFrame. Enter grays name misses (art only).
-- Do not call ClassTrainerFrame_Update, BuyTrainerService, SelectTrainerService, SetID, SetDataProvider.
-- Do not touch ClassTrainerTrainButton.

local ADDON, ns = ...

local hunter
local searchBox
local hooked
local needle = ""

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

local function IsBeastTrainer()
	if C_Trainer and C_Trainer.GetTrainerType then
		local ok, t = pcall(C_Trainer.GetTrainerType)
		if ok then
			t = Readable(t)
			if t == 3 then
				return true
			end
			if Enum and Enum.TrainerType and t == Enum.TrainerType.Pet then
				return true
			end
		end
	end
	local points = ClassTrainerFrame and ClassTrainerFrame.trainingPoints
	if not (points and points.IsShown) then
		return false
	end
	local ok, shown = pcall(points.IsShown, points)
	return ok and Readable(shown) and true or false
end

-- Forever GetTrainerServiceInfo: name, serviceType, texture, reqLevel, serviceSubText
local function TrainerInfo(index)
	if type(index) ~= "number" or not GetTrainerServiceInfo then
		return
	end
	local ok, name, serviceType = pcall(GetTrainerServiceInfo, index)
	if not ok then
		return
	end
	return Readable(name), Readable(serviceType)
end

local function SkillIndex(btn, data)
	if type(data) == "table" then
		data = data.data or data
		if type(data.skillIndex) == "number" then
			return data.skillIndex
		end
	end
	if type(btn) == "table" and btn.GetID then
		local ok, id = pcall(btn.GetID, btn)
		if ok then
			id = Readable(id)
			if type(id) == "number" then
				return id
			end
		end
	end
end

local function NameMatches(index)
	if needle == "" then
		return true
	end
	local name = TrainerInfo(index)
	if type(name) ~= "string" then
		return false
	end
	return strfind(strlower(name), needle, 1, true) and true or false
end

local function TintFS(fs, r, g, b)
	if type(fs) == "table" and fs.SetTextColor then
		fs:SetTextColor(r, g, b)
	end
end

local function PaintIcon(btn, dim)
	local icon = type(btn) == "table" and (btn.icon or btn.Icon)
	if type(icon) == "table" and icon.SetDesaturated then
		icon:SetDesaturated(dim and true or false)
	end
end

-- Stock Init calls update() then Hide/Show, which resets TP color to gold. Re-apply after.
local function PaintCost(btn)
	if type(btn) == "table" and type(btn.update) == "function" then
		btn.update()
	end
end

-- Art only. Do not SetID / Hide.
local function GrayMiss(btn)
	if type(btn) ~= "table" then
		return
	end
	PaintIcon(btn, true)
	TintFS(btn.name or btn.Name, 0.5, 0.5, 0.5)
	TintFS(btn.subText, 0.5, 0.5, 0.5)
	TintFS(btn.alternateCost, 0.5, 0.5, 0.5)
end

-- Name gold back; Requires stays gray (stock). Init SetText does not undo SetTextColor.
local function Restore(btn, index)
	if type(btn) ~= "table" then
		return
	end
	local _, serviceType = TrainerInfo(index)
	if type(serviceType) == "string" then
		serviceType = strlower(serviceType)
	end
	local dim = serviceType == "unavailable" or serviceType == "used"
	PaintIcon(btn, dim)
	if dim then
		TintFS(btn.name or btn.Name, 0.5, 0.5, 0.5)
	else
		TintFS(btn.name or btn.Name, 1, 0.82, 0)
	end
	PaintCost(btn)
end

local function FilterVisible()
	if not IsBeastTrainer() then
		return
	end
	local box = ClassTrainerFrame and ClassTrainerFrame.ScrollBox
	if type(box) ~= "table" or type(box.ForEachFrame) ~= "function" then
		return
	end
	box:ForEachFrame(function(btn, data)
		local index = SkillIndex(btn, data)
		if type(index) ~= "number" then
			return
		end
		if needle ~= "" and not NameMatches(index) then
			GrayMiss(btn)
		else
			Restore(btn, index)
		end
	end)
end

local function ApplySearch()
	local t = Readable(searchBox and searchBox.GetText and searchBox:GetText())
	if type(t) ~= "string" then
		t = ""
	end
	needle = strlower(strtrim(t))
	FilterVisible()
end

local function SetupSearch()
	local f = ClassTrainerFrame
	if type(f) ~= "table" or searchBox then
		return
	end
	local box = CreateFrame("EditBox", "PAMBeastTrainSearch", f, "SearchBoxTemplate")
	box:SetSize(120, 22)
	box:SetAutoFocus(false)
	local filter = f.FilterDropdown or f.FilterDropDown or f.filterDropdown
	if type(filter) == "table" then
		box:SetPoint("RIGHT", filter, "LEFT", -8, 0)
	else
		box:SetPoint("TOPRIGHT", f, "TOPRIGHT", -120, -35)
	end
	if box.Instructions then
		box.Instructions:SetText("Search")
	end
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	box:SetScript("OnEnterPressed", function(self)
		ApplySearch()
		self:ClearFocus()
	end)
	box:SetScript("OnTextChanged", function(self)
		if type(SearchBoxTemplate_OnTextChanged) == "function" then
			SearchBoxTemplate_OnTextChanged(self)
		end
	end)
	if box.clearButton and box.clearButton.HookScript then
		box.clearButton:HookScript("OnClick", function()
			needle = ""
			FilterVisible()
		end)
	end
	searchBox = box
end

local function ShowSearch(on)
	if not on then
		needle = ""
	end
	if not searchBox then
		return
	end
	-- SetShown/SetText can BLOCK if the trainer is protected; needle is already cleared.
	pcall(searchBox.SetShown, searchBox, on and true or false)
	if not on then
		pcall(searchBox.SetText, searchBox, "")
	end
	FilterVisible()
end

local function HookStock()
	local f = ClassTrainerFrame
	if type(f) ~= "table" or hooked then
		return
	end
	hooked = true
	SetupSearch()
	if type(ClassTrainerFrame_InitServiceButton) == "function" then
		hooksecurefunc("ClassTrainerFrame_InitServiceButton", function(btn, data)
			if not IsBeastTrainer() then
				return
			end
			local index = SkillIndex(btn, data)
			if needle ~= "" and type(index) == "number" and not NameMatches(index) then
				GrayMiss(btn)
				return
			end
			Restore(btn, index)
		end)
	end
	if type(ClassTrainerFrame_Update) == "function" then
		hooksecurefunc("ClassTrainerFrame_Update", function()
			FilterVisible()
		end)
	end
	f:HookScript("OnShow", function()
		ShowSearch(IsBeastTrainer())
	end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event)
	if event == "PLAYER_LOGIN" then
		local _, class = UnitClass("player")
		hunter = class == "HUNTER"
		if hunter then
			self:RegisterEvent("TRAINER_SHOW")
			self:RegisterEvent("TRAINER_CLOSED")
		end
	elseif event == "TRAINER_SHOW" then
		HookStock()
		ShowSearch(IsBeastTrainer())
	elseif event == "TRAINER_CLOSED" then
		ShowSearch(false)
	end
end)
