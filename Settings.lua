-- The addon's page in the game's Settings window
local _, ns = ...

local PADDLE_COUNT = ns.PADDLE_COUNT
local Print = ns.Print
local GetKeyDisplayName = ns.GetKeyDisplayName
local UpdatePanelVisibility = ns.UpdatePanelVisibility
local StartKeyCapture = ns.StartKeyCapture
local ToggleGuideFrame = ns.ToggleGuideFrame
local ApplyPaddleKeys = ns.ApplyPaddleKeys
local ApplyAppearance = ns.ApplyAppearance
local SetUnlocked = ns.SetUnlocked
local ResetPosition = ns.ResetPosition
local ShowDiagnosticsFrame = ns.ShowDiagnosticsFrame
local GetPaddleKey = ns.GetPaddleKey
local SetPaddleKey = ns.SetPaddleKey
local GetProfileList = ns.GetProfileList
local GetActiveProfile = ns.GetActiveProfile
local CreateProfile = ns.CreateProfile
local SwitchProfile = ns.SwitchProfile
local CopyProfileInto = ns.CopyProfileInto
local DeleteProfile = ns.DeleteProfile

-- Options -> AddOns page. The main page is a vertical Settings layout through
-- InterfacePanelLib (the same library ArinBurnInPrevention! uses), so every row
-- is reachable with the gamepad. Runtime addon text (profile names and paddle
-- key labels) lives on a canvas subcategory instead: the Options search skips
-- canvas layouts, and dynamic text in a measured vertical row taints that search
-- on Forever.
local function RegisterSettings()
    if ns.settingsRegistered
        or not InterfacePanelLib or type(InterfacePanelLib.RegisterAddon) ~= "function"
        or not Settings or type(Settings.RegisterVerticalLayoutCategory) ~= "function" then
        return
    end

    local Panel = InterfacePanelLib:RegisterAddon("ArinController", ArinControllerDB)
    local Category, Layout = Panel:CreateCategory({ Name = "ArinController" })
    ns.settingsLayout = Layout

    -- Applying a setting moves panels and writes the secure driver's
    -- attributes. Run that from the next frame, never inside the Settings value
    -- callback: secure work in that callback taints the Options search on
    -- Forever. Each kind coalesces so a slider drag schedules one apply. The
    -- scheduling call itself is also laundered with securecallfunction, the
    -- same isolation the known taint hotfixes use for value-change callbacks.
    local function SecureCall(fn, ...)
        if type(securecallfunction) == "function" then
            return securecallfunction(fn, ...)
        end
        return fn(...)
    end
    local appearanceQueued = false
    local function ScheduleAppearance()
        if appearanceQueued then
            return
        end
        appearanceQueued = true
        C_Timer.After(0, function()
            appearanceQueued = false
            SecureCall(ApplyAppearance)
        end)
    end

    local visibilityQueued = false
    local function ScheduleVisibility()
        if visibilityQueued then
            return
        end
        visibilityQueued = true
        C_Timer.After(0, function()
            visibilityQueued = false
            SecureCall(UpdatePanelVisibility)
        end)
    end

    local unlockQueued = false
    local unlockValue
    local function ScheduleUnlock(value)
        unlockValue = value
        if unlockQueued then
            return
        end
        unlockQueued = true
        C_Timer.After(0, function()
            unlockQueued = false
            local pending = unlockValue
            unlockValue = nil
            if pending ~= nil then
                SecureCall(SetUnlocked, pending)
            end
        end)
    end

    local resetQueued = false
    local function ScheduleReset()
        if resetQueued then
            return
        end
        resetQueued = true
        C_Timer.After(0, function()
            resetQueued = false
            SecureCall(ResetPosition)
        end)
    end

    local profilesCategory
    local RefreshProfilesCanvas

    Panel:CreateDropdown({
        Category = Category,
        Name = "Controller type",
        Variable = "settingsCreateType",
        Table = ArinControllerCharDB,
        Default = "elite",
        Options = {
            { Value = "elite", Label = "Xbox Elite" },
            { Value = "standard", Label = "Xbox Standard" },
        },
    })

    Panel:CreateButton({
        Category = Category,
        Name = "Create new profile",
        ButtonText = "Create",
        OnClick = function()
            SecureCall(function()
                local profile = CreateProfile(ArinControllerCharDB.settingsCreateType or "elite")
                if profile then
                    Print("Created profile: " .. profile.name .. ". Pick it in 'Active profile' to use it.")
                else
                    Print("Failed to create profile.")
                end
                if RefreshProfilesCanvas then
                    RefreshProfilesCanvas()
                end
            end)
        end,
        Tooltip = "Creates a new, fully unbound profile of the selected controller type. The A/B/X/Y buttons stay on the game's hard-coded defaults; all other buttons are unbound until you assign them.",
    })

    -- Dynamic profile names and paddle keys live on a canvas page. Canvas
    -- layouts are skipped by the Options search, so runtime addon text can
    -- never taint the settings search.
    Panel:CreateButton({
        Category = Category,
        Name = "Profiles and paddle inputs",
        ButtonText = "Open Profiles & Paddles...",
        OnClick = function()
            if profilesCategory and Settings and type(Settings.OpenToCategory) == "function" then
                Settings.OpenToCategory(profilesCategory:GetID())
            end
        end,
        Tooltip = "Choose the active profile, copy/delete profiles, and set the four paddle inputs on a separate page.",
    })

    Panel:CreateCheckbox({
        Category = Category,
        Name = "Unlock panels outside Edit Mode",
        Variable = "unlocked",
        Default = false,
        Tooltip = "Normally ArinController unlocks automatically while WoW Edit Mode is open. Enable this to move the four panels independently without opening Edit Mode.",
        OnChanged = function(_, value)
            SecureCall(ScheduleUnlock, value)
        end,
    })

    Panel:CreateButton({
        Category = Category,
        Name = "Panel positions",
        ButtonText = "Reset All",
        OnClick = function()
            SecureCall(ScheduleReset)
        end,
        Tooltip = "Moves all four paddle panels back to their default spots inside the native crossbar: each panel above the centre of the bar that uses the same trigger combination, LT + RT in the middle of the cross.",
    })

    Panel:CreateCheckbox({
        Category = Category,
        Name = "Only show in gamepad mode",
        Variable = "gamepadOnly",
        Default = true,
        Tooltip = "Hides the paddle panels while the interface is in mouse and keyboard mode. They stay visible while unlocked or in Edit Mode.",
        OnChanged = function()
            SecureCall(ScheduleVisibility)
        end,
    })

    Panel:CreateButton({
        Category = Category,
        Name = "Assign all four in order",
        ButtonText = "Assign P1-P4",
        OnClick = function()
            StartKeyCapture(1, true)
        end,
        Tooltip = "Prompts for P1, P2, P3, and P4 one after another.",
    })

    Panel:CreateButton({
        Category = Category,
        Name = "How to set up the paddles",
        ButtonText = "Setup guide",
        OnClick = function()
            ToggleGuideFrame()
        end,
        Tooltip = "Step-by-step instructions for the Xbox Accessories app, plus a live readout of what WoW receives when you press a paddle.",
    })

    Panel:CreateSlider({
        Category = Category,
        Name = "HUD scale",
        Variable = "hudScale",
        Default = 1.0,
        Min = 0.65, Max = 1.50, Step = 0.05,
        Decimals = 2,
        Tooltip = "Scales all four ArinController panels. 1.00 matches the size of the native crossbar slots.",
        OnChanged = function()
            SecureCall(ScheduleAppearance)
        end,
    })

    Panel:CreateSlider({
        Category = Category,
        Name = "Inactive panel opacity",
        Variable = "inactiveOpacity",
        Default = 1.0,
        Min = 0.10, Max = 1.0, Step = 0.05,
        Decimals = 2,
        Tooltip = "Fades the three unfocused panels. The native crossbar does not fade unfocused bars, so 1.00 is the default.",
        OnChanged = function()
            SecureCall(ScheduleAppearance)
        end,
    })

    Panel:CreateCheckbox({
        Category = Category,
        Name = "Highlight focused panel",
        Variable = "highlightActivePanel",
        Default = true,
        Tooltip = "Draws the native crossbar focus highlight behind the BASE, LT, RT, or LT + RT panel that is currently active. Also respects the game's own action bar highlight setting.",
        OnChanged = function()
            SecureCall(ScheduleAppearance)
        end,
    })

    Panel:CreateSlider({
        Category = Category,
        Name = "Focus highlight strength",
        Variable = "highlightStrength",
        Default = 1.0,
        Min = 0.0, Max = 1.0, Step = 0.05,
        Decimals = 2,
        Tooltip = "Adjusts the strength of the focus highlight. 1.00 matches the native crossbar.",
        OnChanged = function()
            SecureCall(ScheduleAppearance)
        end,
    })

    Panel:CreateCheckbox({
        Category = Category,
        Name = "Show LT / RT modifier icons",
        Variable = "showPanelLabels",
        Default = false,
        Tooltip = "Adds LT, RT, and LT + RT controller prompts below the paddle panels. Off by default because the native crossbar already shows those prompts next to the default panel positions.",
        OnChanged = function()
            SecureCall(ScheduleAppearance)
        end,
    })

    Panel:CreateCheckbox({
        Category = Category,
        Name = "Show paddle prompts on the focused panel",
        Variable = "showPaddleBadges",
        Default = true,
        Tooltip = "Shows the small P1-P4 glyph on assigned actions of the focused panel, like the native button prompts. Also respects the game's own action bar button prompt setting.",
        OnChanged = function()
            SecureCall(ScheduleAppearance)
        end,
    })

    Panel:CreateButton({
        Category = Category,
        Name = "Gamepad integration",
        ButtonText = "View Diagnostics",
        OnClick = function()
            ShowDiagnosticsFrame()
        end,
        Tooltip = "Shows native storage, LT/RT detection, and native art status as plain text you can select and copy (Ctrl+C) into a bug report. Same as /arincontroller diag copy; /arincontroller diag prints it to chat.",
    })

    -- ------------------------------------------------------------------
    -- Canvas subcategory: profiles + paddle inputs. Dynamic addon text lives
    -- here, never in the vertical Settings list. Canvas layouts are skipped by
    -- the Options search, so profile names and key labels cannot taint it.
    -- ------------------------------------------------------------------
    local canvas = CreateFrame("Frame")
    canvas:SetSize(480, 520)

    local function MarkFocusable(frame)
        if type(SmartNavigation_MarkFrameFocusable) == "function" then
            pcall(SmartNavigation_MarkFrameFocusable, frame)
        end
    end

    local function MakeCanvasButton(parent, width, text)
        local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        button:SetSize(width or 180, 22)
        if text then
            button:SetText(text)
        end
        MarkFocusable(button)
        return button
    end

    local canvasTitle = canvas:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    canvasTitle:SetPoint("TOPLEFT", 12, -10)
    canvasTitle:SetText("Profiles")

    local hint = canvas:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", 12, -32)
    hint:SetWidth(440)
    hint:SetJustifyH("LEFT")
    hint:SetText("Click a profile to switch (applied when Settings closes). Click Target to choose the copy target. Paddle changes also apply when Settings closes.")
    hint:SetTextColor(0.7, 0.7, 0.7)

    local PROFILE_ROWS = 8
    local profileRows = {}
    local selectedTargetId

    local function GetSelectedTarget()
        local active = GetActiveProfile()
        local list = GetProfileList()
        if selectedTargetId then
            for _, item in ipairs(list) do
                if item.id == selectedTargetId and (not active or item.id ~= active.id) then
                    return item
                end
            end
        end
        for _, item in ipairs(list) do
            if not active or item.id ~= active.id then
                return item
            end
        end
        return nil
    end

    for rowIndex = 1, PROFILE_ROWS do
        local row = CreateFrame("Frame", nil, canvas)
        row:SetSize(456, 24)
        row:SetPoint("TOPLEFT", 12, -52 - (rowIndex - 1) * 28)

        local switch = MakeCanvasButton(row, 240)
        switch:SetPoint("LEFT", 0, 0)
        switch:SetScript("OnClick", function()
            local active = GetActiveProfile()
            if row.profileId and row.profileId ~= (active and active.id) then
                if SwitchProfile(row.profileId) then
                    Print("Switching to " .. tostring(row.profileName)
                        .. (ns.pendingProfileSwitch and " (applies when Settings closes)." or "."))
                    RefreshProfilesCanvas()
                end
            end
        end)

        local target = MakeCanvasButton(row, 76, "Target")
        target:SetPoint("LEFT", switch, "RIGHT", 8, 0)
        target:SetScript("OnClick", function()
            if row.profileId then
                selectedTargetId = row.profileId
                RefreshProfilesCanvas()
            end
        end)

        local delete = MakeCanvasButton(row, 76, "Delete")
        delete:SetPoint("LEFT", target, "RIGHT", 8, 0)
        delete:SetScript("OnClick", function()
            if row.profileId and DeleteProfile(row.profileId) then
                Print("Deleted profile: " .. tostring(row.profileName))
                if selectedTargetId == row.profileId then
                    selectedTargetId = nil
                end
                RefreshProfilesCanvas()
            else
                Print("Cannot delete the active profile or the last profile.")
            end
        end)

        row.switch = switch
        row.target = target
        row.delete = delete
        profileRows[rowIndex] = row
    end

    local targetLabel = canvas:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    targetLabel:SetPoint("TOPLEFT", 12, -52 - PROFILE_ROWS * 28 - 4)
    targetLabel:SetWidth(440)
    targetLabel:SetJustifyH("LEFT")

    local copyButton = MakeCanvasButton(canvas, 220, "Copy active into target")
    copyButton:SetPoint("TOPLEFT", 12, -52 - PROFILE_ROWS * 28 - 30)
    copyButton:SetScript("OnClick", function()
        local target = GetSelectedTarget()
        if not target then
            Print("No other profile to copy into. Create one first.")
            return
        end
        local ok, newName = CopyProfileInto(target.id)
        if ok then
            Print("Copied the active profile into " .. tostring(newName) .. ".")
        else
            Print("Copy failed. The active profile cannot be its own target.")
        end
        RefreshProfilesCanvas()
    end)

    local paddleTitle = canvas:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    paddleTitle:SetPoint("TOPLEFT", 12, -52 - PROFILE_ROWS * 28 - 68)
    paddleTitle:SetText("Paddle inputs")

    local paddleRows = {}
    for paddleIndex = 1, PADDLE_COUNT do
        local row = CreateFrame("Frame", nil, canvas)
        row:SetSize(456, 26)
        row:SetPoint("TOPLEFT", 12, -52 - PROFILE_ROWS * 28 - 94 - (paddleIndex - 1) * 30)

        local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", 0, 0)
        label:SetWidth(90)
        label:SetJustifyH("LEFT")
        label:SetText("Paddle P" .. paddleIndex)

        local value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        value:SetPoint("LEFT", 96, 0)
        value:SetWidth(150)
        value:SetJustifyH("LEFT")

        local assign = MakeCanvasButton(row, 90, "Assign")
        assign:SetPoint("LEFT", 252, 0)
        assign:SetScript("OnClick", function()
            StartKeyCapture(paddleIndex, false)
        end)

        local clear = MakeCanvasButton(row, 90, "Clear")
        clear:SetPoint("LEFT", assign, "RIGHT", 8, 0)
        clear:SetScript("OnClick", function()
            if SetPaddleKey(paddleIndex, "NONE", true) then
                if ApplyPaddleKeys then
                    ApplyPaddleKeys(true)
                end
                Print("P" .. paddleIndex .. " cleared.")
            end
            RefreshProfilesCanvas()
        end)

        row.value = value
        paddleRows[paddleIndex] = row
    end

    RefreshProfilesCanvas = function()
        local active = GetActiveProfile()
        local activeId = active and active.id
        local pendingId = ns.pendingProfileSwitch
        local list = GetProfileList()

        if selectedTargetId and selectedTargetId == activeId then
            selectedTargetId = nil
        end

        for rowIndex = 1, PROFILE_ROWS do
            local row = profileRows[rowIndex]
            local item = list[rowIndex]
            if item then
                row.profileId = item.id
                row.profileName = item.name
                local marker = ""
                if item.id == activeId then
                    marker = "> "
                elseif item.id == pendingId then
                    marker = "* "
                end
                row.switch:SetText(marker .. item.name)
                row.target:SetText(selectedTargetId == item.id and "Target *" or "Target")
                row:Show()
            else
                row.profileId = nil
                row.profileName = nil
                row:Hide()
            end
        end

        local target = GetSelectedTarget()
        targetLabel:SetText(target and ("Target: " .. target.name) or "Target: none")

        for paddleIndex = 1, PADDLE_COUNT do
            paddleRows[paddleIndex].value:SetText(GetKeyDisplayName(GetPaddleKey(paddleIndex)))
        end
    end

    canvas:SetScript("OnShow", function()
        RefreshProfilesCanvas()
        -- SmartNavigation caches the Settings panel's button groups when the
        -- panel opens. The canvas is only parented into SettingsCanvas now, so
        -- rebuild the groups after the layout finishes; otherwise the
        -- controller cursor cannot reach these buttons.
        C_Timer.After(0, function()
            if not canvas:IsShown() or not SettingsPanel then
                return
            end
            if type(SmartNavigation) == "table" and type(SmartNavigation.HandlePanelOpen) == "function" then
                pcall(SmartNavigation.HandlePanelOpen, SmartNavigation, SettingsPanel)
            end
        end)
    end)

    -- A top-level canvas category, not a child of the main page: the category
    -- list's expand button is not reachable with the controller, and a canvas
    -- category is skipped by the Options search.
    profilesCategory = Panel:CreateCanvasCategory({
        Name = "ArinController Profiles & Paddles",
        Frame = canvas,
    })

    ns.RefreshSettingsKeyRows = function()
        if RefreshProfilesCanvas and canvas:IsShown() then
            RefreshProfilesCanvas()
        end
    end
    ns.OnProfileSwitched = function()
        if RefreshProfilesCanvas and canvas:IsShown() then
            RefreshProfilesCanvas()
        end
    end

    -- Taint diagnostic for Forever's Options-search bug. Open the ArinController
    -- Settings page first, then run /arincontroller diag taint (or diag copy).
    -- The search reads shownPredicates, searchTags, searchIgnoredLayouts and
    -- parentInitializer; those four should read "secure" below. The other
    -- fields are reported because they reveal which addon init code ran while
    -- the page was displayed.
    local function FieldState(tbl, key)
        if type(tbl) ~= "table" then
            return "n/a"
        end
        local exists = rawget(tbl, key) ~= nil
        if type(issecurevariable) ~= "function" then
            return exists and "?" or "n/a"
        end
        local ok, secure = pcall(issecurevariable, tbl, key)
        if not ok then
            return "?"
        end
        if secure == false then
            return "TAINTED"
        end
        return exists and "secure" or "n/a"
    end

    local function InitializerName(initializer)
        local ok, name = pcall(function()
            return initializer.GetName and initializer:GetName()
        end)
        if ok and type(name) == "string" and name ~= "" then
            return name
        end
        return "?"
    end

    ns.GetSettingsTaintLines = function()
        local lines = {}
        if type(issecurevariable) ~= "function" then
            lines[#lines + 1] = "Settings taint: issecurevariable unavailable"
            return lines
        end

        lines[#lines + 1] = "Settings taint (open this page, then rerun; search-read fields must be secure):"
        if SettingsPanel then
            lines[#lines + 1] = "SettingsPanel currentLayout=" .. FieldState(SettingsPanel, "currentLayout")
                .. " settings=" .. FieldState(SettingsPanel, "settings")
                .. " categoryLayouts=" .. FieldState(SettingsPanel, "categoryLayouts")
                .. " modified=" .. FieldState(SettingsPanel, "modified")
            if type(SettingsPanel.GetCategoryList) == "function" then
                local ok, list = pcall(SettingsPanel.GetCategoryList, SettingsPanel)
                if ok and type(list) == "table" then
                    lines[#lines + 1] = "CategoryList allCategories=" .. FieldState(list, "allCategories")
                        .. " currentCategory=" .. FieldState(list, "currentCategory")
                end
            end
            if type(SettingsPanel.GetSettingsList) == "function" then
                local ok, list = pcall(SettingsPanel.GetSettingsList, SettingsPanel)
                if ok and type(list) == "table" then
                    lines[#lines + 1] = "SettingsList Header=" .. FieldState(list, "Header")
                        .. " ScrollBox=" .. FieldState(list, "ScrollBox")
                    if type(list.ScrollBox) == "table" then
                        lines[#lines + 1] = "ScrollBox dataProvider=" .. FieldState(list.ScrollBox, "dataProvider")
                    end
                end
            end
        end

        local layout = ns.settingsLayout
        if type(layout) ~= "table" then
            lines[#lines + 1] = "ArinController layout: missing"
            return lines
        end

        lines[#lines + 1] = "layout initializers=" .. FieldState(layout, "initializers")
        local initializers = layout:GetInitializers()
        for index, initializer in ipairs(initializers) do
            local data = initializer.data
            lines[#lines + 1] = string.format(
                "#%d %s | searchTags=%s shown=%s searchIgnored=%s parent=%s | modify=%s data=%s name=%s buttonText=%s options=%s tooltip=%s initFrame=%s",
                index,
                InitializerName(initializer),
                FieldState(initializer, "searchTags"),
                FieldState(initializer, "shownPredicates"),
                FieldState(initializer, "searchIgnoredLayouts"),
                FieldState(initializer, "parentInitializer"),
                FieldState(initializer, "modifyPredicates"),
                FieldState(initializer, "data"),
                data and FieldState(data, "name") or "n/a",
                data and FieldState(data, "buttonText") or "n/a",
                data and FieldState(data, "options") or "n/a",
                data and FieldState(data, "tooltip") or "n/a",
                FieldState(initializer, "InitFrame")
            )
            local setting = data and data.setting
            if setting then
                lines[#lines] = lines[#lines]
                    .. " varTbl=" .. FieldState(setting, "variableTbl")
                    .. " varKey=" .. (type(setting.variableTbl) == "table" and setting.variableKey
                        and FieldState(setting.variableTbl, setting.variableKey) or "n/a")
            end
            local tags = initializer.searchTags
            if type(tags) == "table" then
                local states = {}
                for tagIndex = 1, #tags do
                    local ok, secure = pcall(issecurevariable, tags, tagIndex)
                    if not ok then
                        ok, secure = pcall(issecurevariable, tags, tostring(tagIndex))
                    end
                    states[#states + 1] = string.format("%s=%s",
                        tostring(tags[tagIndex]), ok and tostring(secure) or "?")
                end
                lines[#lines] = lines[#lines] .. " tags[" .. table.concat(states, ", ") .. "]"
            end
        end
        return lines
    end

    -- Taint snapshot/diff. Capture a baseline before opening the ArinController
    -- page, then diff after opening it; prints only objects/fields that changed
    -- from secure to TAINTED.
    local function TaintObject(states, obj, label)
        if type(obj) ~= "table" or type(issecurevariable) ~= "function" then
            return
        end
        local state = states[obj]
        if not state then
            state = { name = label, fields = {} }
            states[obj] = state
        end
        for key in pairs(obj) do
            if type(key) == "string" then
                local ok, secure = pcall(issecurevariable, obj, key)
                if ok then
                    state.fields[key] = (secure == true)
                end
            end
        end
    end

    local function CollectTaintStates()
        local states = {}
        if type(issecurevariable) ~= "function" or type(SettingsPanel) ~= "table" then
            return states
        end

        TaintObject(states, SettingsPanel, "SettingsPanel")

        if type(SettingsPanel.GetCategoryList) == "function" then
            local ok, list = pcall(SettingsPanel.GetCategoryList, SettingsPanel)
            if ok and type(list) == "table" then
                TaintObject(states, list, "CategoryList")
            end
        end

        if type(SettingsPanel.GetSettingsList) == "function" then
            local ok, list = pcall(SettingsPanel.GetSettingsList, SettingsPanel)
            if ok and type(list) == "table" then
                TaintObject(states, list, "SettingsList")
                local scrollBox = list.ScrollBox
                if type(scrollBox) == "table" then
                    TaintObject(states, scrollBox, "SettingsList.ScrollBox")
                    if type(scrollBox.GetFrames) == "function" then
                        local okFrames, frames = pcall(scrollBox.GetFrames, scrollBox)
                        if okFrames and type(frames) == "table" then
                            for index, frame in ipairs(frames) do
                                local label = "ScrollFrame" .. index
                                local data = frame.data
                                if type(data) ~= "table" and type(frame.GetElementData) == "function" then
                                    local okData, elementData = pcall(frame.GetElementData, frame)
                                    if okData then
                                        data = elementData
                                    end
                                end
                                if type(data) == "table" then
                                    local name = data.name
                                    local setting = data.setting
                                    if type(setting) == "table" and type(setting.GetName) == "function" then
                                        local okName, settingName = pcall(setting.GetName, setting)
                                        if okName and type(settingName) == "string" then
                                            name = settingName
                                        end
                                    end
                                    if type(name) == "string" and name ~= "" then
                                        label = label .. " (" .. name .. ")"
                                    end
                                end
                                TaintObject(states, frame, label)
                            end
                        end
                    end
                    if type(scrollBox.GetDataProvider) == "function" then
                        local okProvider, provider = pcall(scrollBox.GetDataProvider, scrollBox)
                        if okProvider and type(provider) == "table" then
                            TaintObject(states, provider, "ScrollDataProvider")
                        end
                    end
                end
            end
        end

        if type(SettingsPanel.GetAllCategories) == "function" then
            local ok, categories = pcall(SettingsPanel.GetAllCategories, SettingsPanel)
            if ok and type(categories) == "table" then
                for categoryIndex, category in ipairs(categories) do
                    TaintObject(states, category, "Category" .. categoryIndex)
                    if type(SettingsPanel.GetLayout) == "function" then
                        local okLayout, layout = pcall(SettingsPanel.GetLayout, SettingsPanel, category)
                        if okLayout and type(layout) == "table" then
                            TaintObject(states, layout, "Layout" .. categoryIndex)
                            if type(layout.GetInitializers) == "function" then
                                local okInit, initializers = pcall(layout.GetInitializers, layout)
                                if okInit and type(initializers) == "table" then
                                    for initIndex, initializer in ipairs(initializers) do
                                        local label = "Init" .. categoryIndex .. "." .. initIndex
                                        TaintObject(states, initializer, label)
                                        local data = initializer.data
                                        if type(data) == "table" then
                                            TaintObject(states, data, label .. ".data")
                                            local setting = data.setting
                                            if type(setting) == "table" then
                                                TaintObject(states, setting, label .. ".setting")
                                                if type(setting.variableTbl) == "table" then
                                                    TaintObject(states, setting.variableTbl, label .. ".variableTbl")
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        if type(SmartNavigation) == "table" then
            TaintObject(states, SmartNavigation, "SmartNavigation")
        end

        return states
    end

    ns.CaptureTaintBaseline = function()
        if type(issecurevariable) ~= "function" or type(SettingsPanel) ~= "table" then
            Print("Open Options first, then run /arincontroller diag taintsnap.")
            return
        end
        ns.taintSnapshot = CollectTaintStates()
        local count = 0
        for _ in pairs(ns.taintSnapshot) do
            count = count + 1
        end
        Print(string.format("Taint baseline captured (%d objects). Open the ArinController page, then run /arincontroller diag taintdiff.", count))
    end

    ns.PrintTaintDiff = function()
        local previous = ns.taintSnapshot
        if not previous then
            Print("No taint baseline. Run /arincontroller diag taintsnap first.")
            return
        end
        if type(issecurevariable) ~= "function" or type(SettingsPanel) ~= "table" then
            Print("Open Options first, then run /arincontroller diag taintdiff.")
            return
        end
        local current = CollectTaintStates()
        local changes = {}
        for obj, state in pairs(current) do
            local old = previous[obj]
            if old then
                for field, secure in pairs(state.fields) do
                    if old.fields[field] == true and secure == false then
                        changes[#changes + 1] = string.format("%s.%s secure -> TAINTED", state.name, field)
                    end
                end
            end
        end
        table.sort(changes)
        if #changes == 0 then
            Print("Taint scan: no secure -> tainted changes on existing objects.")
        else
            Print(string.format("Taint scan: %d secure -> tainted change(s):", #changes))
            for _, line in ipairs(changes) do
                Print(line)
            end
        end
    end

    -- Runs the panel/profile/paddle work that was queued while the Settings
    -- window was open. Called after Settings hides.
    ns.FlushPendingSettingsWork = function()
        if ns.IsSettingsWindowShown and ns.IsSettingsWindowShown() then
            return
        end
        if ns.pendingProfileSwitch then
            local profileId = ns.pendingProfileSwitch
            ns.pendingProfileSwitch = nil
            if ns.SwitchProfile then
                ns.SwitchProfile(profileId)
            end
        end
        if ns.pendingPaddleKeyApply then
            ns.pendingPaddleKeyApply = nil
            if ns.ApplyPaddleKeys then
                ns.ApplyPaddleKeys(true)
            end
        end
        if ns.pendingUnlockValue ~= nil then
            local unlocked = ns.pendingUnlockValue
            ns.pendingUnlockValue = nil
            if ns.SetUnlocked then
                ns.SetUnlocked(unlocked)
            end
        end
        if ns.pendingPositionReset then
            ns.pendingPositionReset = nil
            if ns.ResetPosition then
                ns.ResetPosition()
            end
        end
        if ns.pendingAppearanceRefresh then
            ns.pendingAppearanceRefresh = false
            if ns.ApplyAppearance then
                ns.ApplyAppearance()
            end
        end
    end

    ns.InstallSettingsHideHook = function()
        if ns.settingsHideHooked then
            return
        end
        if type(SettingsPanel) ~= "table" or type(SettingsPanel.HookScript) ~= "function" then
            return
        end
        ns.settingsHideHooked = true
        SettingsPanel:HookScript("OnHide", function()
            C_Timer.After(0, function()
                if ns.FlushPendingSettingsWork then
                    ns.FlushPendingSettingsWork()
                end
            end)
        end)
    end
    ns.InstallSettingsHideHook()

    ns.settingsCategory = Category
    ns.settingsRegistered = true
end

local function OpenSettings()
    if not ns.settingsRegistered then
        RegisterSettings()
    end

    if ns.settingsCategory and Settings and type(Settings.OpenToCategory) == "function" then
        Settings.OpenToCategory(ns.settingsCategory:GetID())
        if ns.InstallSettingsHideHook then
            ns.InstallSettingsHideHook()
        end
    else
        Print("The native Settings UI is not available yet.")
    end
end

ns.RegisterSettings = RegisterSettings
ns.OpenSettings = OpenSettings
