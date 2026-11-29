-- RanchDevTools v1.3 — Native In-Game UMG Interface (Ranch Simulator Native Style)
-- Matches the game's Esc Menu, Settings & Glossary palette in UE Linear RGB (see shared/ranch_ui_style.md).

local M = {}

local MENU_CLASS_PATH = "/Game/Mods/RanchDevTools/WBP_DevToolsMenu.WBP_DevToolsMenu_C"
local HUD_CLASS_PATH  = "/Game/Mods/RanchDevTools/WBP_DevToolsHUD.WBP_DevToolsHUD_C"

-- Linear RGBA palette sampled from Ranch Simulator native menus
local COL = {
    TRANSPARENT   = { R = 0.0,    G = 0.0,    B = 0.0,    A = 0.0  },
    WHITE         = { R = 1.0,    G = 1.0,    B = 1.0,    A = 1.0  },
    SCRIM_BG      = { R = 0.0,    G = 0.0,    B = 0.0,    A = 0.30 },
    PANEL_BG      = { R = 0.0110, G = 0.0165, B = 0.0245, A = 0.86 }, -- #1C252E translucent
    CARD_BG       = { R = 0.0065, G = 0.0102, B = 0.0158, A = 0.80 }, -- #121921
    HUD_BG        = { R = 0.0110, G = 0.0165, B = 0.0245, A = 0.84 }, -- #1C252E HUD
    BORDER_PANEL  = { R = 0.0409, G = 0.0561, B = 0.0823, A = 0.90 }, -- #394351 Esc menu trim
    BORDER_CARD   = { R = 0.0280, G = 0.0360, B = 0.0520, A = 0.70 },
    GOLD          = { R = 0.6939, G = 0.6308, B = 0.3185, A = 1.0  }, -- #D9D099 signature accent
    TEXT_BRIGHT   = { R = 0.88,   G = 0.91,   B = 0.95,   A = 1.0  }, -- #F0F4F8
    TEXT_MAIN     = { R = 0.61,   G = 0.66,   B = 0.74,   A = 1.0  }, -- #CDD5E0
    TEXT_SECTION  = { R = 0.47,   G = 0.53,   B = 0.63,   A = 1.0  }, -- #B6C1D1
    TEXT_MUTED    = { R = 0.27,   G = 0.32,   B = 0.41,   A = 1.0  }, -- #8E9AAB
    TEXT_DANGER   = { R = 0.81,   G = 0.48,   B = 0.49,   A = 1.0  }, -- #E8B8BA
    INPUT_BG      = { R = 0.0045, G = 0.0070, B = 0.0115, A = 0.94 }, -- Deep input box
    CYAN          = { R = 0.045,  G = 0.72,   B = 0.88,   A = 0.95 }, -- Area 3D overlay cyan
    CYAN_BG       = { R = 0.006,  G = 0.032,  B = 0.044,  A = 0.88 },
    GOLD_BG       = { R = 0.035,  G = 0.028,  B = 0.008,  A = 0.90 },
}

-- Semantic button & row styles (no neon traffic-light fills)
local VARIANTS = {
    default = {
        fillN   = { R = 0.0095, G = 0.0135, B = 0.0205, A = 0.90 },
        fillH   = { R = 0.0180, G = 0.0250, B = 0.0380, A = 0.95 },
        fillP   = { R = 0.0065, G = 0.0095, B = 0.0145, A = 0.95 },
        borderN = { R = 0.0610, G = 0.0760, B = 0.1190, A = 0.85 },
        borderH = COL.GOLD,
        borderP = COL.GOLD,
        borderW = 1.0,
        radius  = 3.0,
        text    = COL.TEXT_MAIN,
    },
    outline = {
        fillN   = { R = 0.0130, G = 0.0180, B = 0.0270, A = 0.92 },
        fillH   = { R = 0.0240, G = 0.0320, B = 0.0480, A = 0.96 },
        fillP   = { R = 0.0080, G = 0.0110, B = 0.0170, A = 0.96 },
        borderN = { R = 0.2120, G = 0.2380, B = 0.2790, A = 0.92 }, -- #7F8690 Apply button trim
        borderH = COL.GOLD,
        borderP = COL.GOLD,
        borderW = 1.2,
        radius  = 3.0,
        text    = COL.TEXT_BRIGHT,
    },
    active = {
        fillN   = { R = 0.0190, G = 0.0200, B = 0.0140, A = 0.94 },
        fillH   = { R = 0.0290, G = 0.0300, B = 0.0200, A = 0.96 },
        fillP   = { R = 0.0140, G = 0.0150, B = 0.0100, A = 0.96 },
        borderN = COL.GOLD,
        borderH = COL.GOLD,
        borderP = COL.GOLD,
        borderW = 1.4,
        radius  = 3.0,
        text    = COL.GOLD,
    },
    danger = {
        fillN   = { R = 0.0170, G = 0.0100, B = 0.0110, A = 0.92 },
        fillH   = { R = 0.0290, G = 0.0140, B = 0.0160, A = 0.96 },
        fillP   = { R = 0.0120, G = 0.0070, B = 0.0080, A = 0.96 },
        borderN = { R = 0.3600, G = 0.0760, B = 0.0840, A = 0.92 }, -- #A34E52 muted crimson
        borderH = { R = 0.5600, G = 0.1300, B = 0.1400, A = 1.0  },
        borderP = { R = 0.5600, G = 0.1300, B = 0.1400, A = 1.0  },
        borderW = 1.2,
        radius  = 3.0,
        text    = COL.TEXT_DANGER,
    },
    listOdd = {
        fillN   = { R = 0.0170, G = 0.0210, B = 0.0290, A = 0.90 }, -- #232830 Glossary odd row
        fillH   = { R = 0.0250, G = 0.0310, B = 0.0430, A = 0.96 },
        fillP   = { R = 0.0110, G = 0.0140, B = 0.0200, A = 0.96 },
        borderN = { R = 0.0320, G = 0.0380, B = 0.0500, A = 0.65 },
        borderH = COL.GOLD,
        borderP = COL.GOLD,
        borderW = 1.0,
        radius  = 2.0,
        text    = COL.TEXT_MAIN,
    },
    listEven = {
        fillN   = { R = 0.0110, G = 0.0140, B = 0.0200, A = 0.90 }, -- #1B2028 Glossary even row
        fillH   = { R = 0.0220, G = 0.0280, B = 0.0390, A = 0.96 },
        fillP   = { R = 0.0085, G = 0.0110, B = 0.0160, A = 0.96 },
        borderN = { R = 0.0320, G = 0.0380, B = 0.0500, A = 0.65 },
        borderH = COL.GOLD,
        borderP = COL.GOLD,
        borderW = 1.0,
        radius  = 2.0,
        text    = COL.TEXT_MAIN,
    },
    tabActive = {
        fillN   = { R = 0.0130, G = 0.0190, B = 0.0280, A = 0.92 }, -- #1C232B Settings active tab
        fillH   = { R = 0.0170, G = 0.0240, B = 0.0350, A = 0.95 },
        fillP   = { R = 0.0100, G = 0.0140, B = 0.0220, A = 0.95 },
        borderN = COL.TRANSPARENT,
        borderH = COL.TRANSPARENT,
        borderP = COL.TRANSPARENT,
        borderW = 0.0,
        radius  = 2.0,
        text    = COL.TEXT_BRIGHT,
    },
    tabInactive = {
        fillN   = { R = 0.0120, G = 0.0160, B = 0.0240, A = 0.0  },
        fillH   = { R = 0.0120, G = 0.0170, B = 0.0260, A = 0.72 },
        fillP   = { R = 0.0090, G = 0.0120, B = 0.0190, A = 0.85 },
        borderN = COL.TRANSPARENT,
        borderH = COL.TRANSPARENT,
        borderP = COL.TRANSPARENT,
        borderW = 0.0,
        radius  = 2.0,
        text    = COL.TEXT_MUTED,
    },
}

local function slateColor(c)
    return { SpecifiedColor = c, ColorUseRule = 0 }
end

local function makeMargin(l, t, r, b)
    -- UE 5.7 FMargin reflection uses lowercase `bottom`
    return { Left = l or 0, Top = t or 0, Right = r or 0, bottom = b or 0 }
end

local function loadClassBlocking(classPath)
    local cls = StaticFindObject(classPath)
    if cls and cls:IsValid() then return cls end
    local ok, loaded = pcall(function()
        local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if not ksl or not ksl:IsValid() then return nil end
        local sp = ksl:MakeSoftClassPath(classPath)
        local sr = ksl:Conv_SoftClassPathToSoftClassRef(sp)
        return ksl:LoadClassAsset_Blocking(sr)
    end)
    if ok and loaded and loaded:IsValid() then return loaded end
    return nil
end

-- Cached engine UClasses
local C = nil
local function ensureClasses()
    if C then return C end
    C = {
        CanvasPanel    = StaticFindObject("/Script/UMG.CanvasPanel"),
        VerticalBox    = StaticFindObject("/Script/UMG.VerticalBox"),
        HorizontalBox  = StaticFindObject("/Script/UMG.HorizontalBox"),
        Border         = StaticFindObject("/Script/UMG.Border"),
        BackgroundBlur = StaticFindObject("/Script/UMG.BackgroundBlur"),
        Button         = StaticFindObject("/Script/UMG.Button"),
        TextBlock            = StaticFindObject("/Script/UMG.TextBlock"),
        EditableText         = StaticFindObject("/Script/UMG.EditableTextBox"),
        MultiLineEditableText= StaticFindObject("/Script/UMG.MultiLineEditableTextBox"),
        SizeBox              = StaticFindObject("/Script/UMG.SizeBox"),
        Spacer               = StaticFindObject("/Script/UMG.Spacer"),
        UserWidget           = StaticFindObject("/Script/UMG.UserWidget"),
        WBL                  = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"),
        WLL                  = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary"),
    }
    return C
end

-- Module state
local menuWidget = nil
local hudWidget = nil
local overlayWidget = nil
local ownedWorldAddr = nil
local ownedPcAddr = nil
local menuOpen = false
local activeTab = 1

local buttons = {} -- { btn, labelTxt, onClick, getVariant, getText, compact, isTab, lastVariant, wasPressed, lastClick }
local tabEntries = {}
local tabPanels = {}

local toastTxt = nil
local hudLine1Txt = nil
local hudLine2Txt = nil
local inspectorTxt = nil

-- Spawner UI state
local spawnerSearchBox = nil
local spawnerPageTxt = nil
local spawnerRowEntries = {} -- [1..10] -> catalog entry or nil
local spawnerRowButtons = {} -- [1..10] -> { btn, txt }
local spawnerSearchText = ""
local spawnerCategory = "All"
local spawnerQty = 1
local modSpawnQty = 1
local spawnerPage = 1
local filteredCatalog = {}
local fullCatalog = {}

