-- Paddle bind targets: lets a paddle press place the action currently being
-- bound (native spellbook/bag bind, cursor pickups, or ArinControllerAPI bind
-- UIs such as PadBag) into the active layer's paddle slot.
local _, ns = ...

local PANEL_COUNT = ns.PANEL_COUNT
local PADDLE_COUNT = ns.PADDLE_COUNT
local LAYOUT = ns.LAYOUT
local PANELS = ns.PANELS
local buttons = ns.buttons
local focusRouting = ns.focusRouting
local Print = ns.Print
local SafeCall = ns.SafeCall
local GetVisualPanelFromGamepadState = ns.GetVisualPanelFromGamepadState
local ConfigureSecureAction = ns.ConfigureSecureAction
local UpdateButtonVisual = ns.UpdateButtonVisual
local PutCursorIntoButton = ns.PutCursorIntoButton
local ConvertCursorToFallbackAction = ns.ConvertCursorToFallbackAction
local SetFallbackAction = ns.SetFallbackAction
local GetFallbackActionDisplay = ns.GetFallbackActionDisplay
local IsSecret = ns.IsSecret

local CLEARED_ATTRIBUTES = { "type", "action", "spell", "item", "macrotext" }
local BINDABLE_CURSOR_TYPES = {
    spell = true, item = true, macro = true, action = true,
    companion = true, flyout = true, equipmentset = true, petaction = true,
}

local BIND_TAIL_SECONDS = 0.2

local suppressed = false
local highlightedPanel
local apiPending
local lastBindAt
local nativeBindActive = false
local nativePending
local lastFocusedAction
local nativeStrataRaised = false
local savedPanelStrata = {}
local NATIVE_BIND_GAP = 4
local nativeLayoutNextCheck = 0
local nativeLayoutTopFrame
local nativeLayoutTopValue
local nativeLayoutClearanceSource
local nativeBindAnchor = CreateFrame("Frame", nil, UIParent)
nativeBindAnchor:SetSize(1, 1)
nativeBindAnchor:Hide()

local function IsNativeBindVisible()
    local editFrame = _G.GamepadActionBarEditFramePageUnit
    if not editFrame or type(editFrame.IsVisible) ~= "function" then
        return false
    end
    local ok, visible = pcall(editFrame.IsVisible, editFrame)
    return ok and visible == true
end

local function IsNativeBindActive()
    if IsNativeBindVisible() then
        local playerSpells = _G.PlayerSpellsFrame
        if playerSpells and type(playerSpells.IsVisible) == "function" then
            local ok, visible = pcall(playerSpells.IsVisible, playerSpells)
            if ok and visible == true then
                return true
            end
        end
        if nativePending ~= nil then
            return true
        end
    end
    return false
end

local function ReadFocusedActionDescriptor()
    local fields = { "spellBookItemInfo", "slotIndex", "spellBank", "pbBag", "pbSlot", "itemID" }
    local current = _G.SmartNavigation and _G.SmartNavigation.currentButton
    for _ = 1, 5 do
        if not current then
            break
        end
        local info
        local okInfo, value = pcall(function() return current.spellBookItemInfo end)
        if okInfo and type(value) == "table" then
            info = value
        end
        if info and info.spellID and not info.isPassive and not info.isOffSpec then
            local okSlot, slotIndex = pcall(function() return current.slotIndex end)
            local okBank, spellBank = pcall(function() return current.spellBank end)
            return {
                kind = "spell",
                spellID = info.spellID,
                name = info.name,
                slotIndex = okSlot and slotIndex or nil,
                spellBank = okBank and spellBank or nil,
            }
        end
        local okItem, itemID = pcall(function() return current.itemID end)
        local okBag, bag = pcall(function() return current.pbBag end)
        local okSlot2, slot = pcall(function() return current.pbSlot end)
        if okItem and type(itemID) == "number"
            and ((okBag and type(bag) == "number") or (okSlot2 and type(slot) == "number")) then
            return {
                kind = "item",
                itemID = itemID,
                bag = okBag and bag or nil,
                slot = okSlot2 and slot or nil,
            }
        end
        local okParent, parent = pcall(function() return current.GetParent and current:GetParent() or nil end)
        current = okParent and parent or nil
    end

    local playerSpells = _G.PlayerSpellsFrame
    if playerSpells and type(playerSpells.GetSmartNavSpellBookItemInfo) == "function" then
        local ok, info = pcall(playerSpells.GetSmartNavSpellBookItemInfo, playerSpells)
        if ok and type(info) == "table" and info.spellID and not info.isPassive and not info.isOffSpec then
            return { kind = "spell", spellID = info.spellID, name = info.name }
        end
    end
    return nil
end

local function UpdateNativeBindCache()
    local visibleBind = IsNativeBindVisible()
    local playerSpells = _G.PlayerSpellsFrame
    local playerSpellsVisible = false
    if playerSpells and type(playerSpells.IsVisible) == "function" then
        local ok, visible = pcall(playerSpells.IsVisible, playerSpells)
        playerSpellsVisible = ok and visible == true
    end

    local active = visibleBind and (playerSpellsVisible or nativePending ~= nil)
    if active then
        if not nativeBindActive then
            nativePending = lastFocusedAction
        end
    else
        nativePending = nil
    end

    if playerSpellsVisible and not active then
        local descriptor = ReadFocusedActionDescriptor()
        if descriptor then
            lastFocusedAction = descriptor
        end
    elseif not playerSpellsVisible and not active then
        lastFocusedAction = nil
    end

    nativeBindActive = active
end

