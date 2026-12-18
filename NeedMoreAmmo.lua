-- NeedMoreAmmo
-- Minimap and world map pins for the NPCs that sell arrows or bullets.
--
-- Where the vendors come from:
--   * the built-in list of WoW Forever vendors with their places (KnownVendors.lua, from
--     Wowhead Forever);
--   * shops you open yourself: if one sells ammo (item class 6, Projectile) and the list has
--     no place for it, it is saved where you stand (NeedMoreAmmoDB, all characters).
--     A listed vendor whose shop has no ammo (any more) loses its pin.
-- Vendors of the other faction get no pin: those in its capitals never, others once you
-- have met them and they were attackable.
-- The pins are drawn with HereBeDragons-Pins, which TomTom ships.
-- Settings: Options > AddOns > NeedMoreAmmo (no chat commands).

local ADDON, ns = ...

local CLASS_PROJECTILE = 6
local SUB_ARROW, SUB_BULLET = 2, 3

local ICON_ARROW  = "Interface\\Icons\\INV_Ammo_Arrow_02"
local ICON_BULLET = "Interface\\Icons\\INV_Ammo_Bullet_02"
local SIZE_MIN, SIZE_MAX = 8, 32

local DEFAULTS = {
    vendors = {},        -- [npcID] = { name, arrow, bullet, map, x, y } or false (visited, no ammo)
    hostile = {},        -- [npcID] = true: seen as attackable by you
    minimap = true,
    worldmap = true,     -- the same pins on the world map
    worldSize = 10,      -- pin size on the world map
    size = 10,           -- pin size on the minimap
    onlyMyAmmo = false,  -- only vendors of the ammo your ranged weapon shoots
}

-- ranged weapon (item class 2) subclasses and the ammo they shoot
local WEAPON_AMMO = { [2] = "arrow", [18] = "arrow", [3] = "bullet" } -- bow, crossbow, gun
local RANGED_SLOT = INVSLOT_RANGED or 18

local db

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function Secret(v) return issecretvalue and issecretvalue(v) or false end