-- Tickets UI & 3D Overlay state
local ticketSummaryTxt = nil
local ticketCommentBox = nil
local ticketCommentText = ""
local ticketSubTab = "new" -- "new" or "list"
local ticketNewCol = nil
local ticketListCol = nil
local ticketFilter = "all"
local ticketPage = 1
local ticketSelectedId = nil
local ticketRowEntries = {} -- [1..6] -> { idx, ticket }
local ticketRowButtons = {} -- [1..6] -> { btn, txt }
local ticketPageTxt = nil
local ticketDetailTxt = nil
local MAX_OVERLAY_LINES = 64
local MAX_OVERLAY_MARKERS = 16
local overlayLineSlots = {}   -- { border, slot, lastKind }
local overlayMarkerSlots = {} -- { border, txt, slot, lastKind }

local handlers = nil

local function makeWidget(cls, tree)
    return StaticConstructObject(cls, tree)
end

local function makeText(tree, str, fontSize, color, wrap)
    local cls = ensureClasses()
    local txt = makeWidget(cls.TextBlock, tree)
    txt:SetText(FText(str or ""))
    pcall(function()
        local f = txt.Font
        f.Size = fontSize or 14
        txt:SetFont(f)
    end)
    pcall(function()
        txt:SetColorAndOpacity(slateColor(color or COL.TEXT_MAIN))
    end)
    if wrap then
        pcall(function() txt:SetAutoWrapText(true) end)
    end
    return txt
end

local function styleMultiLineInput(box)
    if not box or not box:IsValid() then return end
    pcall(function() box.AutoWrapText = true end)
    pcall(function()
        local st = box.WidgetStyle
        local imgs = {
            { key = "BackgroundImageNormal",   border = COL.BORDER_CARD, bw = 1.0 },
            { key = "BackgroundImageHovered",  border = COL.GOLD,        bw = 1.2 },
            { key = "BackgroundImageFocused",  border = COL.GOLD,        bw = 1.4 },
            { key = "BackgroundImageReadOnly", border = COL.BORDER_CARD, bw = 1.0 },
        }
        for _, s in ipairs(imgs) do
            local br = st[s.key]
            br.DrawAs = 4
            pcall(function() br.ResourceObject = nil end)
            br.TintColor = slateColor(COL.INPUT_BG)
            br.OutlineSettings.CornerRadii = { X = 4.0, Y = 4.0, Z = 4.0, W = 4.0 }
            br.OutlineSettings.RoundingType = 0
            br.OutlineSettings.Width = s.bw
            br.OutlineSettings.Color = slateColor(s.border)
            br.OutlineSettings.bUseBrushTransparency = false
        end
        st.Padding = makeMargin(10, 8, 10, 8)
        st.TextStyle.Font.Size = 13
        st.TextStyle.ColorAndOpacity = slateColor(COL.TEXT_BRIGHT)
        st.ForegroundColor = slateColor(COL.TEXT_BRIGHT)
        st.FocusedForegroundColor = slateColor(COL.TEXT_BRIGHT)
        st.BackgroundColor = slateColor(COL.WHITE)
        box.WidgetStyle = st
        pcall(function() box:SetTextStyle(st.TextStyle) end)
        pcall(function() box:SetForegroundColor(COL.TEXT_BRIGHT) end)
    end)
end

local function applyRoundedBorder(border, fillCol, borderCol, radius, borderWidth, padL, padT, padR, padB)
    pcall(function()
        local br = border.Background
        br.DrawAs = 4 -- ESlateBrushDrawType::RoundedBox
        pcall(function() br.ResourceObject = nil end)
        br.TintColor = slateColor(fillCol)
        br.OutlineSettings.CornerRadii = { X = radius, Y = radius, Z = radius, W = radius }
        br.OutlineSettings.RoundingType = 0 -- FixedRadius
        br.OutlineSettings.Width = borderWidth or 1.0
        br.OutlineSettings.Color = slateColor(borderCol)
        br.OutlineSettings.bUseBrushTransparency = false
        border:SetBrush(br)
        border:SetBrushColor(COL.WHITE)
        border:SetPadding(makeMargin(padL, padT, padR, padB))
    end)
end

local function wrapWithBlur(tree, child, strength, radius)
    local cls = ensureClasses()
    if not cls.BackgroundBlur or not cls.BackgroundBlur:IsValid() then
        return child
    end
    local blur = makeWidget(cls.BackgroundBlur, tree)
    if not blur or not blur:IsValid() then
        return child
    end
    pcall(function()
        blur:SetBlurStrength(strength or 8.0)
        blur:SetApplyAlphaToBlur(true)
        blur:SetCornerRadius({ X = radius, Y = radius, Z = radius, W = radius })
        blur:SetHorizontalAlignment(0)
        blur:SetVerticalAlignment(0)
        blur:SetPadding(makeMargin(0, 0, 0, 0))
    end)
    local bSlot = blur:AddChild(child)
    if bSlot and bSlot:IsValid() then
        pcall(function()
            bSlot:SetHorizontalAlignment(0)
            bSlot:SetVerticalAlignment(0)
            bSlot:SetPadding(makeMargin(0, 0, 0, 0))
        end)
    end
    return blur
end

local function makeCard(tree, pad)
    local cls = ensureClasses()
    local border = makeWidget(cls.Border, tree)
    local p = pad or 12
    applyRoundedBorder(border, COL.CARD_BG, COL.BORDER_CARD, 4.0, 1.0, p, p, p, p)
    return border
end

local function applyButtonVariant(entry, variantName)
    local vName = variantName or "default"
    if entry.lastVariant == vName then return end
    entry.lastVariant = vName

    local v = VARIANTS[vName] or VARIANTS.default
    local btn = entry.btn
    pcall(function()
        btn:SetBackgroundColor(COL.WHITE)
        local st = btn.WidgetStyle
        local hoverW = (v.borderW > 0) and math.max(v.borderW, 1.2) or 0.0
        local states = {
            { key = "Normal",  fill = v.fillN, border = v.borderN, bw = v.borderW },
            { key = "Hovered", fill = v.fillH, border = v.borderH, bw = hoverW },
            { key = "Pressed", fill = v.fillP, border = v.borderP, bw = hoverW },
        }
        for _, s in ipairs(states) do
            local br = st[s.key]
            br.DrawAs = 4 -- RoundedBox
            pcall(function() br.ResourceObject = nil end)
            br.TintColor = slateColor(s.fill)
            br.OutlineSettings.CornerRadii = { X = v.radius, Y = v.radius, Z = v.radius, W = v.radius }
            br.OutlineSettings.RoundingType = 0 -- FixedRadius
            br.OutlineSettings.Width = s.bw
            br.OutlineSettings.Color = slateColor(s.border)
            br.OutlineSettings.bUseBrushTransparency = false
        end
        if entry.isTab then
            st.NormalPadding  = makeMargin(0, 8, 10, 8)
            st.PressedPadding = makeMargin(0, 9, 10, 7)
        elseif entry.compact then
            st.NormalPadding  = makeMargin(10, 5, 10, 5)
            st.PressedPadding = makeMargin(10, 6, 10, 4)
        else
            st.NormalPadding  = makeMargin(12, 8, 12, 8)
            st.PressedPadding = makeMargin(12, 9, 12, 7)
        end
        btn:SetStyle(st)
    end)

    if entry.labelTxt and entry.labelTxt:IsValid() then
        pcall(function() entry.labelTxt:SetColorAndOpacity(slateColor(v.text)) end)
    end
end