local function GetNativePickup(descriptor)
    if type(descriptor) ~= "table" then
        return nil
    end
    if descriptor.kind == "spell" and descriptor.spellID then
        local pickup = (C_Spell and type(C_Spell.PickupSpell) == "function" and C_Spell.PickupSpell) or PickupSpell
        if type(pickup) == "function" then
            return pickup, { descriptor.spellID }
        end
        if type(descriptor.slotIndex) == "number"
            and C_SpellBook and type(C_SpellBook.PickupSpellBookItem) == "function" then
            local slotIndex = descriptor.slotIndex
            local spellBank = type(descriptor.spellBank) == "number" and descriptor.spellBank
                or (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
            return function()
                return C_SpellBook.PickupSpellBookItem(slotIndex, spellBank)
            end, {}
        end
    elseif descriptor.kind == "item" then
        if descriptor.itemID and ((C_Item and type(C_Item.PickupItem) == "function") or type(PickupItem) == "function") then
            local pickup = (C_Item and C_Item.PickupItem) or PickupItem
            return pickup, { descriptor.itemID }
        end
        if type(descriptor.bag) == "number" and type(descriptor.slot) == "number" then
            local bag, slot = descriptor.bag, descriptor.slot
            if C_Container and type(C_Container.PickupContainerItem) == "function" then
                return function()
                    return C_Container.PickupContainerItem(bag, slot)
                end, {}
            elseif type(PickupBagItem) == "function" then
                return PickupBagItem, { bag, slot }
            end
        end
    end
    return nil
end

local function TryExitNativeBindMode()
    local editFrame = _G.GamepadActionBarEditFramePageUnit
    local playerSpells = _G.PlayerSpellsFrame
    local called = false
    local patterns = {
        "^stop.*bind", "^cancel.*bind", "^end.*bind", "^exit.*bind", "^finish.*bind",
        "^stop.*mapping", "^cancel.*mapping", "^end.*mapping", "^exit.*mapping", "^finish.*mapping",
    }
    for _, frame in ipairs({ editFrame, playerSpells }) do
        if type(frame) == "table" then
            pcall(function()
                for key, value in pairs(frame) do
                    if type(key) == "string" and type(value) == "function" then
                        local lower = key:lower()
                        for _, pattern in ipairs(patterns) do
                            if lower:match(pattern) then
                                local ok, result = pcall(value, frame)
                                if ok and result ~= false then
                                    called = true
                                end
                                break
                            end
                        end
                    end
                end
            end)
        end
    end
    if editFrame and type(editFrame.ClearSpellMappingHighlights) == "function" then
        pcall(editFrame.ClearSpellMappingHighlights, editFrame)
    end
    return called
end

local function FrameChildren(frame)
    local out = {}
    if not frame or type(frame.GetChildren) ~= "function" then
        return out
    end
    local ok, result = pcall(function()
        return { frame:GetChildren() }
    end)
    if not ok or type(result) ~= "table" then
        return out
    end
    if #result == 1 and type(result[1]) == "table" then
        return result[1]
    end
    return result
end

local function FrameActuallyVisible(frame)
    if not frame or type(frame.IsVisible) ~= "function" then
        return false
    end
    local ok, visible = pcall(frame.IsVisible, frame)
    return ok and visible == true
end

local function FrameTopNormalized(frame)
    local okTop, top = pcall(function() return frame:GetTop() end)
    if not okTop or type(top) ~= "number" then
        return nil
    end
    local scale = 1
    local okScale, value = pcall(function() return frame:GetEffectiveScale() end)
    if okScale and type(value) == "number" and value > 0 then
        scale = value
    end
    local uiScale = 1
    if UIParent and type(UIParent.GetEffectiveScale) == "function" then
        local okUi, uiValue = pcall(UIParent.GetEffectiveScale, UIParent)
        if okUi and type(uiValue) == "number" and uiValue > 0 then
            uiScale = uiValue
        end
    end
    return top * scale / uiScale
end

local function FrameName(frame)
    if not frame or type(frame.GetName) ~= "function" then
        return nil
    end
    local ok, name = pcall(frame.GetName, frame)
    return ok and type(name) == "string" and name or nil
end

local function FrameCenterNormalized(frame)
    local ok, cx, cy = pcall(function()
        local x, y = frame:GetCenter()
        return tonumber(x), tonumber(y)
    end)
    if not ok or type(cx) ~= "number" or type(cy) ~= "number" then
        return nil, nil
    end
    local scale = 1
    local okScale, value = pcall(function() return frame:GetEffectiveScale() end)
    if okScale and type(value) == "number" and value > 0 then
        scale = value
    end
    local uiScale = 1
    if UIParent and type(UIParent.GetEffectiveScale) == "function" then
        local okUi, uiValue = pcall(UIParent.GetEffectiveScale, UIParent)
        if okUi and type(uiValue) == "number" and uiValue > 0 then
            uiScale = uiValue
        end
    end
    return cx * scale / uiScale, cy * scale / uiScale
end

local function FindNativeBindClearance()
    local mainBar = _G.GamepadMainActionBarFrame
    local editFrame = _G.GamepadActionBarEditFramePageUnit
    local roots = {}
    local function addRoot(frame)
        if frame and type(frame) == "table" then
            roots[#roots + 1] = frame
            local okUnit, unit = pcall(function() return frame.PageUnit end)
            if okUnit and unit and unit ~= frame then
                roots[#roots + 1] = unit
            end
        end
    end
    addRoot(mainBar)
    addRoot(editFrame)

    local bestFrame, bestTop, bestSource
    local visited = {}
    local queue = {}
    for _, root in ipairs(roots) do
        queue[#queue + 1] = { frame = root, depth = 0 }
    end
    local index = 1
    while index <= #queue and #queue < 1200 do
        local item = queue[index]
        index = index + 1
        local frame = item.frame
        if frame and not visited[frame] then
            visited[frame] = true
            local name = FrameName(frame)
            local isTracker = name and (name:match("PageTracker") or name:match("PageNav"))
            local isBar = name and (name:match("Bar$") or name == "GamepadMainActionBarFrame")
            if (isTracker or isBar) and FrameActuallyVisible(frame) then
                local top = FrameTopNormalized(frame)
                if top and (not bestTop or top > bestTop) then
                    bestTop = top
                    bestFrame = frame
                    if isTracker then
                        bestSource = "pageTracker"
                    elseif name == "GamepadMainActionBarFrame" then
                        bestSource = "mainBar"
                    else
                        bestSource = "bar"
                    end
                end
            end
            if item.depth < 5 then
                for _, child in ipairs(FrameChildren(frame)) do
                    if child then
                        queue[#queue + 1] = { frame = child, depth = item.depth + 1 }
                    end
                end
            end
        end
    end
    if bestFrame then
        return bestFrame, bestSource, bestTop
    end
    if mainBar and FrameActuallyVisible(mainBar) then
        return mainBar, "mainBar", FrameTopNormalized(mainBar)
    end
    if editFrame and FrameActuallyVisible(editFrame) then
        return editFrame, "editFrame", FrameTopNormalized(editFrame)
    end
    return mainBar or editFrame, "fallback", nil
end

local function DescribeGeometry(frame)
    if not frame then
        return "nil"
    end
    local parts = {}
    local function add(key, fn)
        local ok, value = pcall(fn)
        if ok and value ~= nil then
            parts[#parts + 1] = key .. "=" .. tostring(value)
        end
    end
    add("name", function() return FrameName(frame) or "?" end)
    add("left", function() return frame:GetLeft() end)
    add("right", function() return frame:GetRight() end)
    add("top", function() return frame:GetTop() end)
    add("bottom", function() return frame:GetBottom() end)
    add("center", function()
        local x, y = frame:GetCenter()
        return string.format("%.1f,%.1f", tonumber(x) or 0, tonumber(y) or 0)
    end)
    add("scale", function() return string.format("%.3f", frame:GetEffectiveScale()) end)
    local topNorm = FrameTopNormalized(frame)
    local cxNorm, cyNorm = FrameCenterNormalized(frame)
    if topNorm then
        parts[#parts + 1] = string.format("topNorm=%.1f", topNorm)
    end
    if cxNorm then
        parts[#parts + 1] = string.format("centerNorm=%.1f,%.1f", cxNorm, cyNorm)
    end
    return table.concat(parts, " ")
end

local function PositionPanelsAboveNativeBind()
    local clearance, clearanceSource, clearanceTop = FindNativeBindClearance()
    if not clearance then
        return
    end
    if not clearanceTop then
        clearanceTop = FrameTopNormalized(clearance) or 0
    end
    nativeLayoutTopFrame = clearance
    nativeLayoutTopValue = clearanceTop
    nativeLayoutClearanceSource = clearanceSource

    nativeBindAnchor:ClearAllPoints()
    nativeBindAnchor:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, clearanceTop + NATIVE_BIND_GAP)

    local uiScale = 1
    if UIParent and type(UIParent.GetEffectiveScale) == "function" then
        local okUi, value = pcall(UIParent.GetEffectiveScale, UIParent)
        if okUi and type(value) == "number" and value > 0 then
            uiScale = value
        end
    end

    local compact = ns.compactLayoutActive == true
    local scale = (ArinControllerDB and tonumber(ArinControllerDB.hudScale)) or 1
    local step = (LAYOUT.PANEL_WIDTH + 16) * scale
    for panelIndex = 1, PANEL_COUNT do
        local panel = ns.panelFrames and ns.panelFrames[panelIndex]
        if panel then
            local expanded = panel.expanded == true
            local spacing = expanded and LAYOUT.GRID_SPACING_EXPANDED or LAYOUT.GRID_SPACING_COLLAPSED
            local buttonSize = expanded and LAYOUT.BUTTON_SIZE_EXPANDED or LAYOUT.BUTTON_SIZE_COLLAPSED
            local insetLocal = (LAYOUT.PANEL_HEIGHT / 2) + LAYOUT.GRID_CENTER_Y
                - (spacing / 2) - (buttonSize / 2)
            local panelScale = 1
            local okScale, value = pcall(function() return panel:GetEffectiveScale() end)
            if okScale and type(value) == "number" and value > 0 then
                panelScale = value
            end
            local inset = insetLocal * panelScale / uiScale
            local offset = 0
            if not compact then
                offset = (panelIndex - 2.5) * step
            end
            panel:ClearAllPoints()
            panel:SetPoint("BOTTOM", nativeBindAnchor, "BOTTOM", offset, -inset)
        end
    end
end

local function RestorePanelLayout()
    if ns.SetPanelPosition then
        for panelIndex = 1, PANEL_COUNT do
            ns.SetPanelPosition(panelIndex)
        end
    end
    nativeLayoutTopFrame = nil
    nativeLayoutTopValue = nil
    nativeLayoutClearanceSource = nil
end

local function RaisePanelsForNativeBind(raised)
    raised = raised == true
    if nativeStrataRaised == raised then
        return
    end
    nativeStrataRaised = raised
    for panelIndex = 1, PANEL_COUNT do
        local panel = ns.panelFrames and ns.panelFrames[panelIndex]
        if panel then
            if raised then
                if savedPanelStrata[panelIndex] == nil then
                    savedPanelStrata[panelIndex] = panel:GetFrameStrata()
                end
                panel:SetFrameStrata("DIALOG")
            elseif savedPanelStrata[panelIndex] then
                panel:SetFrameStrata(savedPanelStrata[panelIndex])
                savedPanelStrata[panelIndex] = nil
            else
                panel:SetFrameStrata("LOW")
            end
        end
    end
    if raised then
        PositionPanelsAboveNativeBind()
        nativeLayoutNextCheck = GetTime() + 0.1
    else
        RestorePanelLayout()
    end
end

local function UpdateNativeBindLayout()
    if not nativeStrataRaised then
        return
    end
    if InCombatLockdown() or (ns.IsSettingsWindowShown and ns.IsSettingsWindowShown()) then
        return
    end
    local now = GetTime()
    if now < nativeLayoutNextCheck then
        return
    end
    nativeLayoutNextCheck = now + 0.1
    local clearance, _, clearanceTop = FindNativeBindClearance()
    if clearance and (clearance ~= nativeLayoutTopFrame
        or (clearanceTop and (not nativeLayoutTopValue or math.abs(clearanceTop - nativeLayoutTopValue) > 0.5))) then
        PositionPanelsAboveNativeBind()
    end
end

local function IsBindableCursorHeld()
    if type(GetCursorInfo) ~= "function" then
        return false
    end
    local cursorType = SafeCall(GetCursorInfo)
    return type(cursorType) == "string" and BINDABLE_CURSOR_TYPES[cursorType] == true
end

local function GetApiPendingPickup()
    if not apiPending then
        return nil
    end
    local ok, pickupFunc, pickupArgs = pcall(apiPending.getPickup)
    if not ok or type(pickupFunc) ~= "function" then
        return nil
    end
    if type(pickupArgs) ~= "table" then
        pickupArgs = {}
    end
    return pickupFunc, pickupArgs
end

local function GetPendingSource()
    local pickupFunc, pickupArgs = GetApiPendingPickup()
    if pickupFunc then
        return "api", pickupFunc, pickupArgs
    end
    if nativeBindActive and nativePending then
        local nativePickup, nativeArgs = GetNativePickup(nativePending)
        if nativePickup then
            return "native", nativePickup, nativeArgs
        end
    end
    if IsBindableCursorHeld() then
        return "cursor"
    end
    return nil
end

local function SetButtonsSuppressed(value)
    if suppressed == value then
        return
    end
    suppressed = value
    for panelIndex = 1, PANEL_COUNT do
        for paddleIndex = 1, PADDLE_COUNT do
            local button = buttons[panelIndex] and buttons[panelIndex][paddleIndex]
            if button then
                if value then
                    for _, name in ipairs(CLEARED_ATTRIBUTES) do
                        button:SetAttribute(name, nil)
                    end
                    focusRouting.SyncAttributes(button)
                else
                    ConfigureSecureAction(button)
                    UpdateButtonVisual(button)
                end
            end
        end
    end
end

local function ClearPanelHighlights(panelIndex)
    if not panelIndex then
        return
    end
    for paddleIndex = 1, PADDLE_COUNT do
        local button = buttons[panelIndex] and buttons[panelIndex][paddleIndex]
        local visual = button and button.visual
        if visual and visual.bindHighlight then
            visual.bindHighlight:Hide()
        end
    end
end

local function SetHighlightedPanel(panelIndex)
    if panelIndex and (panelIndex < 1 or panelIndex > PANEL_COUNT) then
        panelIndex = 1
    end
    if highlightedPanel == panelIndex then
        return
    end
    ClearPanelHighlights(highlightedPanel)
    highlightedPanel = panelIndex
    if panelIndex then
        for paddleIndex = 1, PADDLE_COUNT do
            local button = buttons[panelIndex] and buttons[panelIndex][paddleIndex]
            local visual = button and button.visual
            if visual and visual.bindHighlight then
                visual.bindHighlight:Show()
            end
        end
    end
end

local function GetApiPendingPanelIndex()
    if not apiPending or type(apiPending.getPanelIndex) ~= "function" then
        return nil
    end
    local ok, value = pcall(apiPending.getPanelIndex)
    if not ok then
        return nil
    end
    local okNumber, panelIndex = pcall(tonumber, value)
    if not okNumber or not panelIndex then
        return nil
    end
    panelIndex = math.floor(panelIndex)
    if panelIndex < 1 or panelIndex > PANEL_COUNT then
        return nil
    end
    return panelIndex
end

local function GetTargetButton(paddleIndex, panelOverride)
    local panelIndex = panelOverride
    if type(panelIndex) ~= "number" or panelIndex < 1 or panelIndex > PANEL_COUNT then
        panelIndex = GetVisualPanelFromGamepadState()
    end
    if type(panelIndex) ~= "number" or panelIndex < 1 or panelIndex > PANEL_COUNT then
        panelIndex = 1
    end
    local button = buttons[panelIndex] and buttons[panelIndex][paddleIndex]
    if not button then
        return nil
    end
    return button, panelIndex
end

local function ClearCursorSafe()
    if type(ClearCursor) == "function" then
        pcall(ClearCursor)
    end
end

local function ReadCursorTuple()
    if type(GetCursorInfo) ~= "function" then
        return {}
    end
    local ok, a, b, c, d = pcall(GetCursorInfo)
    if not ok then
        return {}
    end
    return { a, b, c, d }
end

local function CursorTupleText(tuple)
    if type(tuple) ~= "table" or #tuple == 0 then
        return "empty"
    end
    local parts = {}
    for i = 1, #tuple do
        local ok, text = pcall(tostring, tuple[i])
        parts[#parts + 1] = ok and text or "?"
    end
    return table.concat(parts, ",")
end

local function CursorTupleEquals(a, b)
    if #a ~= #b then
        return false
    end
    for i = 1, #a do
        if a[i] ~= b[i] then
            return false
        end
    end
    return true
end

local function PlacePendingPickup(button, pickupFunc, pickupArgs)
    local detail = {
        method = button.actionSlot and "native" or "fallback",
        slot = button.actionSlot,
    }
    if InCombatLockdown() then
        Print("Actions cannot be changed during combat.")
        detail.error = "combat"
        return false, detail
    end

    local args = pickupArgs or {}
    detail.argCount = #args

    if button.actionSlot then
        local util = _G.GamepadActionBarBindingUtil
        if type(util) == "table" and type(util.AssignActionToGamepadStandardSlot) == "function" then
            local ok, placed = pcall(util.AssignActionToGamepadStandardSlot,
                button.actionSlot, pickupFunc, unpack(args))
            detail.assign = ok and tostring(placed) or ("error:" .. tostring(placed))
            if ok and placed == true then
                UpdateButtonVisual(button)
                return true, detail
            end
        else
            detail.assign = "unavailable"
        end

        ClearCursorSafe()
        local okPick, pickError = pcall(pickupFunc, unpack(args))
        detail.pickupOk = okPick
        if not okPick then
            detail.pickupError = tostring(pickError)
            return false, detail
        end
        local pre = ReadCursorTuple()
        detail.cursor = CursorTupleText(pre)
        if #pre == 0 then
            ClearCursorSafe()
            detail.error = "empty cursor after pickup"
            return false, detail
        end
        local place = (type(PlaceAction) == "function" and PlaceAction)
            or (type(C_ActionBar) == "table" and type(C_ActionBar.PutActionInSlot) == "function" and C_ActionBar.PutActionInSlot)
            or nil
        if not place then
            ClearCursorSafe()
            detail.error = "no placement API"
            return false, detail
        end
        local okPlace, placeError = pcall(place, button.actionSlot)
        local post = ReadCursorTuple()
        ClearCursorSafe()
        detail.place = okPlace and ("ok:" .. CursorTupleText(post)) or ("error:" .. tostring(placeError))
        if not okPlace then
            return false, detail
        end
        if #post > 0 and CursorTupleEquals(pre, post) then
            detail.error = "cursor unchanged after placement"
            return false, detail
        end
        UpdateButtonVisual(button)
        return true, detail
    end

    ClearCursorSafe()
    local okPick, pickError = pcall(pickupFunc, unpack(args))
    detail.pickupOk = okPick
    if not okPick then
        detail.pickupError = tostring(pickError)
        return false, detail
    end
    local cursor = ReadCursorTuple()
    detail.cursor = CursorTupleText(cursor)
    if #cursor == 0 then
        ClearCursorSafe()
        detail.error = "empty cursor after pickup"
        return false, detail
    end
    local action = ConvertCursorToFallbackAction()
    if not action then
        ClearCursorSafe()
        detail.error = "unsupported cursor payload"
        return false, detail
    end
    SetFallbackAction(button, action)
    ClearCursorSafe()
    detail.action = tostring(action.kind) .. ":" .. tostring(action.id)
    return true, detail
end

local function ClearCursorIfHeld()
    if type(ClearCursor) == "function" and type(GetCursorInfo) == "function" and GetCursorInfo() then
        ClearCursor()
    end
end

local BIND_WATCH_DURATION = 45
local BIND_WATCH_INTERVAL = 0.5
local BIND_WATCH_MAX_ENTRIES = 90
local bindWatch

local function CleanText(value, limit)
    if type(issecretvalue) == "function" then
        local okSecret, secret = pcall(issecretvalue, value)
        if okSecret and secret then
            return "secret"
        end
    end
    local ok, text = pcall(tostring, value)
    if not ok then
        return "unprintable"
    end
    text = text:gsub("[\r\n\t]", " "):gsub("[%z\1-\31]", "?")
    limit = limit or 240
    if #text > limit then
        text = text:sub(1, limit) .. "..."
    end
    return text
end

local function SafeValueText(value)
    if type(value) == "string" or type(value) == "number" or type(value) == "boolean" then
        return CleanText(value)
    end
    return type(value)
end

local function DumpTable(lines, prefix, tbl, maxEntries)
    if type(tbl) ~= "table" then
        lines[#lines + 1] = prefix .. "=unavailable"
        return
    end
    local entries = {}
    pcall(function()
        for key, value in pairs(tbl) do
            entries[#entries + 1] = { tostring(key), value }
        end
    end)
    table.sort(entries, function(a, b) return a[1] < b[1] end)
    local limit = math.min(#entries, maxEntries or 80)
    for i = 1, limit do
        local key, value = entries[i][1], entries[i][2]
        lines[#lines + 1] = prefix .. "." .. CleanText(key, 80) .. "=" .. SafeValueText(value)
    end
    if #entries > limit then
        lines[#lines + 1] = prefix .. "...(" .. tostring(#entries - limit) .. " more)"
    end
end

local function Visible(frame)
    if not frame or type(frame.IsVisible) ~= "function" then
        return false
    end
    local ok, shown = pcall(frame.IsVisible, frame)
    return ok and shown == true
end

local WIDGET_FIELDS = { "spellBookItemInfo", "slotIndex", "spellBank", "spellID", "pbBag", "pbSlot", "itemID", "id", "index", "name" }

local function DescribeButtonFrame(frame)
    if not frame then
        return "nil"
    end
    local parts = {}
    local current = frame
    for level = 0, 4 do
        if not current then
            break
        end
        local segment = {}
        if level == 0 then
            local okType, objectType = pcall(function()
                return current.GetObjectType and current:GetObjectType() or type(current)
            end)
            segment[#segment + 1] = "obj=" .. tostring(okType and objectType or "?")
        end
        local okName, name = pcall(function()
            return current.GetName and current:GetName() or "?"
        end)
        segment[#segment + 1] = "name=" .. CleanText(okName and name or "?", 80)
        local hasField = false
        for _, field in ipairs(WIDGET_FIELDS) do
            local ok, value = pcall(function() return current[field] end)
            if ok and value ~= nil then
                hasField = true
                if type(value) == "table" then
                    local nested = {}
                    for _, sub in ipairs({ "spellID", "name", "itemType", "isPassive", "isOffSpec", "id" }) do
                        local okSub, subValue = pcall(function() return value[sub] end)
                        if okSub and subValue ~= nil then
                            nested[#nested + 1] = sub .. "=" .. SafeValueText(subValue)
                        end
                    end
                    segment[#segment + 1] = field .. "={ " .. table.concat(nested, ", ") .. " }"
                else
                    segment[#segment + 1] = field .. "=" .. SafeValueText(value)
                end
            end
        end
        if level == 0 or hasField then
            parts[#parts + 1] = string.format("L%d{%s}", level, table.concat(segment, " "))
        else
            parts[#parts + 1] = string.format("L%d{%s}", level, segment[2] or "")
        end
        local okParent, parent = pcall(function()
            return current.GetParent and current:GetParent() or nil
        end)
        current = okParent and parent or nil
    end
    return table.concat(parts, " ")
end

local function HasWidgetFields(frame)
    for _, field in ipairs(WIDGET_FIELDS) do
        local ok, value = pcall(function() return frame[field] end)
        if ok and value ~= nil then
            return true
        end
    end
    return false
end

local function GetFrameChildren(frame)
    local out = {}
    if not frame or type(frame.GetChildren) ~= "function" then
        return out
    end
    local ok, result = pcall(function()
        return { frame:GetChildren() }
    end)
    if not ok or type(result) ~= "table" then
        return out
    end
    if #result == 1 and type(result[1]) == "table" then
        return result[1]
    end
    return result
end

local function ScanSpellFrameWidgets(lines, prefix, root, maxDepth, maxItems)
    if not root then
        return
    end
    local queue = { { frame = root, depth = 0 } }
    local index = 1
    local found = 0
    local limit = maxItems or 8
    while index <= #queue and found < limit and #queue < 1500 do
        local item = queue[index]
        index = index + 1
        local frame = item.frame
        if item.depth > 0 and HasWidgetFields(frame) then
            lines[#lines + 1] = prefix .. " " .. DescribeButtonFrame(frame)
            found = found + 1
        end
        if item.depth < (maxDepth or 4) then
            for _, child in ipairs(GetFrameChildren(frame)) do
                queue[#queue + 1] = { frame = child, depth = item.depth + 1 }
            end
        end
    end
end

local function DescribeFrameState(frame)
    if not frame then
        return "nil"
    end
    local parts = {}
    local function add(key, getter)
        local ok, value = pcall(getter)
        if ok then
            parts[#parts + 1] = key .. "=" .. tostring(value)
        end
    end
    add("shown", function() return frame:IsShown() end)
    add("visible", function() return frame:IsVisible() end)
    add("strata", function() return frame:GetFrameStrata() end)
    add("level", function() return frame:GetFrameLevel() end)
    add("scale", function() return frame:GetScale() end)
    add("alpha", function() return frame:GetAlpha() end)
    return table.concat(parts, " ")
end

local function ScanBindGlobals()
    local found = {}
    pcall(function()
        for name, value in pairs(_G) do
            if type(name) == "string" and name:match("Bind") and not name:match("^C_") then
                found[#found + 1] = CleanText(name, 100) .. "=" .. type(value)
            end
        end
    end)
    table.sort(found)
    if #found > 120 then
        local trimmed = {}
        for i = 1, 120 do
            trimmed[i] = found[i]
        end
        trimmed[121] = "..." .. tostring(#found - 120) .. " more"
        return trimmed
    end
    return found
end

local function ScanVisibleBindFrames()
    local names = {}
    if type(EnumerateFrames) ~= "function" then
        return names
    end
    pcall(function()
        local frame = EnumerateFrames()
        local steps = 0
        while frame and steps < 40000 do
            steps = steps + 1
            local name = frame.GetName and frame:GetName()
            if type(name) == "string" and name ~= ""
                and (name:match("Bind") or name:match("Crossbar") or name:match("GamepadActionBar")
                    or name:match("PlayerSpells") or name:match("SpellBook"))
                and frame.IsVisible and frame:IsVisible() then
                names[#names + 1] = CleanText(name, 100)
                if #names >= 60 then
                    break
                end
            end
            frame = EnumerateFrames(frame)
        end
    end)
    table.sort(names)
    return names
end

local function BuildBindSnapshot(now, full)
    local watch = bindWatch
    local lines = {}
    local cursorType, cursorA, cursorB, cursorC = nil, nil, nil, nil
    if type(GetCursorInfo) == "function" then
        local ok, a, b, c, d = pcall(GetCursorInfo)
        if ok then
            cursorType, cursorA, cursorB, cursorC = a, b, c, d
        end
    end
    local panelIndex = GetVisualPanelFromGamepadState()
    local panelLabel = PANELS[panelIndex] and PANELS[panelIndex].label or tostring(panelIndex)
    local tailAge = lastBindAt and (GetTime() - lastBindAt) or nil
    lines[#lines + 1] = string.format(
        "t=%.3f sinceStart=%.3f cursor=%s (%s, %s, %s) visual=%s suppressed=%s api=%s pending=%s nativeActive=%s nativePending=%s tailAge=%s combat=%s",
        now, now - watch.startedAt, tostring(cursorType), SafeValueText(cursorA), SafeValueText(cursorB), SafeValueText(cursorC),
        panelLabel, tostring(suppressed), tostring(apiPending ~= nil), tostring(ns.IsPaddleBindPending()),
        tostring(nativeBindActive), tostring(nativePending ~= nil),
        tailAge and string.format("%.3f", tailAge) or "none", tostring(InCombatLockdown())
    )

    local crossbarFocused = nil
    if ns.IsNativeCrossbarFocused then
        local ok, value = pcall(ns.IsNativeCrossbarFocused)
        crossbarFocused = ok and value or nil
    end
    local gamepadStyle = nil
    if C_InputInterfaceStyle and type(C_InputInterfaceStyle.GetCurrentStyle) == "function" then
        local ok, value = pcall(C_InputInterfaceStyle.GetCurrentStyle)
        gamepadStyle = ok and value or nil
    end
    lines[#lines + 1] = string.format(
        "crossbarFocused=%s gamepadStyle=%s spellbook=%s playerSpells=%s bags=%s padBagOverlay=%s",
        tostring(crossbarFocused), tostring(gamepadStyle),
        tostring(Visible(_G.SpellBookFrame)), tostring(Visible(_G.PlayerSpellsFrame)),
        tostring(Visible(_G.ContainerFrameCombinedBags)),
        tostring(Visible(_G.PadBagBindOverlay))
    )

    local panelParts = {}
    for i = 1, PANEL_COUNT do
        local panel = ns.panelFrames and ns.panelFrames[i]
        if panel then
            local okAlpha, alpha = pcall(function() return panel:GetAlpha() end)
            local okLevel, level = pcall(function() return panel:GetFrameLevel() end)
            local panelLine = string.format("panel%d shown=%s expanded=%s alpha=%s level=%s active=%s focused=%s",
                i, tostring(Visible(panel)), tostring(panel.expanded),
                tostring(okAlpha and alpha or "?"), tostring(okLevel and level or "?"),
                tostring(panel.isActive), tostring(panel.isFocused))
            panelParts[#panelParts + 1] = panelLine
        end
    end
    lines[#lines + 1] = table.concat(panelParts, " | ")

    local nav = _G.SmartNavigation
    if type(nav) == "table" then
        lines[#lines + 1] = "smartNav current " .. DescribeButtonFrame(nav.currentButton)
        if full then
            if type(nav.activeInfo) == "table" then
                lines[#lines + 1] = "smartNav activeInfo.frame " .. DescribeButtonFrame(nav.activeInfo.frame)
                lines[#lines + 1] = "smartNav activeInfo.lastButton " .. DescribeButtonFrame(nav.activeInfo.lastButton)
                lines[#lines + 1] = "smartNav activeInfo.targetButton " .. DescribeButtonFrame(nav.activeInfo.targetButton)
            end
            DumpTable(lines, "smartNav.activeInfo", nav.activeInfo, 20)
            DumpTable(lines, "smartNav", nav, 15)
        end
    else
        lines[#lines + 1] = "smartNav unavailable"
    end

    local manager = _G.GamepadSharedUtility and _G.GamepadSharedUtility.InputBindingManager
    if type(manager) == "table" then
        local coreOk, coreOnly = pcall(function()
            return manager.IsOnlyCoreBindingSetActive and manager:IsOnlyCoreBindingSetActive()
        end)
        lines[#lines + 1] = "InputBindingManager onlyCore=" .. tostring(coreOk and coreOnly or "unavailable")
        if full then
            DumpTable(lines, "InputBindingManager", manager, 40)
        end
    else
        lines[#lines + 1] = "InputBindingManager unavailable"
    end

    if full then
        local bindingSet = SafeCall(GetCurrentBindingSet)
        local clickMode = SafeCall(InClickBindingMode)
        lines[#lines + 1] = "bindingSet=" .. tostring(bindingSet) .. " clickBindingMode=" .. tostring(clickMode)
        local editFrame = _G.GamepadActionBarEditFramePageUnit
        local mainBar = _G.GamepadMainActionBarFrame
        local mainUnit = _G.GamepadMainActionBarFramePageUnit
        lines[#lines + 1] = "editFrame " .. DescribeFrameState(editFrame)
        lines[#lines + 1] = "mainBar " .. DescribeFrameState(mainBar)
        lines[#lines + 1] = "mainUnit " .. DescribeFrameState(mainUnit)
        local clearance, clearanceSource = FindNativeBindClearance()
        lines[#lines + 1] = "geometry mainBar " .. DescribeGeometry(mainBar)
            .. " | clearance(" .. tostring(clearanceSource) .. ") " .. DescribeGeometry(clearance)
        lines[#lines + 1] = string.format("geometry uiparent width=%s height=%s scale=%s",
            tostring(UIParent:GetWidth()), tostring(UIParent:GetHeight()),
            tostring(UIParent:GetEffectiveScale()))
        for panelIndex = 1, PANEL_COUNT do
            local panel = ns.panelFrames and ns.panelFrames[panelIndex]
            if panel then
                lines[#lines + 1] = "geometry panel" .. panelIndex .. " " .. DescribeGeometry(panel)
            end
        end
        lines[#lines + 1] = "geometry anchor " .. DescribeGeometry(nativeBindAnchor)
        local seenGeoCandidates = {}
        for _, root in ipairs({ mainBar, editFrame }) do
            if root then
                local queue = { root }
                local queueIndex = 1
                while queueIndex <= #queue and #queue < 1200 do
                    local frame = queue[queueIndex]
                    queueIndex = queueIndex + 1
                    if frame and not seenGeoCandidates[frame] then
                        seenGeoCandidates[frame] = true
                        local name = FrameName(frame)
                        if name and (name:match("PageTracker") or name:match("PageNav")) then
                            lines[#lines + 1] = "geometry tracker " .. DescribeGeometry(frame)
                                .. " visible=" .. tostring(FrameActuallyVisible(frame))
                        end
                        for _, child in ipairs(FrameChildren(frame)) do
                            if child then
                                queue[#queue + 1] = child
                            end
                        end
                    end
                end
            end
        end
        if editFrame then
            local okUnit, editUnit = pcall(function() return editFrame.PageUnit end)
            if okUnit and editUnit then
                lines[#lines + 1] = "editUnit " .. DescribeFrameState(editUnit)
            end
        end
        DumpTable(lines, "GamepadActionBarEditFramePageUnit", editFrame, 140)
        DumpTable(lines, "PlayerSpellsFrame", _G.PlayerSpellsFrame, 140)
        DumpTable(lines, "SpellBookFrame", _G.SpellBookFrame, 60)
        ScanSpellFrameWidgets(lines, "PlayerSpellsWidget", _G.PlayerSpellsFrame, 4, 8)
        ScanSpellFrameWidgets(lines, "SpellBookWidget", _G.SpellBookFrame, 4, 6)
        if type(_G.GamepadMode) == "table" then
            DumpTable(lines, "GamepadMode", _G.GamepadMode, 25)
        end
        DumpTable(lines, "GamepadActionBarBindingUtil", _G.GamepadActionBarBindingUtil, 80)
        if bindWatch.needFrameScan then
            bindWatch.needFrameScan = false
            lines[#lines + 1] = "visibleFramesNow=" .. table.concat(ScanVisibleBindFrames(), ", ")
        end
    end

    return lines
end

local function AppendBindWatchSnapshot(now, eventText, full)
    local watch = bindWatch
    if not watch then
        return
    end
    local entries = watch.store and watch.store.entries
    if not entries or #entries >= BIND_WATCH_MAX_ENTRIES then
        return
    end
    if eventText then
        full = true
    end
    local lines = BuildBindSnapshot(now, full == true)
    if eventText then
        table.insert(lines, 1, "EVENT " .. CleanText(eventText, 200))
    end
    entries[#entries + 1] = lines
end

local function NoteBindWatchEvent(text)
    if not bindWatch then
        return
    end
    AppendBindWatchSnapshot(GetTime(), text)
end

function ns.IsBindWatchActive()
    return bindWatch ~= nil
end

function ns.StartBindWatch()
    ArinControllerDB = ArinControllerDB or {}
    local startedAt = GetTime()
    local store = {
        startedAt = startedAt,
        entries = {},
        globals = ScanBindGlobals(),
        visibleFrames = ScanVisibleBindFrames(),
    }
    ArinControllerDB.bindWatch = store
    bindWatch = {
        startedAt = startedAt,
        nextSampleAt = 0,
        store = store,
        lastKey = nil,
        lastScanKey = nil,
        needFrameScan = true,
        forceSample = true,
    }
    AppendBindWatchSnapshot(startedAt, "watch started", true)
    Print("Bind watch armed for " .. tostring(BIND_WATCH_DURATION) .. " seconds.")
    Print("Now open the spellbook, press X to bind, wait 1 second, press P1, then cancel.")
    Print("Afterwards run /reload, or type /arincontroller bindwatch again to stop early.")
end

function ns.StopBindWatch()
    local watch = bindWatch
    if not watch then
        return
    end
    local count = watch.store and watch.store.entries and #watch.store.entries or 0
    bindWatch = nil
    Print(string.format("Bind watch stopped with %d snapshot(s) in ArinControllerDB.bindWatch. Run /reload to save them.", count))
end

local function UpdateBindWatch()
    local watch = bindWatch
    if not watch then
        return
    end
    local now = GetTime()
    if now - watch.startedAt > BIND_WATCH_DURATION then
        ns.StopBindWatch(true)
        return
    end

    local cursorType = SafeCall(GetCursorInfo)
    local panelIndex = GetVisualPanelFromGamepadState()
    local crossbarFocused = ns.IsNativeCrossbarFocused and ns.IsNativeCrossbarFocused() or nil
    local editVisible = false
    local editFrame = _G.GamepadActionBarEditFramePageUnit
    if editFrame and type(editFrame.IsVisible) == "function" then
        local okEdit, visible = pcall(editFrame.IsVisible, editFrame)
        editVisible = okEdit and visible == true
    end
    local playerSpellsVisible = Visible(_G.PlayerSpellsFrame)
    local nav = _G.SmartNavigation
    local navName
    if nav and nav.currentButton and nav.currentButton.GetName then
        local okName, name = pcall(nav.currentButton.GetName, nav.currentButton)
        if okName then
            navName = name
        end
    end
    local coreOnly
    local manager = _G.GamepadSharedUtility and _G.GamepadSharedUtility.InputBindingManager
    if type(manager) == "table" then
        local okCore, value = pcall(function()
            return manager.IsOnlyCoreBindingSetActive and manager:IsOnlyCoreBindingSetActive()
        end)
        if okCore then
            coreOnly = value
        end
    end
    local key = table.concat({
        tostring(cursorType), tostring(panelIndex), tostring(suppressed),
        tostring(apiPending ~= nil), tostring(crossbarFocused), tostring(navName), tostring(coreOnly),
        tostring(editVisible), tostring(playerSpellsVisible),
        tostring(nativeBindActive), tostring(nativePending ~= nil),
    }, "|")
    if key ~= watch.lastKey then
        watch.lastKey = key
        watch.forceSample = true
        local scanKey = tostring(editVisible) .. "|" .. tostring(playerSpellsVisible)
        if scanKey ~= watch.lastScanKey then
            watch.lastScanKey = scanKey
            watch.needFrameScan = true
        end
    end

    if now < watch.nextSampleAt and not watch.forceSample then
        return
    end
    local full = watch.forceSample == true
    watch.nextSampleAt = now + BIND_WATCH_INTERVAL
    watch.forceSample = false
    AppendBindWatchSnapshot(now, nil, full)
end

-- Called from the paddle action buttons and the focus-routing routers.
function ns.HandlePaddleBindPress(paddleIndex, down)
    if bindWatch then
        NoteBindWatchEvent(string.format("HandlePaddleBindPress paddle=%s down=%s suppressed=%s combat=%s",
            tostring(paddleIndex), tostring(down), tostring(suppressed), tostring(InCombatLockdown())))
    end
    if not suppressed or InCombatLockdown() or type(paddleIndex) ~= "number" then
        return false
    end
    if not down then
        return true
    end

    local source, pickupFunc, pickupArgs = GetPendingSource()
    if source == nil then
        return true
    end

    local panelOverride
    if source == "api" then
        panelOverride = GetApiPendingPanelIndex()
    end
    local button, panelIndex = GetTargetButton(paddleIndex, panelOverride)
    if not button then
        return true
    end

    if source == "api" then
        local onPlaced = apiPending and apiPending.onPlaced
        local placed, detail = PlacePendingPickup(button, pickupFunc, pickupArgs)
        if bindWatch then
            NoteBindWatchEvent(string.format(
                "API bind paddle=%s panel=%s placed=%s method=%s slot=%s pickupOk=%s cursor=%s assign=%s place=%s action=%s error=%s",
                tostring(paddleIndex), tostring(panelIndex), tostring(placed),
                tostring(detail and detail.method), tostring(detail and detail.slot),
                tostring(detail and detail.pickupOk), tostring(detail and detail.cursor),
                tostring(detail and detail.assign), tostring(detail and detail.place),
                tostring(detail and detail.action),
                tostring(detail and (detail.pickupError or detail.error))))
        end
        if not placed then
            Print("That action could not be bound to the paddle slot.")
            return true
        end
        lastBindAt = GetTime()
        apiPending = nil
        if type(onPlaced) == "function" then
            local okPlaced, placedError = pcall(onPlaced, panelIndex, paddleIndex)
            if bindWatch then
                NoteBindWatchEvent(string.format("API onPlaced ok=%s err=%s",
                    tostring(okPlaced), tostring(placedError)))
            end
        end
        Print(string.format("Bound to %s P%d.", PANELS[panelIndex].label, paddleIndex))
        return true
    end

    if source == "native" then
        local placedName = nativePending and nativePending.name
        if not PlacePendingPickup(button, pickupFunc, pickupArgs) then
            Print("That action could not be bound to the paddle slot.")
            return true
        end
        lastBindAt = GetTime()
        nativePending = nil
        TryExitNativeBindMode()
        Print(string.format("Bound %s to %s P%d.", tostring(placedName or "action"), PANELS[panelIndex].label, paddleIndex))
        return true
    end

    if PutCursorIntoButton(button) then
        lastBindAt = GetTime()
        ClearCursorIfHeld()
        Print(string.format("Bound to %s P%d.", PANELS[panelIndex].label, paddleIndex))
    end
    return true
end

function ns.UpdatePaddleBindMode()
    if ns.IsSettingsWindowShown and ns.IsSettingsWindowShown() then
        return
    end
    if InCombatLockdown() then
        if suppressed then
            ns.pendingSecureRefresh = true
        end
        SetHighlightedPanel(nil)
        return
    end

    local source = GetPendingSource()
    SetButtonsSuppressed(source ~= nil)
    RaisePanelsForNativeBind(nativeBindActive)
    if suppressed then
        SetHighlightedPanel(GetApiPendingPanelIndex() or GetVisualPanelFromGamepadState())
    else
        SetHighlightedPanel(nil)
    end
end

function ns.SetPendingBindAction(getPickup, onPlaced, getPanelIndex)
    if type(getPickup) ~= "function" then
        apiPending = nil
        if bindWatch then
            NoteBindWatchEvent("ClearPendingBindAction (non-function getter)")
        end
        ns.UpdatePaddleBindMode()
        return
    end
    apiPending = {
        getPickup = getPickup,
        onPlaced = onPlaced,
        getPanelIndex = type(getPanelIndex) == "function" and getPanelIndex or nil,
    }
    if bindWatch then
        NoteBindWatchEvent("SetPendingBindAction registered")
    end
    ns.UpdatePaddleBindMode()
end

function ns.ClearPendingBindAction()
    local hadPending = apiPending ~= nil
    apiPending = nil
    if bindWatch then
        NoteBindWatchEvent("ClearPendingBindAction hadPending=" .. tostring(hadPending))
    end
end

local function GetNativeActionDisplayName(actionType, actionID)
    if IsSecret(actionType) or IsSecret(actionID) then
        return nil
    end
    if type(actionType) ~= "string" or actionID == nil then
        return nil
    end
    if actionType == "item" then
        return SafeCall(C_Item and C_Item.GetItemInfo, actionID)
    elseif actionType == "spell" or actionType == "petaction" or actionType == "flyout" then
        local info = SafeCall(C_Spell and C_Spell.GetSpellInfo, actionID)
        if type(info) == "table" then
            return info.name
        end
        return type(info) == "string" and info or nil
    elseif actionType == "macro" then
        return SafeCall(GetMacroInfo, actionID)
    elseif actionType == "equipmentset" then
        return SafeCall(C_EquipmentSet and C_EquipmentSet.GetEquipmentSetInfo, actionID)
    end
    return nil
end

local function GetPaddleTargetDisplay(button)
    if not button then
        return nil
    end
    if button.actionSlot then
        local occupied = false
        local hasAction
        if C_ActionBar and type(C_ActionBar.HasAction) == "function" then
            hasAction = SafeCall(C_ActionBar.HasAction, button.actionSlot)
        elseif type(GetActionInfo) == "function" then
            local actionType = SafeCall(GetActionInfo, button.actionSlot)
            if not IsSecret(actionType) then
                hasAction = actionType ~= nil
            end
        end
        if not IsSecret(hasAction) then
            occupied = hasAction == true
        end
        local icon, name
        if occupied then
            icon = SafeCall(GetActionTexture, button.actionSlot)
            if icon == 0 or icon == "" then
                icon = nil
            end
            local actionType, actionID = SafeCall(GetActionInfo, button.actionSlot)
            name = GetNativeActionDisplayName(actionType, actionID)
                or (not IsSecret(actionType) and actionType)
        end
        return { occupied = occupied, icon = icon, name = name }
    end
    local action = button.actionData
    if action then
        local icon, name = GetFallbackActionDisplay(action)
        return { occupied = true, icon = icon, name = name }
    end
    return { occupied = false }
end

function ns.GetPaddleBindTargets()
    local targets = {}
    for panelIndex = 1, PANEL_COUNT do
        local panel = PANELS[panelIndex]
        local entry = {
            panelIndex = panelIndex,
            label = panel and panel.label or tostring(panelIndex),
            paddles = {},
        }
        for paddleIndex = 1, PADDLE_COUNT do
            local button = buttons[panelIndex] and buttons[panelIndex][paddleIndex]
            local display = GetPaddleTargetDisplay(button) or {}
            local key = ns.GetPaddleKey and ns.GetPaddleKey(paddleIndex) or nil
            local keyLabel
            if key then
                keyLabel = ns.GetKeyDisplayName and ns.GetKeyDisplayName(key) or key
            end
            entry.paddles[paddleIndex] = {
                paddleIndex = paddleIndex,
                key = key,
                keyLabel = keyLabel,
                actionSlot = button and button.actionSlot or nil,
                occupied = display.occupied == true,
                icon = display.icon,
                name = display.name,
            }
        end
        targets[panelIndex] = entry
    end
    return targets
end

function ns.GetActivePaddlePanel()
    local panelIndex = GetVisualPanelFromGamepadState()
    if type(panelIndex) ~= "number" or panelIndex < 1 or panelIndex > PANEL_COUNT then
        panelIndex = 1
    end
    return panelIndex
end

function ns.IsPaddleBindPending()
    if suppressed or IsNativeBindActive() or GetPendingSource() ~= nil then
        return true
    end
    return lastBindAt ~= nil and (GetTime() - lastBindAt) < BIND_TAIL_SECONDS
end

function ns.PrintBindProbe()
    local cursorType, a, b, c = GetCursorInfo and GetCursorInfo() or nil
    local panelIndex = GetVisualPanelFromGamepadState()
    local tailAge = lastBindAt and (GetTime() - lastBindAt) or nil
    Print("Bind probe:")
    local clearance, clearanceSource, clearanceTop = FindNativeBindClearance()
    Print("  nativeBindActive=" .. tostring(IsNativeBindActive())
        .. " nativePending=" .. tostring(nativePending ~= nil)
        .. " lastFocused=" .. tostring(lastFocusedAction and lastFocusedAction.name or "none")
        .. " strataRaised=" .. tostring(nativeStrataRaised)
        .. " clearance=" .. tostring(clearanceSource)
        .. " clearanceTop=" .. (clearanceTop and string.format("%.1f", clearanceTop) or "?")
        .. " gap=" .. tostring(NATIVE_BIND_GAP))
    Print("  geometry mainBar " .. DescribeGeometry(_G.GamepadMainActionBarFrame)
        .. " | clearance " .. DescribeGeometry(clearance))
    Print("  geometry anchor " .. DescribeGeometry(nativeBindAnchor))
    for panelIndex = 1, PANEL_COUNT do
        local panel = ns.panelFrames and ns.panelFrames[panelIndex]
        if panel then
            Print("  geometry panel" .. panelIndex .. " " .. DescribeGeometry(panel))
        end
    end
    Print(string.format("  cursor=%s (%s, %s, %s) visual=%s suppressed=%s api=%s isBindPending=%s tailAge=%s",
        tostring(cursorType), tostring(a), tostring(b), tostring(c),
        PANELS[panelIndex] and PANELS[panelIndex].label or tostring(panelIndex),
        tostring(suppressed), tostring(apiPending ~= nil), tostring(ns.IsPaddleBindPending()),
        tailAge and string.format("%.3f", tailAge) or "none"))
    local usingGamepad = type(IsUsingGamepad) == "function" and SafeCall(IsUsingGamepad)
    Print("  IsUsingGamepad=" .. tostring(usingGamepad)
        .. " gamepadUI=" .. tostring(type(InputUtil) == "table" and type(InputUtil.IsGamepadUIEnabled) == "function"
            and SafeCall(InputUtil.IsGamepadUIEnabled)))
    if type(GamepadActionBarBindingUtil) == "table" then
        local keys = {}
        for key in pairs(GamepadActionBarBindingUtil) do
            keys[#keys + 1] = tostring(key)
        end
        table.sort(keys)
        Print("  GamepadActionBarBindingUtil: " .. table.concat(keys, ", "))
    else
        Print("  GamepadActionBarBindingUtil: unavailable")
    end
    local padBagOverlay = _G.PadBagBindOverlay
    Print("  PadBagBindOverlay shown: " .. tostring(padBagOverlay and SafeCall(padBagOverlay.IsShown, padBagOverlay)))
end

function ns.GetPaddleBindDiagnostic()
    local cursorType = SafeCall(GetCursorInfo)
    local panelIndex = GetVisualPanelFromGamepadState()
    local pending = GetPendingSource()
    return string.format("Paddle bind: %s%s source=%s gate=%s cursor=%s api=%s native=%s%s visual=%s",
        suppressed and "suppressed" or "idle",
        highlightedPanel and (" highlight=" .. PANELS[highlightedPanel].label) or "",
        pending or "none",
        ns.IsPaddleBindPending() and "pending" or "clear",
        tostring(cursorType or "none"),
        apiPending and "yes" or "no",
        nativeBindActive and "active" or "no",
        nativePending and (" pending:" .. tostring(nativePending.name or nativePending.spellID or "?")) or "",
        PANELS[panelIndex] and PANELS[panelIndex].label or tostring(panelIndex))
end

function ns.GetPaddleBindProbeLines()
    local lines = {}
    if not bindWatch then
        lines[1] = "Bind watch: idle (run /arincontroller bindwatch to capture native bind mode)"
        return lines
    end
    local count = bindWatch.store and bindWatch.store.entries and #bindWatch.store.entries or 0
    lines[1] = string.format("Bind watch: active (%d snapshots; /arincontroller bindwatch stops, /reload saves)",
        count)
    for _, line in ipairs(BuildBindSnapshot(GetTime(), true)) do
        lines[#lines + 1] = line
    end
    return lines
end

local watcher = CreateFrame("Frame")
watcher:SetScript("OnUpdate", function()
    UpdateNativeBindCache()
    ns.UpdatePaddleBindMode()
    UpdateNativeBindLayout()
    UpdateBindWatch()
end)

_G.ArinControllerAPI = _G.ArinControllerAPI or {}
_G.ArinControllerAPI.SetPendingBindAction = ns.SetPendingBindAction
_G.ArinControllerAPI.ClearPendingBindAction = ns.ClearPendingBindAction
_G.ArinControllerAPI.IsBindPending = ns.IsPaddleBindPending
_G.ArinControllerAPI.GetPaddleBindTargets = ns.GetPaddleBindTargets
_G.ArinControllerAPI.GetActivePaddlePanel = ns.GetActivePaddlePanel