local function Msg(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffNeedMoreAmmo|r: " .. text)
end

local function NpcID(unit)
    if not unit or not UnitGUID then return end
    local guid = UnitGUID(unit)
    if not guid or Secret(guid) or type(guid) ~= "string" then return end
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind ~= "Creature" and kind ~= "Vehicle" then return end
    return tonumber(id)
end

local function ItemClass(item)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not fn or not item then return end
    local _, _, _, _, _, classID, subClassID = fn(item)
    return classID, subClassID
end

-- "arrow", "bullet", or nil when the ranged slot holds nothing that shoots ammo
local function MyAmmo()
    local item = GetInventoryItemID("player", RANGED_SLOT)
    if not item then return end
    local classID, sub = ItemClass(item)
    if classID ~= 2 then return end
    return WEAPON_AMMO[sub]
end

local function PlayerPosition()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return end
    local map = C_Map.GetBestMapForUnit("player")
    if not map or Secret(map) then return end
    local pos = C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return end
    local x, y = pos:GetXY()
    if not x or Secret(x) or Secret(y) or (x == 0 and y == 0) then return end
    return map, x, y
end

---------------------------------------------------------------------------
-- Minimap pins
---------------------------------------------------------------------------

local HBDPins = LibStub and LibStub("HereBeDragons-Pins-2.0", true)
local PIN_REF = "NeedMoreAmmo"

-- the other faction's capitals
local ALLIANCE_CITIES = { [1453] = true, [1455] = true, [1457] = true } -- Stormwind, Ironforge, Darnassus
local HORDE_CITIES    = { [1454] = true, [1456] = true, [1458] = true } -- Orgrimmar, Thunder Bluff, Undercity

local pins = { minimap = {}, world = {} }

local function PinTooltip(self)
    local p = self.info
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(p.name or "Ammo vendor", 1, 1, 1)
    local what = (p.arrow and p.bullet) and "Arrows + bullets" or (p.arrow and "Arrows" or "Bullets")
    GameTooltip:AddLine(what, 0.4, 0.8, 1)
    GameTooltip:Show()
end

local function GetPin(kind, i)
    local pin = pins[kind][i]
    if not pin then
        pin = CreateFrame("Frame", nil, UIParent)
        pin.tex = pin:CreateTexture(nil, "OVERLAY")
        pin.tex:SetAllPoints()
        pin.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        pin:EnableMouse(true)
        pin:SetScript("OnEnter", PinTooltip)
        pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
        pins[kind][i] = pin
    end
    return pin
end

-- every vendor with a place: the built-in list plus the shops you found yourself
local function PinList()
    local list = {}
    local faction = UnitFactionGroup("player")
    local enemyCities = faction == "Alliance" and HORDE_CITIES or (faction == "Horde" and ALLIANCE_CITIES or {})
    local want = db.onlyMyAmmo and (MyAmmo() or "none")
    local function add(id, name, arrow, bullet, map, x, y)
        if db.hostile[id] or enemyCities[map] then return end
        if want == "arrow" then
            if not arrow then return end
            bullet = false
        elseif want == "bullet" then
            if not bullet then return end
            arrow = false
        elseif want == "none" then
            return
        end
        list[#list + 1] = { name = name, arrow = arrow, bullet = bullet, map = map, x = x, y = y }
    end
    for id, v in pairs(db.vendors) do
        if type(v) == "table" and v.map and v.x and v.y then add(id, v.name, v.arrow, v.bullet, v.map, v.x, v.y) end
    end
    for id, k in pairs(ns.KNOWN_VENDORS) do
        local v = db.vendors[id]
        local places = ns.VENDOR_COORDS[id]
        if v ~= false and places and not (type(v) == "table" and v.map) then
            local arrow, bullet = k[1] ~= "S", k[1] ~= "A"
            if type(v) == "table" then arrow, bullet = v.arrow, v.bullet end
            for _, p in ipairs(places) do add(id, k[2], arrow, bullet, p[1], p[2], p[3]) end
        end
    end
    return list
end

local function RefreshPins()
    if not HBDPins or not db then return end
    HBDPins:RemoveAllMinimapIcons(PIN_REF)
    HBDPins:RemoveAllWorldMapIcons(PIN_REF)
    if not db.minimap and not db.worldmap then return end
    -- on the world map: on the vendor's zone and on the zone around a city, not on continents
    local showFlag = HBD_PINS_WORLDMAP_SHOW_PARENT or 1
    for i, p in ipairs(PinList()) do
        local icon = p.arrow and ICON_ARROW or ICON_BULLET
        if db.minimap then
            local pin = GetPin("minimap", i)
            pin:SetSize(db.size, db.size)
            pin.info = p
            pin.tex:SetTexture(icon)
            HBDPins:AddMinimapIconMap(PIN_REF, pin, p.map, p.x, p.y, false, false)
        end
        if db.worldmap then
            local pin = GetPin("world", i)
            pin:SetSize(db.worldSize, db.worldSize)
            pin.info = p
            pin.tex:SetTexture(icon)
            HBDPins:AddWorldMapIconMap(PIN_REF, pin, p.map, p.x, p.y, showFlag)
        end
    end
end

---------------------------------------------------------------------------
-- Learning: shops you open, vendors of the other faction you meet
---------------------------------------------------------------------------

local function ScanMerchant()
    local id = NpcID("npc")
    if not id then return end
    local arrow, bullet = false, false
    for i = 1, (GetMerchantNumItems and GetMerchantNumItems() or 0) do
        local item = (GetMerchantItemID and GetMerchantItemID(i)) or (GetMerchantItemLink and GetMerchantItemLink(i))
        local classID, sub = ItemClass(item)
        if classID == CLASS_PROJECTILE then
            if sub == SUB_ARROW then arrow = true
            elseif sub == SUB_BULLET then bullet = true
            else arrow, bullet = true, true end
        end
    end
    local name = UnitName("npc")
    if Secret(name) then name = nil end
    local old = db.vendors[id]
    if arrow or bullet then
        local entry = { name = name, arrow = arrow, bullet = bullet }
        if not ns.VENDOR_COORDS[id] then
            if type(old) == "table" and old.map then
                entry.map, entry.x, entry.y = old.map, old.x, old.y
            else
                entry.map, entry.x, entry.y = PlayerPosition()
            end
        end
        db.vendors[id] = entry
        if type(old) ~= "table" and not ns.KNOWN_VENDORS[id] then
            Msg(string.format("%s added to the minimap (%s).", name or ("NPC " .. id),
                (arrow and bullet) and "arrows + bullets" or (arrow and "arrows" or "bullets")))
        end
    else
        db.vendors[id] = false
    end
    if type(old) ~= type(db.vendors[id]) then RefreshPins() end
end

local function CheckHostile(unit)
    if not unit or not UnitExists(unit) or UnitIsPlayer(unit) then return end
    local id = NpcID(unit)
    if not id or db.hostile[id] then return end
    if not (ns.KNOWN_VENDORS[id] or type(db.vendors[id]) == "table") then return end
    local attackable = UnitCanAttack("player", unit)
    if attackable and not Secret(attackable) then
        db.hostile[id] = true
        RefreshPins()
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local PLATE_CVARS = { "nameplateShowFriendlyNPCs", "nameplateShowFriendlyNpcs" }

-- version 1.0-1.2 switched the friendly NPC nameplates on for the icons over the heads:
-- switch them off again, once
local function UndoFriendlyPlates()
    if not db.platesSet or db.platesUndone then return end
    if InCombatLockdown() then return end
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    local set = (C_CVar and C_CVar.SetCVar) or SetCVar
    for _, name in ipairs(PLATE_CVARS) do
        local ok, v = pcall(get, name)
        if ok and v == "1" then pcall(set, name, "0") end
    end
    db.platesUndone = true
    Msg("friendly NPC nameplates switched off again (icons over the heads are gone).")
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("MERCHANT_SHOW")
f:RegisterEvent("MERCHANT_UPDATE")
f:RegisterEvent("NAME_PLATE_UNIT_ADDED")
f:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
f:RegisterEvent("PLAYER_TARGET_CHANGED")

f:SetScript("OnEvent", function(_, event, arg)
    if event == "ADDON_LOADED" then
        if arg ~= ADDON then return end
        NeedMoreAmmoDB = NeedMoreAmmoDB or {}
        db = NeedMoreAmmoDB
        if (db.dbVersion or 1) < 2 then
            -- settings of the versions with icons over the heads (size was the head icon's)
            db.guess, db.general, db.hidePlates, db.size, db.offsetY, db.worldmap = nil, nil, nil, nil, nil, nil
            db.dbVersion = 2
        end
        if db.dbVersion < 3 then
            -- the default size went from 14 to 10: follow it unless you had moved the slider
            if db.size == 14 then db.size = nil end
            db.dbVersion = 3
        end
        for k, v in pairs(DEFAULTS) do
            if db[k] == nil then db[k] = type(v) == "table" and {} or v end
        end
        ns.CreateSettings()
    elseif not db then
        return
    elseif event == "PLAYER_LOGIN" then
        UndoFriendlyPlates()
        if HBDPins then
            RefreshPins()
        else
            Msg("TomTom (HereBeDragons) not found: no minimap pins.")
        end
    elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
        ScanMerchant()
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        CheckHostile(arg)
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        CheckHostile("mouseover")
    elseif event == "PLAYER_TARGET_CHANGED" then
        CheckHostile("target")
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        if arg == RANGED_SLOT and db.onlyMyAmmo then RefreshPins() end
    end
end)
f:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")

---------------------------------------------------------------------------
-- Settings panel (Options > AddOns > NeedMoreAmmo)
---------------------------------------------------------------------------

local AMMO_NAME = { arrow = "arrows", bullet = "bullets" }

local function Counts()
    local found, hostile = 0, 0
    for id, v in pairs(db.vendors) do
        if type(v) == "table" and not ns.KNOWN_VENDORS[id] then found = found + 1 end
    end
    for _ in pairs(db.hostile) do hostile = hostile + 1 end
    local known = 0
    for _ in pairs(ns.KNOWN_VENDORS) do known = known + 1 end
    return known, found, hostile
end

local function Label(parent, text, template)
    local fs = parent:CreateFontString(nil, "ARTWORK", template or "GameFontHighlight")
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    return fs
end

local function Check(parent, text, onClick)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    cb.label = Label(cb, text)
    cb.label:SetPoint("LEFT", cb, "RIGHT", 4, 1)
    cb:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
    return cb
end

-- one choice of a group: clicking it always selects it (a radio button never unchecks itself)
local function Radio(parent, text, onSelect)
    local ok, rb = pcall(CreateFrame, "CheckButton", nil, parent, "UIRadioButtonTemplate")
    if not ok or not rb then rb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate") end
    rb:SetSize(16, 16)
    rb.label = Label(rb, text)
    rb.label:SetPoint("TOPLEFT", rb, "TOPRIGHT", 6, -2)
    rb:SetScript("OnClick", function(self) self:SetChecked(true); onSelect() end)
    -- the text is clickable too
    rb:SetHitRectInsets(0, -(rb.label:GetStringWidth() + 8), 0, 0)
    return rb
end

local function Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 24)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function Slider(parent, minV, maxV, onChange)
    local s = CreateFrame("Slider", nil, parent, "BackdropTemplate")
    s:SetOrientation("HORIZONTAL")
    s:SetSize(220, 17)
    s:SetHitRectInsets(0, 0, -10, 0)
    s:SetBackdrop({
        bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
        edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
        tile = true, tileSize = 8, edgeSize = 8,
        insets = { left = 3, right = 3, top = 6, bottom = 6 },
    })
    s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(1)
    if s.SetObeyStepDistance then s:SetObeyStepDistance(true) end
    local lo = Label(s, minV, "GameFontHighlightSmall"); lo:SetPoint("TOPLEFT", s, "BOTTOMLEFT", 2, 3)
    local hi = Label(s, maxV, "GameFontHighlightSmall"); hi:SetPoint("TOPRIGHT", s, "BOTTOMRIGHT", -2, 3)
    s:SetScript("OnValueChanged", function(self, v)
        v = math.floor(v + 0.5)
        onChange(v)
    end)
    return s
end

StaticPopupDialogs["NEEDMOREAMMO_FORGET"] = {
    text = "NeedMoreAmmo: forget the vendors you found yourself and the ones marked as hostile?\n(The built-in list of WoW Forever vendors stays.)",
    button1 = YES, button2 = NO,
    OnAccept = function()
        wipe(db.vendors)
        wipe(db.hostile)
        RefreshPins()
        if ns.settingsPanel and ns.settingsPanel:IsShown() then ns.settingsPanel:Refresh() end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

function ns.CreateSettings()
    if ns.settingsPanel or not (Settings and Settings.RegisterCanvasLayoutCategory) then return end
    local p = CreateFrame("Frame")
    p.name = "NeedMoreAmmo"
    ns.settingsPanel = p

    local title = Label(p, "NeedMoreAmmo", "GameFontNormalHuge")
    local logo = p:CreateTexture(nil, "ARTWORK")
    logo:SetTexture("Interface\\AddOns\\NeedMoreAmmo\\Logo.tga")
    logo:SetSize(56, 56)
    logo:SetPoint("TOPLEFT", 16, -12)
    title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 12, -8)
    local sub = Label(p, "Ammo vendors of WoW Forever on your minimap and world map.", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)

    -- one map: on / off and icon size
    local function MapSection(anchor, y, heading, showKey, sizeKey)
        local s = {}
        local head = Label(p, heading, "GameFontNormal")
        head:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
        s.show = Check(p, "Show the ammo vendors", function(on)
            db[showKey] = on; RefreshPins()
        end)
        s.show:SetPoint("TOPLEFT", head, "BOTTOMLEFT", -4, -6)
        local sizeLabel = Label(p, "Icon size", "GameFontHighlight")
        sizeLabel:SetPoint("TOPLEFT", s.show, "BOTTOMLEFT", 4, -8)
        s.preview = p:CreateTexture(nil, "ARTWORK")
        s.preview:SetTexture(ICON_ARROW)
        s.preview:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        s.value = Label(p, "", "GameFontHighlight")
        s.size = Slider(p, SIZE_MIN, SIZE_MAX, function(v)
            s.value:SetText(v)
            s.preview:SetSize(v, v)
            if db[sizeKey] ~= v then db[sizeKey] = v; RefreshPins() end
        end)
        s.size:SetPoint("LEFT", sizeLabel, "RIGHT", 16, 0)
        s.value:SetPoint("LEFT", s.size, "RIGHT", 12, 0)
        s.preview:SetPoint("LEFT", s.size, "RIGHT", 44, 0)
        function s.Refresh()
            s.show:SetChecked(db[showKey])
            s.size:SetValue(db[sizeKey])
            s.value:SetText(db[sizeKey])
            s.preview:SetSize(db[sizeKey], db[sizeKey])
        end
        s.bottom = sizeLabel
        return s
    end
    local mini = MapSection(logo, -16, "Minimap", "minimap", "size")
    local world = MapSection(mini.bottom, -36, "World map", "worldmap", "worldSize")

    -- which vendors
    local whichTitle = Label(p, "Which vendors", "GameFontNormal")
    whichTitle:SetPoint("TOPLEFT", world.bottom, "BOTTOMLEFT", 0, -36)
    local all, mine
    all = Radio(p, "All of them (arrows and bullets)", function()
        db.onlyMyAmmo = false; p:Refresh(); RefreshPins()
    end)
    all:SetPoint("TOPLEFT", whichTitle, "BOTTOMLEFT", 2, -10)
    mine = Radio(p, "Only the ammo for the ranged weapon you have equipped\n(arrows for bows and crossbows, bullets for guns)", function()
        db.onlyMyAmmo = true; p:Refresh(); RefreshPins()
    end)
    mine:SetPoint("TOPLEFT", all, "BOTTOMLEFT", 0, -10)
    local weapon = Label(p, "", "GameFontHighlightSmall")
    weapon:SetPoint("TOPLEFT", mine.label, "BOTTOMLEFT", 0, -8)

    -- the vendors you found yourself
    local dataTitle = Label(p, "Vendor data", "GameFontNormal")
    dataTitle:SetPoint("TOPLEFT", whichTitle, "BOTTOMLEFT", 0, -100)
    local counts = Label(p, "", "GameFontHighlightSmall")
    counts:SetPoint("TOPLEFT", dataTitle, "BOTTOMLEFT", 0, -8)
    local forget = Button(p, "Forget vendors I found", 200, function()
        StaticPopup_Show("NEEDMOREAMMO_FORGET")
    end)
    forget:SetPoint("TOPLEFT", counts, "BOTTOMLEFT", 0, -10)
    local list = Label(p, "", "GameFontHighlightSmall")
    list:SetPoint("TOPLEFT", forget, "BOTTOMLEFT", 0, -14)
    list:SetWidth(560)

    function p:Refresh()
        mini.Refresh()
        world.Refresh()
        all:SetChecked(not db.onlyMyAmmo)
        mine:SetChecked(db.onlyMyAmmo)
        local ammo = MyAmmo()
        weapon:SetText(ammo and ("Your ranged weapon shoots " .. AMMO_NAME[ammo] .. ".")
            or "|cffff8040You have no bow, crossbow or gun equipped: with this choice no vendor is shown.|r")
        weapon:SetShown(db.onlyMyAmmo)
        local known, found, hostile = Counts()
        counts:SetText(string.format("%d vendors in the built-in list, %d found by you, %d hidden as hostile.",
            known, found, hostile))
        local lines = {}
        for id, v in pairs(db.vendors) do
            if type(v) == "table" and not ns.KNOWN_VENDORS[id] then
                lines[#lines + 1] = string.format("%s: %s", v.name or ("NPC " .. id),
                    (v.arrow and v.bullet) and "arrows + bullets" or (v.arrow and "arrows" or "bullets"))
            end
        end
        table.sort(lines)
        list:SetText(#lines > 0 and ("Found by you:\n" .. table.concat(lines, "\n", 1, math.min(#lines, 15))
            .. (#lines > 15 and ("\n... and " .. (#lines - 15) .. " more") or "")) or "")
        forget:SetEnabled(found > 0 or hostile > 0)
    end
    p:SetScript("OnShow", p.Refresh)

    local category = Settings.RegisterCanvasLayoutCategory(p, p.name)
    Settings.RegisterAddOnCategory(category)
end