local function makeButton(tree, label, fontSize, onClick, getVariant, getText, compact)
    local cls = ensureClasses()
    local btn = makeWidget(cls.Button, tree)

    local initVar = (type(getVariant) == "function" and getVariant()) or (type(getVariant) == "string" and getVariant) or "default"
    local initV = VARIANTS[initVar] or VARIANTS.default

    local txt = makeText(tree, getText and getText() or label, fontSize or 13, initV.text, false)
    pcall(function() txt:SetJustification(1) end) -- Center
    local bSlot = btn:AddChild(txt)
    if bSlot and bSlot:IsValid() then
        pcall(function()
            bSlot:SetHorizontalAlignment(0) -- Fill
            bSlot:SetVerticalAlignment(2)   -- Center
        end)
    end

    local entry = {
        btn = btn,
        labelTxt = txt,
        onClick = onClick,
        getVariant = (type(getVariant) == "function") and getVariant or nil,
        getText = getText,
        compact = compact == true,
        isTab = false,
        lastVariant = nil,
        wasPressed = false,
        lastClick = 0,
    }
    applyButtonVariant(entry, initVar)
    buttons[#buttons + 1] = entry
    return btn, txt, entry
end

local function addVChild(vbox, child, padBottom, fillWeight)
    local slot = vbox:AddChildToVerticalBox(child)
    if slot and slot:IsValid() then
        pcall(function()
            slot:SetPadding(makeMargin(0, 0, 0, padBottom or 8))
            slot:SetHorizontalAlignment(0) -- Fill
            if fillWeight and fillWeight > 0 then
                slot:SetSize({ Value = fillWeight, SizeRule = 1 }) -- Fill
            else
                slot:SetSize({ Value = 1.0, SizeRule = 0 }) -- Auto
            end
        end)
    end
    return slot
end

local function addHChild(hbox, child, padRight, fillWeight, vAlign)
    local slot = hbox:AddChildToHorizontalBox(child)
    if slot and slot:IsValid() then
        pcall(function()
            slot:SetPadding(makeMargin(0, 0, padRight or 8, 0))
            slot:SetVerticalAlignment(vAlign ~= nil and vAlign or 0) -- Fill by default
            if fillWeight and fillWeight > 0 then
                slot:SetSize({ Value = fillWeight, SizeRule = 1 }) -- Fill
            else
                slot:SetSize({ Value = 1.0, SizeRule = 0 }) -- Auto
            end
        end)
    end
    return slot
end

local function makeRow(tree)
    local cls = ensureClasses()
    return makeWidget(cls.HorizontalBox, tree)
end

local function makeCol(tree)
    local cls = ensureClasses()
    return makeWidget(cls.VerticalBox, tree)
end

local function makeDividerLine(tree, parentVBox, col, thickness, padBottom)
    local cls = ensureClasses()
    local line = makeWidget(cls.Border, tree)
    pcall(function() line:SetBrushColor(col or COL.BORDER_PANEL) end)
    if cls.SizeBox and cls.SizeBox:IsValid() then
        local sb = makeWidget(cls.SizeBox, tree)
        pcall(function() sb:SetHeightOverride(thickness or 1.0) end)
        sb:AddChild(line)
        addVChild(parentVBox, sb, padBottom or 10, 0)
    else
        addVChild(parentVBox, line, padBottom or 10, 0)
    end
end

local function makeSection(tree, parentVBox, title, compact)
    local card = makeCard(tree, compact and 8 or 12)
    local col = makeCol(tree)
    card:AddChild(col)
    local hdr = makeText(tree, title, compact and 13 or 14, COL.TEXT_SECTION, false)
    addVChild(col, hdr, compact and 4 or 6, 0)
    makeDividerLine(tree, col, COL.BORDER_CARD, 1.0, compact and 6 or 10)
    addVChild(parentVBox, card, compact and 8 or 12, 0)
    return col
end

local function makeToggleRow(tree, parentVBox, labelA, onA, varA, txtA, labelB, onB, varB, txtB, compact)
    local row = makeRow(tree)
    local fSize = compact and 12 or 13
    local isCompact = (compact == true)
    local b1 = makeButton(tree, labelA, fSize, onA, varA, txtA, isCompact)
    addHChild(row, b1, labelB and 8 or 0, 1.0)
    if labelB then
        local b2 = makeButton(tree, labelB, fSize, onB, varB, txtB, isCompact)
        addHChild(row, b2, 0, 1.0)
    end
    addVChild(parentVBox, row, compact and 5 or 8, 0)
end

local function selectTab(idx)
    activeTab = idx
    if activeTab == 8 and handlers and handlers.ticketReload then
        pcall(handlers.ticketReload)
    end
    M.refreshVisuals()
end

local function makeTabButton(tree, label, idx)
    local cls = ensureClasses()
    local btn = makeWidget(cls.Button, tree)

    local row = makeRow(tree)
    local bSlot = btn:AddChild(row)
    if bSlot and bSlot:IsValid() then
        pcall(function()
            bSlot:SetHorizontalAlignment(0) -- Fill
            bSlot:SetVerticalAlignment(0)   -- Fill
        end)
    end

    local bar = makeWidget(cls.Border, tree)
    pcall(function() bar:SetBrushColor(idx == activeTab and COL.GOLD or COL.TRANSPARENT) end)
    if cls.SizeBox and cls.SizeBox:IsValid() then
        local barSize = makeWidget(cls.SizeBox, tree)
        pcall(function() barSize:SetWidthOverride(3.5) end)
        barSize:AddChild(bar)
        addHChild(row, barSize, 10, 0, 0)
    else
        addHChild(row, bar, 10, 0, 0)
    end

    local txt = makeText(tree, label, 14, idx == activeTab and COL.TEXT_BRIGHT or COL.TEXT_MUTED, false)
    pcall(function() txt:SetJustification(0) end) -- Left
    addHChild(row, txt, 0, 1.0, 2)

    local entry = {
        btn = btn,
        labelTxt = txt,
        onClick = function() selectTab(idx) end,
        getVariant = function() return (activeTab == idx) and "tabActive" or "tabInactive" end,
        getText = nil,
        compact = false,
        isTab = true,
        lastVariant = nil,
        wasPressed = false,
        lastClick = 0,
    }
    applyButtonVariant(entry, (activeTab == idx) and "tabActive" or "tabInactive")
    buttons[#buttons + 1] = entry
    tabEntries[idx] = { bar = bar, txt = txt }
    return btn
end

-- Spawner filtering & pagination
local function rebuildFilteredCatalog()
    filteredCatalog = {}
    local q = string.lower(spawnerSearchText or "")
    for i = 1, #fullCatalog do
        local item = fullCatalog[i]
        local catOk = (spawnerCategory == "All") or (item.category == spawnerCategory)
        if catOk then
            if q == "" or string.find(string.lower(item.name), q, 1, true) then
                filteredCatalog[#filteredCatalog + 1] = item
            end
        end
    end
    local totalPages = math.max(1, math.ceil(#filteredCatalog / 10))
    if spawnerPage > totalPages then spawnerPage = totalPages end
    if spawnerPage < 1 then spawnerPage = 1 end

    local startIdx = (spawnerPage - 1) * 10
    for r = 1, 10 do
        local item = filteredCatalog[startIdx + r]
        spawnerRowEntries[r] = item
        local rb = spawnerRowButtons[r]
        if rb then
            if item then
                rb.btn:SetVisibility(0)
                rb.txt:SetText(FText(string.format("[%s]  %s", item.category, item.name)))
            else
                rb.btn:SetVisibility(1)
            end
        end
    end
    if spawnerPageTxt and spawnerPageTxt:IsValid() then
        spawnerPageTxt:SetText(FText(string.format("Стр. %d / %d  (%d шт.)", spawnerPage, totalPages, #filteredCatalog)))
    end
end

local TICKET_STATUS_RU = {
    open     = "Открыт",
    review   = "На проверку",
    resolved = "На проверку",
    rework   = "Доработка",
    verified = "Принят",
}

local function utf8Truncate(str, maxChars)
    str = tostring(str or "")
    local len = #str
    if len == 0 then return "" end
    local cutChars = math.max(1, maxChars - 3)
    local i = 1
    local chars = 0
    local cutByte = len
    while i <= len do
        local b = str:byte(i)
        local seqLen = 1
        if b < 0x80 then seqLen = 1
        elseif b < 0xE0 then seqLen = 2
        elseif b < 0xF0 then seqLen = 3
        else seqLen = 4 end
        if i + seqLen - 1 > len then
            return str:sub(1, i - 1)
        end
        chars = chars + 1
        if chars == cutChars then
            cutByte = i + seqLen - 1
        end
        if chars > maxChars then
            return str:sub(1, cutByte) .. "..."
        end
        i = i + seqLen
    end
    return str
end

local function rebuildTicketList()
    if not handlers or not handlers.getTicketList then return end
    local items = handlers.getTicketList(ticketFilter) or {}
    local totalPages = math.max(1, math.ceil(#items / 6))
    if ticketPage > totalPages then ticketPage = totalPages end
    if ticketPage < 1 then ticketPage = 1 end

    local selFound = false
    if ticketSelectedId then
        for i = 1, #items do
            if items[i].ticket and items[i].ticket.id == ticketSelectedId then
                selFound = true
                break
            end
        end
    end
    if not selFound then
        ticketSelectedId = (#items > 0 and items[1].ticket) and items[1].ticket.id or nil
    end

    local startIdx = (ticketPage - 1) * 6
    for r = 1, 6 do
        local item = items[startIdx + r]
        ticketRowEntries[r] = item
        local rb = ticketRowButtons[r]
        if rb and rb.btn and rb.btn:IsValid() then
            if item and item.ticket then
                local tk = item.ticket
                local stRu = TICKET_STATUS_RU[tk.status or "open"] or tostring(tk.status or "?")
                local cmt = tostring(tk.comment or ""):gsub("[\r\n]+", " ")
                if cmt == "" then
                    local area = tk.area or {}
                    cmt = string.format("%s (%d об.)", tostring(area.mode or "none"), #(tk.objects or {}))
                end
                cmt = utf8Truncate(cmt, 34)
                pcall(function()
                    rb.btn:SetVisibility(0)
                    rb.txt:SetText(FText(string.format("#%d [%s] %s", item.idx, stRu, cmt)))
                end)
            else
                pcall(function() rb.btn:SetVisibility(1) end)
            end
        end
    end

    if ticketPageTxt and ticketPageTxt:IsValid() then
        pcall(function()
            ticketPageTxt:SetText(FText(string.format("Стр. %d / %d (%d шт.)", ticketPage, totalPages, #items)))
        end)
    end
    if ticketDetailTxt and ticketDetailTxt:IsValid() and handlers.getTicketDetail then
        local det = ticketSelectedId and handlers.getTicketDetail(ticketSelectedId) or "Тикетов по фильтру нет."
        pcall(function() ticketDetailTxt:SetText(FText(det)) end)
    end
end

function M.refreshVisuals()
    if not menuWidget or not menuWidget:IsValid() then return end
    for i = 1, #tabPanels do
        local p = tabPanels[i]
        if p and p:IsValid() then
            p:SetVisibility(i == activeTab and 0 or 1)
        end
    end
    if activeTab == 8 then
        if ticketNewCol and ticketNewCol:IsValid() then
            ticketNewCol:SetVisibility(ticketSubTab == "new" and 0 or 1)
        end
        if ticketListCol and ticketListCol:IsValid() then
            ticketListCol:SetVisibility(ticketSubTab == "list" and 0 or 1)
        end
        if ticketSubTab == "new" and ticketSummaryTxt and ticketSummaryTxt:IsValid() and handlers and handlers.getTicketSummary then
            pcall(function() ticketSummaryTxt:SetText(FText(handlers.getTicketSummary())) end)
        elseif ticketSubTab == "list" then
            rebuildTicketList()
        end
    end
    for idx, te in pairs(tabEntries) do
        local isActive = (idx == activeTab)
        if te.bar and te.bar:IsValid() then
            pcall(function() te.bar:SetBrushColor(isActive and COL.GOLD or COL.TRANSPARENT) end)
        end
    end
    for i = 1, #buttons do
        local e = buttons[i]
        if e.btn and e.btn:IsValid() then
            if e.getVariant then
                applyButtonVariant(e, e.getVariant())
            end
            if e.getText and e.labelTxt and e.labelTxt:IsValid() then
                pcall(function() e.labelTxt:SetText(FText(e.getText())) end)
            end
        end
    end
end

local function buildMenuTree(widget)
    local cls = ensureClasses()
    local tree = widget.WidgetTree
    if not tree or not tree:IsValid() then return false end

    local root = tree.RootWidget
    local rootCanvas = nil
    if root and root:IsValid() and root:IsA(cls.CanvasPanel) then
        rootCanvas = root
    else
        rootCanvas = makeWidget(cls.CanvasPanel, tree)
        tree.RootWidget = rootCanvas
    end

    -- Subtle fullscreen dark scrim (never intercepts clicks)
    local scrim = makeWidget(cls.Border, tree)
    pcall(function()
        scrim:SetBrushColor(COL.SCRIM_BG)
        scrim:SetVisibility(3) -- HitTestInvisible
    end)
    local scrimSlot = rootCanvas:AddChildToCanvas(scrim)
    if scrimSlot and scrimSlot:IsValid() then
        pcall(function()
            scrimSlot:SetAnchors({ Minimum = { X = 0.0, Y = 0.0 }, Maximum = { X = 1.0, Y = 1.0 } })
            scrimSlot:SetOffsets(makeMargin(0, 0, 0, 0))
            scrimSlot:SetZOrder(0)
        end)
    end

    -- Centered 940x640 Native Translucent Container with BackgroundBlur
    local mainPanel = makeWidget(cls.Border, tree)
    applyRoundedBorder(mainPanel, COL.PANEL_BG, COL.BORDER_PANEL, 6.0, 1.5, 18, 16, 18, 16)
    local menuContainer = wrapWithBlur(tree, mainPanel, 9.0, 6.0)

    local panelSlot = rootCanvas:AddChildToCanvas(menuContainer)
    if panelSlot and panelSlot:IsValid() then
        pcall(function()
            panelSlot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } })
            panelSlot:SetAlignment({ X = 0.5, Y = 0.5 })
            panelSlot:SetSize({ X = 940, Y = 720 })
            panelSlot:SetPosition({ X = 0, Y = 0 })
            panelSlot:SetZOrder(1)
        end)
    end

    local rootVBox = makeCol(tree)
    mainPanel:AddChild(rootVBox)

    -- 1. Header Bar
    local hdrRow = makeRow(tree)
    local titleTxt = makeText(tree, "RANCH DEV TOOLS  v1.3", 19, COL.TEXT_BRIGHT, false)
    addHChild(hdrRow, titleTxt, 12, 1.0, 2)
    local fixFocusBtn = makeButton(tree, "Сброс ввода", 12, function()
        if handlers.forceRestoreInput then handlers.forceRestoreInput() end
    end, "outline")
    addHChild(hdrRow, fixFocusBtn, 8, 0)
    local closeBtn = makeButton(tree, "Закрыть (F1)", 13, function()
        if handlers.onToggleMenu then handlers.onToggleMenu() end
    end, "danger")
    addHChild(hdrRow, closeBtn, 0, 0)
    addVChild(rootVBox, hdrRow, 10, 0)

    -- Signature Esc-menu #394351 horizontal divider line
    makeDividerLine(tree, rootVBox, COL.BORDER_PANEL, 1.5, 12)

    -- 2. Body: Settings-Style Sidebar (left) + Content (right)
    local bodyRow = makeRow(tree)
    local sideCard = makeCard(tree, 8)
    local sideCol = makeCol(tree)
    sideCard:AddChild(sideCol)
    if cls.SizeBox and cls.SizeBox:IsValid() then
        local sideSize = makeWidget(cls.SizeBox, tree)
        pcall(function() sideSize:SetWidthOverride(190.0) end)
        sideSize:AddChild(sideCard)
        addHChild(bodyRow, sideSize, 12, 0)
    else
        addHChild(bodyRow, sideCard, 12, 0)
    end

    local tabNames = {
        "1. Стройка",
        "2. Ластик",
        "3. Спавнер",
        "4. Мир и Время",
        "5. Игрок",
        "6. Инспектор",
        "7. Моды",
        "8. Тикеты",
    }
    tabEntries = {}
    for idx, tName in ipairs(tabNames) do
        local tb = makeTabButton(tree, tName, idx)
        addVChild(sideCol, tb, (idx < #tabNames) and 4 or 0, 0)
    end

    local contentCard = makeCard(tree, 14)
    local contentStack = makeCol(tree)
    contentCard:AddChild(contentStack)
    addHChild(bodyRow, contentCard, 0, 1.0)
    addVChild(rootVBox, bodyRow, 10, 1.0)

    tabPanels = {}
    local function createTabPanel(idx)
        local p = makeCol(tree)
        addVChild(contentStack, p, 0, 1.0)
        p:SetVisibility(idx == activeTab and 0 or 1)
        tabPanels[idx] = p
        return p
    end

    -- TAB 1: Building
    do
        local p = createTabPanel(1)
        local s1 = makeSection(tree, p, "Режимы строительства")
        makeToggleRow(tree, s1,
            "Бесплатная стройка",
            function() handlers.toggleFreeBuild() end,
            function() return handlers.getState().freeBuild and "active" or "default" end,
            function() return "Бесплатная стройка: " .. (handlers.getState().freeBuild and "ВКЛ" or "ВЫКЛ") end,
            "Авто-достройка чертежей",
            function() handlers.toggleAutoBuild() end,
            function() return handlers.getState().autoBuild and "active" or "default" end,
            function() return "Авто-достройка: " .. (handlers.getState().autoBuild and "ВКЛ" or "ВЫКЛ") end
        )
        local s2 = makeSection(tree, p, "Быстрые действия с чертежами")
        makeToggleRow(tree, s2,
            "Достроить под прицелом (F3)",
            function() handlers.instantBuildCrosshair() end,
            "outline",
            nil,
            "Достроить все вокруг (50 м)",
            function() handlers.instantBuildAll() end,
            "outline",
            nil
        )
        local note = makeText(tree, "Подсказка: Бесплатная стройка отключает трату досок/ресурсов в режиме строительства.\nАвто-достройка завершает новые чертежи (сараи, теплицы и т.п.) сразу при установке.", 12, COL.TEXT_MUTED, true)
        addVChild(p, note, 4, 0)
    end

    -- TAB 2: Eraser
    do
        local p = createTabPanel(2)
        local s1 = makeSection(tree, p, "Ластик объектов под прицелом (F2)")
        makeToggleRow(tree, s1,
            "Режим ластика",
            function() handlers.toggleEraser() end,
            function() return handlers.getState().eraserMode and "danger" or "default" end,
            function() return "Режим ластика (F2): " .. (handlers.getState().eraserMode and "АКТИВЕН" or "ВЫКЛ") end
        )
        local s2 = makeSection(tree, p, "Разрешённые категории для удаления")
        makeToggleRow(tree, s2,
            "Постройки",
            function() handlers.toggleEraseFilter("buildings") end,
            function() return handlers.getState().eraseBuildings and "active" or "default" end,
            function() return "Постройки: " .. (handlers.getState().eraseBuildings and "ДА" or "НЕТ") end,
            "Предметы / Брёвна",
            function() handlers.toggleEraseFilter("items") end,
            function() return handlers.getState().eraseItems and "active" or "default" end,
            function() return "Предметы / Брёвна: " .. (handlers.getState().eraseItems and "ДА" or "НЕТ") end
        )
        makeToggleRow(tree, s2,
            "Транспорт",
            function() handlers.toggleEraseFilter("vehicles") end,
            function() return handlers.getState().eraseVehicles and "active" or "default" end,
            function() return "Транспорт: " .. (handlers.getState().eraseVehicles and "ДА" or "НЕТ") end,
            "Животные",
            function() handlers.toggleEraseFilter("animals") end,
            function() return handlers.getState().eraseAnimals and "active" or "default" end,
            function() return "Животные: " .. (handlers.getState().eraseAnimals and "ДА" or "НЕТ") end
        )
        local s3 = makeSection(tree, p, "Действия")
        makeToggleRow(tree, s3,
            "Удалить под прицелом (F2)",
            function() handlers.eraseTarget(true) end,
            "danger",
            nil,
            "Очистить брёвна/мусор (15 м)",
            function() handlers.cleanupLooseItems() end,
            "outline",
            nil
        )
        makeToggleRow(tree, s3,
            "Откатить удаление (Ctrl+Z) [0]",
            function() handlers.undoErase() end,
            function() return (handlers.getUndoCount() > 0) and "outline" or "default" end,
            function() return string.format("Откатить удаление (Ctrl+Z) [%d]", handlers.getUndoCount()) end,
            nil, nil, nil, nil
        )
        local note = makeText(tree, "Защита мира включена всегда: землю, дороги, магазины, небо и игроков удалить нельзя.", 12, COL.TEXT_MUTED, true)
        addVChild(p, note, 4, 0)
    end

    -- TAB 3: Spawner (Glossary-style alternating list)
    do
        local p = createTabPanel(3)
        local topRow = makeRow(tree)
        spawnerSearchBox = makeWidget(cls.EditableText, tree)
        pcall(function()
            spawnerSearchBox:SetHintText(FText("Поиск по названию (например: wood, cow, saw, tractor)..."))
        end)
        addHChild(topRow, spawnerSearchBox, 8, 1.0)

        local qtys = { 1, 5, 10 }
        for idx, q in ipairs(qtys) do
            local qb = makeButton(tree, "x" .. q, 13, function()
                spawnerQty = q
                M.refreshVisuals()
            end, function()
                return (spawnerQty == q) and "active" or "default"
            end, nil, true)
            addHChild(topRow, qb, (idx < #qtys) and 6 or 0, 0)
        end
        addVChild(p, topRow, 8, 0)

        -- Category filter row
        local catRow = makeRow(tree)
        local cats = {
            { id = "All",       label = "Все" },
            { id = "Hardware",  label = "Магазин" },
            { id = "Animals",   label = "Животные" },
            { id = "Materials", label = "Материалы" },
            { id = "Vehicles",  label = "Авто" },
        }
        for idx, cInfo in ipairs(cats) do
            local cb = makeButton(tree, cInfo.label, 12, function()
                spawnerCategory = cInfo.id
                spawnerPage = 1
                rebuildFilteredCatalog()
                M.refreshVisuals()
            end, function()
                return (spawnerCategory == cInfo.id) and "active" or "default"
            end, nil, true)
            addHChild(catRow, cb, (idx < #cats) and 8 or 0, 1.0)
        end
        addVChild(p, catRow, 8, 0)

        -- 10 reusable Glossary-style alternating item rows
        spawnerRowButtons = {}
        for r = 1, 10 do
            local rowIdx = r
            local rowVar = (r % 2 == 1) and "listOdd" or "listEven"
            local rb, rtxt = makeButton(tree, "...", 12, function()
                local item = spawnerRowEntries[rowIdx]
                if item then
                    handlers.spawnItem(item, spawnerQty)
                end
            end, rowVar, nil, true)
            pcall(function() rtxt:SetJustification(0) end) -- Left
            addVChild(p, rb, (r < 10) and 4 or 8, 0)
            spawnerRowButtons[r] = { btn = rb, txt = rtxt }
        end

        -- Pagination row
        local navRow = makeRow(tree)
        local prevB = makeButton(tree, "< Назад", 12, function()
            if spawnerPage > 1 then
                spawnerPage = spawnerPage - 1
                rebuildFilteredCatalog()
            end
        end, "outline", nil, true)
        addHChild(navRow, prevB, 8, 0)

        spawnerPageTxt = makeText(tree, "Стр. 1 / 1", 13, COL.TEXT_MUTED, false)
        pcall(function() spawnerPageTxt:SetJustification(1) end)
        addHChild(navRow, spawnerPageTxt, 8, 1.0, 2)

        local nextB = makeButton(tree, "Вперёд >", 12, function()
            local total = math.max(1, math.ceil(#filteredCatalog / 10))
            if spawnerPage < total then
                spawnerPage = spawnerPage + 1
                rebuildFilteredCatalog()
            end
        end, "outline", nil, true)
        addHChild(navRow, nextB, 0, 0)
        addVChild(p, navRow, 0, 0)

        rebuildFilteredCatalog()
    end

    -- TAB 4: World & Time
    do
        local p = createTabPanel(4)
        local s1 = makeSection(tree, p, "Экономика")
        local r1 = makeRow(tree)
        local amounts = { 1000, 50000, 500000 }
        for idx, amt in ipairs(amounts) do
            local b = makeButton(tree, "+$" .. amt, 13, function()
                handlers.addMoney(amt)
            end, "outline")
            addHChild(r1, b, (idx < #amounts) and 8 or 0, 1.0)
        end
        addVChild(s1, r1, 0, 0)

        local s2 = makeSection(tree, p, "Время суток и дни")
        local r2 = makeRow(tree)
        local times = {
            { lbl = "Утро 07:00",  val = 700.0 },
            { lbl = "День 13:00",  val = 1300.0 },
            { lbl = "Вечер 18:30", val = 1850.0 },
            { lbl = "Ночь 23:00",  val = 2300.0 },
        }
        for _, t in ipairs(times) do
            local b = makeButton(tree, t.lbl, 12, function()
                handlers.setTimeOfDay(t.val)
            end, "default")
            addHChild(r2, b, 6, 1.0)
        end
        local skipB = makeButton(tree, "+1 День", 12, function()
            handlers.skipDay()
        end, "outline")
        addHChild(r2, skipB, 0, 1.0)
        addVChild(s2, r2, 0, 0)

        local s3 = makeSection(tree, p, "Скорость времени (Time Dilation)")
        local r3 = makeRow(tree)
        local timeScales = { 0.2, 1.0, 2.0, 5.0, 10.0 }
        for idx, ts in ipairs(timeScales) do
            local b = makeButton(tree, ts .. "x", 13, function()
                handlers.setTimeScale(ts)
            end, function()
                return (math.abs(handlers.getState().timeScale - ts) < 0.05) and "active" or "default"
            end)
            addHChild(r3, b, (idx < #timeScales) and 8 or 0, 1.0)
        end
        addVChild(s3, r3, 0, 0)

        local s4 = makeSection(tree, p, "Погода")
        local r4 = makeRow(tree)
        local weathers = {
            { lbl = "Ясно",    preset = "Clear_Skies" },
            { lbl = "Облачно", preset = "Cloudy" },
            { lbl = "Дождь",   preset = "Rain" },
            { lbl = "Гроза",   preset = "Rain_Thunderstorm" },
            { lbl = "Снег",    preset = "Snow" },
        }
        for idx, w in ipairs(weathers) do
            local b = makeButton(tree, w.lbl, 12, function()
                handlers.setWeather(w.preset, w.lbl)
            end, "default")
            addHChild(r4, b, (idx < #weathers) and 6 or 0, 1.0)
        end
        addVChild(s4, r4, 0, 0)
    end

    -- TAB 5: Player & Teleports
    do
        local p = createTabPanel(5)
        local s1 = makeSection(tree, p, "Режимы игрока", true)
        makeToggleRow(tree, s1,
            "Полёт / NoClip (F4)",
            function() handlers.toggleFly() end,
            function() return handlers.getState().flyMode and "active" or "default" end,
            function() return "Полёт (F4 | Space↑ Ctrl↓): " .. (handlers.getState().flyMode and "ВКЛ" or "ВЫКЛ") end,
            "Бессмертие (GodMode)",
            function() handlers.toggleGod() end,
            function() return handlers.getState().godMode and "active" or "default" end,
            function() return "Бессмертие: " .. (handlers.getState().godMode and "ВКЛ" or "ВЫКЛ") end,
            true
        )
        makeToggleRow(tree, s1,
            "Беск. патроны",
            function() handlers.toggleInfAmmo() end,
            function() return handlers.getState().infAmmo and "active" or "default" end,
            function() return "Беск. патроны: " .. (handlers.getState().infAmmo and "ВКЛ" or "ВЫКЛ") end,
            "Заправить ближ. авто",
            function() handlers.refuelNearestVehicle() end,
            "outline",
            nil,
            true
        )
        makeToggleRow(tree, s1,
            "Невидимость персонажа",
            function() handlers.toggleInvisible() end,
            function() return handlers.getState().invisible and "active" or "default" end,
            function() return "Невидимость: " .. (handlers.getState().invisible and "ВКЛ" or "ВЫКЛ") end,
            "Скрыть весь UI (F6)",
            function() handlers.toggleHideHud() end,
            function() return handlers.getState().hideHud and "active" or "default" end,
            function() return "Скрыть весь UI (F6): " .. (handlers.getState().hideHud and "ВКЛ" or "ВЫКЛ") end,
            true
        )

        local spdRow = makeRow(tree)
        for _, sp in ipairs({ 1.0, 5.0, 10.0 }) do
            local b = makeButton(tree, "Скорость " .. string.format("%gx", sp), 12, function()
                handlers.setSpeedMult(sp)
            end, function()
                return (math.abs(handlers.getState().speedMult - sp) < 0.05) and "active" or "default"
            end, nil, true)
            addHChild(spdRow, b, 8, 1.0)
        end
        local tpAim = makeButton(tree, "ТП к прицелу", 12, function()
            handlers.teleportToCrosshair()
        end, "outline", nil, true)
        addHChild(spdRow, tpAim, 0, 1.0)
        addVChild(s1, spdRow, 0, 0)

        local s2 = makeSection(tree, p, "Быстрые телепорты (локации)", true)
        local wpRow = makeRow(tree)
        local places = {
            { id = "ranch",    lbl = "Ранчо" },
            { id = "hardware", lbl = "Hardware Store" },
            { id = "animals",  lbl = "Маг. животных" },
            { id = "carshop",  lbl = "Автосалон" },
            { id = "gas",      lbl = "Заправка" },
        }
        for idx, pl in ipairs(places) do
            local b = makeButton(tree, pl.lbl, 11, function()
                handlers.teleportLandmark(pl.id, pl.lbl)
            end, "default", nil, true)
            addHChild(wpRow, b, (idx < #places) and 6 or 0, 1.0)
        end
        addVChild(s2, wpRow, 5, 0)

        local custRow = makeRow(tree)
        for _, slotId in ipairs({ 1, 2 }) do
            local sb = makeButton(tree, "Сохр. Точку " .. slotId, 11, function()
                handlers.saveCustomWaypoint(slotId)
            end, "outline", nil, true)
            addHChild(custRow, sb, 8, 1.0)
            local tb = makeButton(tree, "ТП Точка " .. slotId, 11, function()
                handlers.loadCustomWaypoint(slotId)
            end, "default", nil, true)
            addHChild(custRow, tb, (slotId < 2) and 8 or 0, 1.0)
        end
        addVChild(s2, custRow, 5, 0)

        local autoRow = makeRow(tree)
        local autoPlaces = {
            { id = "scrapyard", lbl = "ТП: Свалка" },
            { id = "quarry",    lbl = "ТП: Карьер" },
            { id = "saltflat",  lbl = "ТП: Отмель" },
            { id = "mine",      lbl = "ТП: Шахта" },
        }
        for idx, ap in ipairs(autoPlaces) do
            local ab = makeButton(tree, ap.lbl, 11, function()
                handlers.teleportAutoLocation(ap.id, ap.lbl)
            end, "outline", nil, true)
            addHChild(autoRow, ab, (idx < #autoPlaces) and 6 or 0, 1.0)
        end
        addVChild(s2, autoRow, 0, 0)

        local s3 = makeSection(tree, p, "Сканер локаций (RanchAutomation)", true)
        local scanRow = makeRow(tree)
        local scanPlaces = {
            { id = "scrapyard", lbl = "Скан: Свалка" },
            { id = "quarry",    lbl = "Скан: Карьер" },
            { id = "saltflat",  lbl = "Скан: Отмель" },
            { id = "mine",      lbl = "Скан: Шахта" },
        }
        for idx, sp in ipairs(scanPlaces) do
            local sb = makeButton(tree, sp.lbl, 11, function()
                if handlers.scanAutoSite then handlers.scanAutoSite(sp.id, sp.lbl) end
            end, "outline", nil, true)
            addHChild(scanRow, sb, (idx < #scanPlaces) and 6 or 0, 1.0)
        end
        addVChild(s3, scanRow, 5, 0)

        local toolsRow = makeRow(tree)
        local catBtn = makeButton(tree, "Снять каталог пропов (1 раз)", 11, function()
            if handlers.scanNativePropCatalog then handlers.scanNativePropCatalog() end
        end, "active", nil, true)
        addHChild(toolsRow, catBtn, 6, 1.0)
        local reloadBtn = makeButton(tree, "Hot-Reload ближайшей локации", 11, function()
            if handlers.reloadAutoSite then handlers.reloadAutoSite() end
        end, "active", nil, true)
        addHChild(toolsRow, reloadBtn, 0, 1.0)
        addVChild(s3, toolsRow, 0, 0)
    end

    -- TAB 6: Inspector & Hotkeys
    do
        local p = createTabPanel(6)
        local s1 = makeSection(tree, p, "Инспектор объектов под прицелом")
        makeToggleRow(tree, s1,
            "HUD-инспектор",
            function() handlers.toggleHudInspector() end,
            function() return handlers.getState().hudInspector and "active" or "default" end,
            function() return "HUD-инспектор: " .. (handlers.getState().hudInspector and "ВКЛ" or "ВЫКЛ") end,
            "Инспектировать сейчас (F5)",
            function() handlers.inspectTarget(true) end,
            "outline",
            nil
        )
        inspectorTxt = makeText(tree, "Наведи прицел на любой объект в мире и нажми F5 (или включи HUD-инспектор).", 12, COL.TEXT_MAIN, true)
        addVChild(s1, inspectorTxt, 4, 0)

        local s2 = makeSection(tree, p, "Горячие клавиши")
        local keysTxt = makeText(tree,
            "F1 (или Esc) — Открыть / закрыть это меню\n" ..
            "F2 — Уничтожить объект под прицелом (только при активном Ластике)\n" ..
            "Ctrl + Z — Откатить последнее удаление Ластика (до 25 объектов)\n" ..
            "F3 — Мгновенно достроить чертёж под прицелом\n" ..
            "F4 — Вкл / выкл Полёт (Space вверх, Left Ctrl вниз, Shift ускорение ×2)\n" ..
            "F5 — Инспектировать объект + записать в inspector_log.txt\n" ..
            "F6 — Скрыть / вернуть весь игровой интерфейс (HUD)",
            12, COL.TEXT_MUTED, true
        )
        addVChild(s2, keysTxt, 2, 0)
    end

    -- TAB 7: Mod Items & Veins Spawner (RanchAutomation)
    do
        local p = createTabPanel(7)
        local topRow = makeRow(tree)
        for idx, q in ipairs({ 1, 3, 5, 10 }) do
            local qb = makeButton(tree, "×" .. q, 12, function()
                modSpawnQty = q
                M.refreshVisuals()
            end, function()
                return (modSpawnQty == q) and "active" or "default"
            end, nil, true)
            addHChild(topRow, qb, 5, 0)
        end
        local crateB = makeButton(tree, "Ящик для руды", 11, function()
            if handlers.spawnAutoModItem then
                handlers.spawnAutoModItem("crate", "ore_crate", 1, "Ящик для руды")
            end
        end, "outline", nil, true)
        addHChild(topRow, crateB, 6, 1.0)
        for tIdx, tierId in ipairs({ 1, 2, 3 }) do
            local tb = makeButton(tree, "Кирка Т" .. tierId, 11, function()
                if handlers.spawnAutoModItem then
                    handlers.spawnAutoModItem("tier", tostring(tierId), 1, "Кирка Тир " .. tierId)
                end
            end, "outline", nil, true)
            addHChild(topRow, tb, (tIdx < 3) and 5 or 0, 0)
        end
        addVChild(p, topRow, 8, 0)

        local modResGrid = {
            {
                { id = "scrap_metal",   lbl = "Металлолом",     t = 0 },
                { id = "cheap_plastic", lbl = "Дешёвый пластик", t = 0 },
                { id = "old_parts",     lbl = "Старые запчасти", t = 0 },
            },
            {
                { id = "iron_ore",      lbl = "Железная руда",  t = 1 },
                { id = "coal",          lbl = "Уголь",          t = 1 },
                { id = "limestone",     lbl = "Известняк",      t = 1 },
            },
            {
                { id = "silica_sand",   lbl = "Кварц. песок",   t = 1 },
                { id = "mineral_salt",  lbl = "Минер. соль",    t = 1 },
                { id = "copper_ore",    lbl = "Медная руда",    t = 2 },
            },
            {
                { id = "sulfur",        lbl = "Сера",           t = 2 },
                { id = "quartz",        lbl = "Кварц",          t = 3 },
                { id = "lithium_ore",   lbl = "Литиевая руда",  t = 3 },
            },
        }

        local s1 = makeSection(tree, p, "Спавн ресурсов в руки / на землю (кол-во сверху)", true)
        for rIdx, rowList in ipairs(modResGrid) do
            local row = makeRow(tree)
            for cIdx, res in ipairs(rowList) do
                local rb = makeButton(tree, res.lbl, 11, function()
                    if handlers.spawnAutoModItem then
                        handlers.spawnAutoModItem("chunk", res.id, modSpawnQty, res.lbl)
                    end
                end, "default", nil, true)
                addHChild(row, rb, (cIdx < #rowList) and 6 or 0, 1.0)
            end
            addVChild(s1, row, (rIdx < #modResGrid) and 5 or 0, 0)
        end

        local s2 = makeSection(tree, p, "Спавн жил ресурсов (по прицелу / перед собой)", true)
        for rIdx, rowList in ipairs(modResGrid) do
            local row = makeRow(tree)
            for cIdx, res in ipairs(rowList) do
                local vb = makeButton(tree, string.format("%s (Т%d)", res.lbl, res.t), 11, function()
                    if handlers.spawnAutoModItem then
                        handlers.spawnAutoModItem("vein", res.id, 1, res.lbl)
                    end
                end, "outline", nil, true)
                addHChild(row, vb, (cIdx < #rowList) and 6 or 0, 1.0)
            end
            addVChild(s2, row, (rIdx < #modResGrid) and 5 or 0, 0)
        end
    end

    -- TAB 8: Dev Tickets (Sub-tabs: + Новый тикет | Список и проверка)
    do
        local p = createTabPanel(8)

        -- Sub-tab header bar
        local subRow = makeRow(tree)
        local newSubBtn = makeButton(tree, "+ Новый тикет", 12, function()
            ticketSubTab = "new"
            M.refreshVisuals()
        end, function()
            return (ticketSubTab == "new") and "active" or "default"
        end, nil, true)
        local listSubBtn = makeButton(tree, "Список", 12, function()
            if handlers.ticketReload then handlers.ticketReload() end
            ticketSubTab = "list"
            ticketPage = 1
            rebuildTicketList()
            M.refreshVisuals()
        end, function()
            return (ticketSubTab == "list") and "active" or "default"
        end, function()
            local cnt = handlers.getTicketCount and handlers.getTicketCount() or 0
            return string.format("Список (%d)", cnt)
        end, true)
        local relSubBtn = makeButton(tree, "Обновить", 11, function()
            if handlers.ticketReload then handlers.ticketReload() end
            rebuildTicketList()
            M.refreshVisuals()
        end, "outline", nil, true)
        addHChild(subRow, newSubBtn, 6, 1.0)
        addHChild(subRow, listSubBtn, 6, 1.0)
        addHChild(subRow, relSubBtn, 0, 0.7)
        addVChild(p, subRow, 8, 0)

        -- Sub-panel A: Create new ticket
        ticketNewCol = makeCol(tree)
        addVChild(p, ticketNewCol, 0, 1.0)
        do
            local helpTxt = makeText(tree, "F7 — объект  |  F8 — точка области  |  PgUp/PgDn — радиус  |  F9 — тикет", 11, COL.TEXT_MUTED, true)
            addVChild(ticketNewCol, helpTxt, 6, 0)

            local s1 = makeSection(tree, ticketNewCol, "Отмечено", true)
            ticketSummaryTxt = makeText(tree, handlers.getTicketSummary and handlers.getTicketSummary() or "Загрузка...", 12, COL.TEXT_BRIGHT, true)
            addVChild(s1, ticketSummaryTxt, 8, 0)

            local radRow = makeRow(tree)
            local radLbl = makeText(tree, "Радиус:", 11, COL.TEXT_MUTED, false)
            addHChild(radRow, radLbl, 8, 0, 2)
            local radii = { 5, 10, 20, 35, 50 }
            for idx, r in ipairs(radii) do
                local rb = makeButton(tree, string.format("%d м", r), 11, function()
                    if handlers.ticketSetRadiusM then handlers.ticketSetRadiusM(r) end
                end, function()
                    local cur = handlers.ticketGetRadiusM and handlers.ticketGetRadiusM() or 20
                    return (math.abs(cur - r) < 0.5) and "active" or "default"
                end, nil, true)
                addHChild(radRow, rb, (idx < #radii) and 5 or 0, 1.0)
            end
            addVChild(s1, radRow, 6, 0)

            local pinRow1 = makeRow(tree)
            local clrObjBtn = makeButton(tree, "Очистить объекты", 11, function()
                if handlers.ticketClearObjects then handlers.ticketClearObjects() end
            end, "outline", nil, true)
            local undoPtBtn = makeButton(tree, "- Точка", 11, function()
                if handlers.ticketUndoPoint then handlers.ticketUndoPoint() end
            end, "outline", nil, true)
            local clrAreaBtn = makeButton(tree, "Очистить область", 11, function()
                if handlers.ticketClearArea then handlers.ticketClearArea() end
            end, "outline", nil, true)
            addHChild(pinRow1, clrObjBtn, 6, 1.0)
            addHChild(pinRow1, undoPtBtn, 6, 0.7)
            addHChild(pinRow1, clrAreaBtn, 0, 1.0)
            addVChild(s1, pinRow1, 0, 0)

            local s2 = makeSection(tree, ticketNewCol, "Описание", true)
            local inputCls = (cls.MultiLineEditableText and cls.MultiLineEditableText:IsValid()) and cls.MultiLineEditableText or cls.EditableText
            ticketCommentBox = makeWidget(inputCls, tree)
            pcall(function()
                ticketCommentBox:SetHintText(FText("Что нужно исправить..."))
            end)
            styleMultiLineInput(ticketCommentBox)
            if cls.SizeBox and cls.SizeBox:IsValid() then
                local boxSize = makeWidget(cls.SizeBox, tree)
                pcall(function() boxSize:SetHeightOverride(150.0) end)
                boxSize:AddChild(ticketCommentBox)
                addVChild(s2, boxSize, 8, 0)
            else
                addVChild(s2, ticketCommentBox, 8, 0)
            end

            local actRow = makeRow(tree)
            local saveBtn = makeButton(tree, "СОХРАНИТЬ ТИКЕТ", 12, function()
                if handlers.ticketSave then handlers.ticketSave(ticketCommentText) end
            end, "active", nil, false)
            local shotBtn = makeButton(tree, "Скриншот: ДА", 11, function()
                if handlers.ticketToggleScreenshot then handlers.ticketToggleScreenshot() end
            end, function()
                return (handlers.ticketGetScreenshot and handlers.ticketGetScreenshot()) and "active" or "default"
            end, function()
                local on = handlers.ticketGetScreenshot and handlers.ticketGetScreenshot()
                return "Скриншот: " .. (on and "ДА" or "НЕТ")
            end, false)
            local clearDraftBtn = makeButton(tree, "Сброс", 11, function()
                if handlers.ticketClearDraft then handlers.ticketClearDraft() end
            end, "outline", nil, false)
            addHChild(actRow, saveBtn, 6, 1.6)
            addHChild(actRow, shotBtn, 6, 1.0)
            addHChild(actRow, clearDraftBtn, 0, 0.8)
            addVChild(s2, actRow, 0, 0)
        end

        -- Sub-panel B: Review saved tickets, change status, teleport to camera
        ticketListCol = makeCol(tree)
        addVChild(p, ticketListCol, 0, 1.0)
        ticketListCol:SetVisibility(ticketSubTab == "list" and 0 or 1)
        do
            local filtRow = makeRow(tree)
            local filters = {
                { id = "all",      lbl = "Все" },
                { id = "open",     lbl = "Открыт" },
                { id = "review",   lbl = "На проверку" },
                { id = "rework",   lbl = "Доработка" },
                { id = "verified", lbl = "Принят" },
            }
            for idx, f in ipairs(filters) do
                local fb = makeButton(tree, f.lbl, 11, function()
                    ticketFilter = f.id
                    ticketPage = 1
                    rebuildTicketList()
                    M.refreshVisuals()
                end, function()
                    return (ticketFilter == f.id) and "active" or "default"
                end, nil, true)
                addHChild(filtRow, fb, (idx < #filters) and 5 or 0, 1.0)
            end
            addVChild(ticketListCol, filtRow, 6, 0)

            ticketRowButtons = {}
            for r = 1, 6 do
                local rowIdx = r
                local rb, rtxt = makeButton(tree, "...", 11, function()
                    local item = ticketRowEntries[rowIdx]
                    if item and item.ticket then
                        ticketSelectedId = item.ticket.id
                        rebuildTicketList()
                        M.refreshVisuals()
                    end
                end, function()
                    local item = ticketRowEntries[rowIdx]
                    if item and item.ticket and item.ticket.id == ticketSelectedId then
                        return "active"
                    end
                    return (rowIdx % 2 == 1) and "listOdd" or "listEven"
                end, nil, true)
                pcall(function() rtxt:SetJustification(0) end) -- Left
                addVChild(ticketListCol, rb, 4, 0)
                ticketRowButtons[r] = { btn = rb, txt = rtxt }
            end

            local navRow = makeRow(tree)
            local prevB = makeButton(tree, "< Назад", 11, function()
                if ticketPage > 1 then
                    ticketPage = ticketPage - 1
                    rebuildTicketList()
                    M.refreshVisuals()
                end
            end, "outline", nil, true)
            ticketPageTxt = makeText(tree, "Стр. 1 / 1", 11, COL.TEXT_MUTED, false)
            pcall(function() ticketPageTxt:SetJustification(1) end)
            local nextB = makeButton(tree, "Вперёд >", 11, function()
                local items = handlers.getTicketList and handlers.getTicketList(ticketFilter) or {}
                local total = math.max(1, math.ceil(#items / 6))
                if ticketPage < total then
                    ticketPage = ticketPage + 1
                    rebuildTicketList()
                    M.refreshVisuals()
                end
            end, "outline", nil, true)
            addHChild(navRow, prevB, 8, 0)
            addHChild(navRow, ticketPageTxt, 8, 1.0, 2)
            addHChild(navRow, nextB, 0, 0)
            addVChild(ticketListCol, navRow, 6, 0)

            local detCard = makeCard(tree, 8)
            local detCol = makeCol(tree)
            detCard:AddChild(detCol)
            ticketDetailTxt = makeText(tree, "Выберите тикет...", 11, COL.TEXT_BRIGHT, true)
            addVChild(detCol, ticketDetailTxt, 6, 0)

            local tpRow = makeRow(tree)
            local tpBtn = makeButton(tree, "Телепорт к тикету", 12, function()
                if ticketSelectedId and handlers.ticketTeleport then
                    handlers.ticketTeleport(ticketSelectedId)
                end
            end, "active", nil, false)
            local prevBtn = makeButton(tree, "Показать 3D", 11, function()
                if ticketSelectedId and handlers.ticketTogglePreview then
                    handlers.ticketTogglePreview(ticketSelectedId)
                end
            end, function()
                local pid = handlers.ticketGetPreviewId and handlers.ticketGetPreviewId()
                return (pid and pid == ticketSelectedId) and "active" or "outline"
            end, function()
                local pid = handlers.ticketGetPreviewId and handlers.ticketGetPreviewId()
                return (pid and pid == ticketSelectedId) and "Скрыть 3D" or "Показать 3D"
            end, false)
            addHChild(tpRow, tpBtn, 6, 1.4)
            addHChild(tpRow, prevBtn, 0, 1.0)
            addVChild(detCol, tpRow, 6, 0)

            local stRow = makeRow(tree)
            local stBtns = {
                { id = "verified", lbl = "Принят",      var = "active" },
                { id = "rework",   lbl = "Доработка",   var = "danger" },
                { id = "review",   lbl = "На проверку", var = "active" },
                { id = "open",     lbl = "Открыт",      var = "active" },
            }
            for _, sb in ipairs(stBtns) do
                local btn = makeButton(tree, sb.lbl, 11, function()
                    if ticketSelectedId and handlers.ticketSetStatus then
                        handlers.ticketSetStatus(ticketSelectedId, sb.id)
                    end
                end, function()
                    local tk = (ticketSelectedId and handlers.getTicketById) and handlers.getTicketById(ticketSelectedId) or nil
                    if tk and (tk.status or "open") == sb.id then
                        return sb.var
                    end
                    return "default"
                end, nil, true)
                addHChild(stRow, btn, 5, 1.0)
            end
            local delBtn = makeButton(tree, "Удалить", 11, function()
                if ticketSelectedId and handlers.ticketDeleteById then
                    handlers.ticketDeleteById(ticketSelectedId)
                end
            end, "danger", nil, true)
            addHChild(stRow, delBtn, 0, 0.85)
            addVChild(detCol, stRow, 0, 0)

            addVChild(ticketListCol, detCard, 0, 0)
        end
    end

    -- 3. Bottom Toast Bar
    toastTxt = makeText(tree, "Готово. Все читы по умолчанию выключены (F1 — скрыть меню).", 12, COL.GOLD, false)
    addVChild(rootVBox, toastTxt, 0, 0)

    return true
end

local function buildHudTree(widget)
    local cls = ensureClasses()
    local tree = widget.WidgetTree
    if not tree or not tree:IsValid() then return false end

    local root = tree.RootWidget
    local rootCanvas = nil
    if root and root:IsValid() and root:IsA(cls.CanvasPanel) then
        rootCanvas = root
    else
        rootCanvas = makeWidget(cls.CanvasPanel, tree)
        tree.RootWidget = rootCanvas
    end

    local pill = makeWidget(cls.Border, tree)
    applyRoundedBorder(pill, COL.HUD_BG, COL.BORDER_PANEL, 6.0, 1.2, 16, 8, 16, 8)
    local hudContainer = wrapWithBlur(tree, pill, 6.0, 6.0)

    local slot = rootCanvas:AddChildToCanvas(hudContainer)
    if slot and slot:IsValid() then
        pcall(function()
            slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.0 }, Maximum = { X = 0.5, Y = 0.0 } })
            slot:SetAlignment({ X = 0.5, Y = 0.0 })
            slot:SetAutoSize(true)
            slot:SetPosition({ X = 0, Y = 14 })
        end)
    end

    local col = makeCol(tree)
    pill:AddChild(col)
    hudLine1Txt = makeText(tree, "", 13, COL.GOLD, false)
    pcall(function() hudLine1Txt:SetJustification(1) end)
    addVChild(col, hudLine1Txt, 3, 0)

    hudLine2Txt = makeText(tree, "", 12, COL.TEXT_MAIN, false)
    pcall(function() hudLine2Txt:SetJustification(1) end)
    addVChild(col, hudLine2Txt, 0, 0)

    return true
end

local function buildOverlayTree(widget)
    local cls = ensureClasses()
    local tree = widget.WidgetTree
    if not tree or not tree:IsValid() then return false end

    local root = tree.RootWidget
    local rootCanvas = nil
    if root and root:IsValid() and root:IsA(cls.CanvasPanel) then
        rootCanvas = root
    else
        rootCanvas = makeWidget(cls.CanvasPanel, tree)
        tree.RootWidget = rootCanvas
    end

    overlayLineSlots = {}
    for i = 1, MAX_OVERLAY_LINES do
        local lineB = makeWidget(cls.Border, tree)
        pcall(function()
            lineB:SetBrushColor(COL.CYAN)
            lineB:SetVisibility(1)
        end)
        local slot = rootCanvas:AddChildToCanvas(lineB)
        if slot and slot:IsValid() then
            pcall(function()
                slot:SetAnchors({ Minimum = { X = 0.0, Y = 0.0 }, Maximum = { X = 0.0, Y = 0.0 } })
                slot:SetAlignment({ X = 0.5, Y = 0.5 })
                slot:SetAutoSize(false)
                slot:SetPosition({ X = 0.0, Y = 0.0 })
                slot:SetSize({ X = 1.0, Y = 2.0 })
            end)
        end
        overlayLineSlots[i] = { border = lineB, slot = slot, lastKind = nil }
    end

    overlayMarkerSlots = {}
    for i = 1, MAX_OVERLAY_MARKERS do
        local pill = makeWidget(cls.Border, tree)
        applyRoundedBorder(pill, COL.CYAN_BG, COL.CYAN, 4.0, 1.2, 7, 3, 7, 3)
        pcall(function() pill:SetVisibility(1) end)
        local txt = makeText(tree, "", 11, COL.TEXT_BRIGHT, false)
        pcall(function() txt:SetJustification(1) end)
        pill:AddChild(txt)
        local slot = rootCanvas:AddChildToCanvas(pill)
        if slot and slot:IsValid() then
            pcall(function()
                slot:SetAnchors({ Minimum = { X = 0.0, Y = 0.0 }, Maximum = { X = 0.0, Y = 0.0 } })
                slot:SetAlignment({ X = 0.5, Y = 1.0 })
                slot:SetAutoSize(true)
                slot:SetPosition({ X = 0.0, Y = 0.0 })
            end)
        end
        overlayMarkerSlots[i] = { border = pill, txt = txt, slot = slot, lastKind = nil }
    end

    return true
end

function M.init(cat, hnd)
    fullCatalog = cat or {}
    handlers = hnd
end

function M.destroy()
    pcall(function()
        if menuWidget and menuWidget:IsValid() then menuWidget:RemoveFromParent() end
    end)
    pcall(function()
        if hudWidget and hudWidget:IsValid() then hudWidget:RemoveFromParent() end
    end)
    pcall(function()
        if overlayWidget and overlayWidget:IsValid() then overlayWidget:RemoveFromParent() end
    end)
    menuWidget = nil
    hudWidget = nil
    overlayWidget = nil
    ownedWorldAddr = nil
    ownedPcAddr = nil
    menuOpen = false
    buttons = {}
    tabEntries = {}
    tabPanels = {}
    toastTxt = nil
    hudLine1Txt = nil
    hudLine2Txt = nil
    inspectorTxt = nil
    ticketSummaryTxt = nil
    ticketCommentBox = nil
    ticketNewCol = nil
    ticketListCol = nil
    ticketRowButtons = {}
    ticketRowEntries = {}
    ticketPageTxt = nil
    ticketDetailTxt = nil
    overlayLineSlots = {}
    overlayMarkerSlots = {}
    spawnerSearchBox = nil
    spawnerPageTxt = nil
    spawnerRowButtons = {}
end

function M.ensureWidgets(pc, world)
    if not pc or not pc:IsValid() or not world or not world:IsValid() then return false end
    local wAddr = world:GetAddress()
    local pAddr = pc:GetAddress()
    if menuWidget and menuWidget:IsValid() and hudWidget and hudWidget:IsValid() and overlayWidget and overlayWidget:IsValid()
       and ownedWorldAddr == wAddr and ownedPcAddr == pAddr then
        return true
    end

    M.destroy()
    local cls = ensureClasses()
    if not cls.WBL or not cls.WBL:IsValid() or not cls.CanvasPanel then return false end

    local menuCls = loadClassBlocking(MENU_CLASS_PATH) or cls.UserWidget
    local hudCls  = loadClassBlocking(HUD_CLASS_PATH) or cls.UserWidget

    local okO, ow = pcall(function() return cls.WBL:Create(world, hudCls, pc) end)
    if okO and ow and ow:IsValid() then
        if buildOverlayTree(ow) then
            ow:AddToViewport(450)
            ow:SetVisibility(1) -- Collapsed initially
            overlayWidget = ow
        end
    end

    local okH, hw = pcall(function() return cls.WBL:Create(world, hudCls, pc) end)
    if okH and hw and hw:IsValid() then
        if buildHudTree(hw) then
            hw:AddToViewport(500)
            hw:SetVisibility(1) -- Collapsed initially
            hudWidget = hw
        end
    end

    local okM, mw = pcall(function() return cls.WBL:Create(world, menuCls, pc) end)
    if okM and mw and mw:IsValid() then
        if buildMenuTree(mw) then
            mw:AddToViewport(999)
            mw:SetVisibility(1) -- Collapsed initially
            menuWidget = mw
        end
    end

    ownedWorldAddr = wAddr
    ownedPcAddr = pAddr
    return (menuWidget ~= nil and hudWidget ~= nil)
end

function M.isMenuOpen()
    return menuOpen
end

function M.restoreGameInput(pc, world)
    local cls = ensureClasses()
    if world and world:IsValid() then
        pcall(function()
            local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
            if gs and gs:IsValid() then gs:SetGamePaused(world, false) end
        end)
    end
    if not pc or not pc:IsValid() then return end
    pcall(function() pc.bShowMouseCursor = false end)
    pcall(function() cls.WBL:SetInputMode_GameOnly(pc, true) end)
    pcall(function() cls.WBL:SetFocusToGameViewport() end)
    pcall(function() pc:SetIgnoreMoveInput(false) end)
    pcall(function() pc:SetIgnoreLookInput(false) end)
    pcall(function() pc:ResetIgnoreMoveInput() end)
    pcall(function() pc:ResetIgnoreLookInput() end)
    pcall(function() pc:ResetIgnoreInputFlags() end)
end

function M.setMenuOpen(pc, world, open, fromEsc)
    if not M.ensureWidgets(pc, world) then return false end
    local cls = ensureClasses()

    if open == true then
        -- Never open DevTools on top of Pause Menu, Main Menu, Shop, Computer, or Building Book!
        local blocked = false
        if world and world:IsValid() then
            pcall(function()
                local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
                if gs and gs:IsValid() and gs:IsGamePaused(world) == true then
                    blocked = true
                end
            end)
        end
        if not blocked and pc and pc:IsValid() then
            pcall(function()
                if pc.bShowMouseCursor == true then blocked = true end
            end)
        end
        if blocked then
            return false
        end

        menuOpen = true
        menuWidget:SetVisibility(0) -- Visible
        M.refreshVisuals()
        pcall(function() pc.bShowMouseCursor = true end)
        pcall(function() cls.WBL:SetInputMode_GameAndUIEx(pc, menuWidget, 0, false, false) end)
    else
        menuOpen = false
        menuWidget:SetVisibility(1) -- Collapsed
        -- When closed via Esc, let the game's Pause Menu keep cursor/focus if it opened!
        if not fromEsc then
            M.restoreGameInput(pc, world)
        end
    end
    return true
end

function M.toggleMenu(pc, world)
    return M.setMenuOpen(pc, world, not menuOpen, false)
end

function M.openToTab(pc, world, tabIdx)
    activeTab = tabIdx or 1
    if activeTab == 8 and handlers and handlers.ticketReload then
        pcall(handlers.ticketReload)
    end
    if not menuOpen then
        return M.setMenuOpen(pc, world, true, false)
    end
    M.refreshVisuals()
    return true
end

function M.refreshTicketUi()
    if ticketSummaryTxt and ticketSummaryTxt:IsValid() and handlers and handlers.getTicketSummary then
        pcall(function() ticketSummaryTxt:SetText(FText(handlers.getTicketSummary())) end)
    end
    if ticketSubTab == "list" then
        rebuildTicketList()
    end
    M.refreshVisuals()
end

function M.clearTicketComment()
    ticketCommentText = ""
    if ticketCommentBox and ticketCommentBox:IsValid() then
        pcall(function() ticketCommentBox:SetText(FText("")) end)
    end
end

function M.setToast(msg)
    if toastTxt and toastTxt:IsValid() then
        pcall(function() toastTxt:SetText(FText(msg or "")) end)
    end
end

function M.updateInspectorText(msg)
    if inspectorTxt and inspectorTxt:IsValid() then
        pcall(function() inspectorTxt:SetText(FText(msg or "")) end)
    end
end

function M.updateHud(modeText, targetText, showHud)
    if not hudWidget or not hudWidget:IsValid() then return end
    if not showHud then
        hudWidget:SetVisibility(1) -- Collapsed
        return
    end
    hudWidget:SetVisibility(3) -- HitTestInvisible (never blocks clicks!)
    if hudLine1Txt and hudLine1Txt:IsValid() then
        pcall(function() hudLine1Txt:SetText(FText(modeText or "")) end)
    end
    if hudLine2Txt and hudLine2Txt:IsValid() then
        if targetText and targetText ~= "" then
            hudLine2Txt:SetVisibility(0)
            pcall(function() hudLine2Txt:SetText(FText(targetText)) end)
        else
            hudLine2Txt:SetVisibility(1)
        end
    end
end

function M.pollButtons()
    if not menuOpen or not menuWidget or not menuWidget:IsValid() then return end

    -- Live search polling on Spawner tab
    if activeTab == 3 and spawnerSearchBox and spawnerSearchBox:IsValid() then
        local okT, txt = pcall(function() return spawnerSearchBox:GetText():ToString() end)
        if okT and type(txt) == "string" and txt ~= spawnerSearchText then
            spawnerSearchText = txt
            spawnerPage = 1
            rebuildFilteredCatalog()
        end
    end

    -- Live comment polling on Tickets tab
    if activeTab == 8 and ticketCommentBox and ticketCommentBox:IsValid() then
        local okC, ctxt = pcall(function() return ticketCommentBox:GetText():ToString() end)
        if okC and type(ctxt) == "string" then
            ticketCommentText = ctxt
        end
    end

    local now = os.clock()
    for i = 1, #buttons do
        local e = buttons[i]
        if e.btn and e.btn:IsValid() then
            local okP, pressed = pcall(function() return e.btn:IsPressed() end)
            local isDown = (okP and pressed == true)
            if isDown and not e.wasPressed and (now - e.lastClick) >= 0.18 then
                e.lastClick = now
                if e.onClick then
                    pcall(e.onClick)
                    M.refreshVisuals()
                end
            end
            e.wasPressed = isDown
        end
    end
end

local function atan2Safe(y, x)
    if math.atan2 then return math.atan2(y, x) end
    return math.atan(y, x)
end

local function projectToWidget(wll, pc, pt)
    local sp = { X = 0.0, Y = 0.0 }
    local okP, vis, retSp = pcall(function()
        return wll:ProjectWorldLocationToWidgetPosition(pc, pt, sp, false)
    end)
    if not okP or vis ~= true then return nil end
    local sx = (type(retSp) == "table" and retSp.X) or sp.X
    local sy = (type(retSp) == "table" and retSp.Y) or sp.Y
    if type(sx) ~= "number" or type(sy) ~= "number" then return nil end
    if sx < -1500.0 or sx > 5500.0 or sy < -1500.0 or sy > 5500.0 then return nil end
    return sx, sy
end

function M.updateTicketOverlay(pc, world, geom)
    if not geom or ((not geom.lines or #geom.lines == 0) and (not geom.markers or #geom.markers == 0)) then
        if overlayWidget and overlayWidget:IsValid() then
            pcall(function() overlayWidget:SetVisibility(1) end)
        end
        return
    end
    if not M.ensureWidgets(pc, world) then return end
    if not overlayWidget or not overlayWidget:IsValid() then return end

    local cls = ensureClasses()
    local wll = cls.WLL
    if not wll or not wll:IsValid() then return end

    pcall(function() overlayWidget:SetVisibility(3) end) -- HitTestInvisible

    local usedLines = 0
    local lines = geom.lines or {}
    for i = 1, #lines do
        if usedLines >= MAX_OVERLAY_LINES then break end
        local ln = lines[i]
        local ax, ay = projectToWidget(wll, pc, ln.a)
        local bx, by = projectToWidget(wll, pc, ln.b)
        if ax and bx then
            local dx = bx - ax
            local dy = by - ay
            local len = math.sqrt(dx * dx + dy * dy)
            if len >= 2.0 and len <= 4500.0 then
                usedLines = usedLines + 1
                local slotInfo = overlayLineSlots[usedLines]
                if slotInfo and slotInfo.border and slotInfo.border:IsValid() and slotInfo.slot and slotInfo.slot:IsValid() then
                    local kind = ln.kind or "area"
                    if slotInfo.lastKind ~= kind then
                        slotInfo.lastKind = kind
                        local col = (kind == "object") and COL.GOLD or COL.CYAN
                        pcall(function() slotInfo.border:SetBrushColor(col) end)
                    end
                    local midX = (ax + bx) * 0.5
                    local midY = (ay + by) * 0.5
                    local ang = math.deg(atan2Safe(dy, dx))
                    pcall(function()
                        slotInfo.slot:SetPosition({ X = midX, Y = midY })
                        slotInfo.slot:SetSize({ X = len, Y = ln.thick or 2.8 })
                        slotInfo.border:SetRenderTransformAngle(ang)
                        slotInfo.border:SetVisibility(3)
                    end)
                end
            end
        end
    end
    for i = usedLines + 1, MAX_OVERLAY_LINES do
        local slotInfo = overlayLineSlots[i]
        if slotInfo and slotInfo.border and slotInfo.border:IsValid() then
            pcall(function() slotInfo.border:SetVisibility(1) end)
        end
    end

    local usedMarkers = 0
    local markers = geom.markers or {}
    for i = 1, #markers do
        if usedMarkers >= MAX_OVERLAY_MARKERS then break end
        local mk = markers[i]
        local mx, my = projectToWidget(wll, pc, mk.pos)
        if mx and my then
            usedMarkers = usedMarkers + 1
            local slotInfo = overlayMarkerSlots[usedMarkers]
            if slotInfo and slotInfo.border and slotInfo.border:IsValid() and slotInfo.slot and slotInfo.slot:IsValid() then
                local kind = mk.kind or "area"
                if slotInfo.lastKind ~= kind then
                    slotInfo.lastKind = kind
                    if kind == "object" then
                        applyRoundedBorder(slotInfo.border, COL.GOLD_BG, COL.GOLD, 4.0, 1.2, 7, 3, 7, 3)
                        pcall(function() slotInfo.txt:SetColorAndOpacity(slateColor(COL.GOLD)) end)
                    else
                        applyRoundedBorder(slotInfo.border, COL.CYAN_BG, COL.CYAN, 4.0, 1.2, 7, 3, 7, 3)
                        pcall(function() slotInfo.txt:SetColorAndOpacity(slateColor(COL.TEXT_BRIGHT)) end)
                    end
                end
                pcall(function()
                    slotInfo.txt:SetText(FText(mk.label or ""))
                    slotInfo.slot:SetPosition({ X = mx, Y = my })
                    slotInfo.border:SetVisibility(3)
                end)
            end
        end
    end
    for i = usedMarkers + 1, MAX_OVERLAY_MARKERS do
        local slotInfo = overlayMarkerSlots[i]
        if slotInfo and slotInfo.border and slotInfo.border:IsValid() then
            pcall(function() slotInfo.border:SetVisibility(1) end)
        end
    end
end

function M.getOwnWidgets()
    return menuWidget, hudWidget, overlayWidget
end

return M
