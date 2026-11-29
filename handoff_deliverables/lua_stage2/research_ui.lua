-- RanchAutomation Stage 2 — Native UMG Engineering Desk Visual Tech Tree (v2 with Icons & 3-Tier Columns)
-- Strict Linear RGB palette & UMG conventions per shared/ranch_ui_style.md and TZ_FOR_AI_FULL.md.
-- Zero core mod writes; plug-and-play via M.init(opts).

local M = {}

-- ============================================================================
-- 1. LINEAR RGBA PALETTE (SAMPLED FROM RANCH SIMULATOR ESC / SETTINGS MENUS)
-- ============================================================================
local COL = {
    TRANSPARENT   = { R = 0.0,    G = 0.0,    B = 0.0,    A = 0.0  },
    WHITE         = { R = 1.0,    G = 1.0,    B = 1.0,    A = 1.0  },
    SCRIM_BG      = { R = 0.0,    G = 0.0,    B = 0.0,    A = 0.36 },
    PANEL_BG      = { R = 0.0110, G = 0.0165, B = 0.0245, A = 0.88 }, -- #1C252E
    CARD_BG       = { R = 0.0065, G = 0.0102, B = 0.0158, A = 0.84 }, -- #121921
    WELL_BG       = { R = 0.0040, G = 0.0065, B = 0.0105, A = 0.92 }, -- Deep recessed icon well
    GOLD_TINT_BG  = { R = 0.0185, G = 0.0190, B = 0.0130, A = 0.88 }, -- Warm subtle gold card
    BORDER_PANEL  = { R = 0.0409, G = 0.0561, B = 0.0823, A = 0.92 }, -- #394351
    BORDER_CARD   = { R = 0.0280, G = 0.0360, B = 0.0520, A = 0.78 },
    GOLD          = { R = 0.6939, G = 0.6308, B = 0.3185, A = 1.0  }, -- #D9D099
    GOLD_DIM      = { R = 0.3200, G = 0.2850, B = 0.1450, A = 0.85 },
    TEXT_BRIGHT   = { R = 0.88,   G = 0.91,   B = 0.95,   A = 1.0  },
    TEXT_MAIN     = { R = 0.61,   G = 0.66,   B = 0.74,   A = 1.0  },
    TEXT_SECTION  = { R = 0.47,   G = 0.53,   B = 0.63,   A = 1.0  },
    TEXT_MUTED    = { R = 0.27,   G = 0.32,   B = 0.41,   A = 1.0  },
    TEXT_DANGER   = { R = 0.81,   G = 0.48,   B = 0.49,   A = 1.0  },
    ICON_LOCKED   = { R = 0.42,   G = 0.46,   B = 0.52,   A = 0.65 },
}

local VARIANTS = {
    default = {
        fillN   = { R = 0.0095, G = 0.0135, B = 0.0205, A = 0.92 },
        fillH   = { R = 0.0180, G = 0.0250, B = 0.0380, A = 0.96 },
        fillP   = { R = 0.0065, G = 0.0095, B = 0.0145, A = 0.96 },
        borderN = { R = 0.0610, G = 0.0760, B = 0.1190, A = 0.85 },
        borderH = COL.GOLD,
        borderP = COL.GOLD,
        borderW = 1.0,
        radius  = 4.0,
        text    = COL.TEXT_MAIN,
    },
    outline = {
        fillN   = { R = 0.0130, G = 0.0185, B = 0.0280, A = 0.94 },
        fillH   = { R = 0.0240, G = 0.0320, B = 0.0480, A = 0.98 },
        fillP   = { R = 0.0080, G = 0.0110, B = 0.0170, A = 0.98 },
        borderN = { R = 0.2120, G = 0.2380, B = 0.2790, A = 0.92 },
        borderH = COL.GOLD,
        borderP = COL.GOLD,
        borderW = 1.3,
        radius  = 4.0,
        text    = COL.TEXT_BRIGHT,
    },
    unlocked = {
        fillN   = { R = 0.0150, G = 0.0170, B = 0.0140, A = 0.92 },
        fillH   = { R = 0.0230, G = 0.0250, B = 0.0190, A = 0.96 },
        fillP   = { R = 0.0110, G = 0.0125, B = 0.0100, A = 0.96 },
        borderN = COL.GOLD_DIM,
        borderH = COL.GOLD,
        borderP = COL.GOLD,
        borderW = 1.2,
        radius  = 4.0,
        text    = COL.GOLD,
    },
    active = {
        fillN   = { R = 0.0210, G = 0.0220, B = 0.0150, A = 0.96 },
        fillH   = { R = 0.0300, G = 0.0310, B = 0.0210, A = 0.98 },
        fillP   = { R = 0.0150, G = 0.0160, B = 0.0110, A = 0.98 },
        borderN = COL.GOLD,
        borderH = COL.GOLD,
        borderP = COL.GOLD,
        borderW = 1.6,
        radius  = 4.0,
        text    = COL.GOLD,
    },
    danger = {
        fillN   = { R = 0.0170, G = 0.0100, B = 0.0110, A = 0.92 },
        fillH   = { R = 0.0290, G = 0.0140, B = 0.0160, A = 0.96 },
        fillP   = { R = 0.0120, G = 0.0070, B = 0.0080, A = 0.96 },
        borderN = { R = 0.3600, G = 0.0760, B = 0.0840, A = 0.92 },
        borderH = { R = 0.5600, G = 0.1300, B = 0.1400, A = 1.0  },
        borderP = { R = 0.5600, G = 0.1300, B = 0.1400, A = 1.0  },
        borderW = 1.2,
        radius  = 3.0,
        text    = COL.TEXT_DANGER,
    },
    tabActive = {
        fillN   = { R = 0.0140, G = 0.0205, B = 0.0300, A = 0.94 },
        fillH   = { R = 0.0185, G = 0.0260, B = 0.0380, A = 0.96 },
        fillP   = { R = 0.0105, G = 0.0150, B = 0.0230, A = 0.96 },
        borderN = COL.TRANSPARENT,
        borderH = COL.TRANSPARENT,
        borderP = COL.TRANSPARENT,
        borderW = 0.0,
        radius  = 3.0,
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
        radius  = 3.0,
        text    = COL.TEXT_MUTED,
    },
    cardLocked = {
        fillN   = { R = 0.0070, G = 0.0100, B = 0.0155, A = 0.82 },
        fillH   = { R = 0.0130, G = 0.0180, B = 0.0270, A = 0.92 },
        fillP   = { R = 0.0060, G = 0.0085, B = 0.0130, A = 0.94 },
        borderN = { R = 0.0300, G = 0.0380, B = 0.0540, A = 0.68 },
        borderH = { R = 0.1500, G = 0.1700, B = 0.2100, A = 0.85 },
        borderP = COL.GOLD,
        borderW = 1.0,
        radius  = 4.0,
        text    = COL.TEXT_MUTED,
    },
}

-- ============================================================================
-- 2. UE 5.7 UMG & ICON LOADING HELPERS
-- ============================================================================
local function slateColor(c)
    return { SpecifiedColor = c, ColorUseRule = 0 }
end

local function makeMargin(l, t, r, b)
    return { Left = l or 0, Top = t or 0, Right = r or 0, bottom = b or 0 }
end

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
        Image          = StaticFindObject("/Script/UMG.Image"),
        TextBlock      = StaticFindObject("/Script/UMG.TextBlock"),
        SizeBox        = StaticFindObject("/Script/UMG.SizeBox"),
        Spacer         = StaticFindObject("/Script/UMG.Spacer"),
        UserWidget     = StaticFindObject("/Script/UMG.UserWidget"),
        WBL            = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"),
    }
    return C
end

local iconBasePath = "/Game/Mods/SmelterPreview/Icons/"
local iconCache    = {}

local function loadIconTexture(iconName)
    if iconCache[iconName] ~= nil then
        local cached = iconCache[iconName]
        if cached and cached:IsValid() then return cached end
    end
    local assetName = "T_Icon_" .. iconName
    local fullPath  = iconBasePath .. assetName .. "." .. assetName
    local obj = StaticFindObject(fullPath)
    if obj and obj:IsValid() then
        iconCache[iconName] = obj
        return obj
    end
    local ok, loaded = pcall(function()
        local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if not ksl or not ksl:IsValid() then return nil end
        local sp = ksl:MakeSoftObjectPath(fullPath)
        local sr = ksl:Conv_SoftObjPathToSoftObjRef(sp)
        return ksl:LoadAsset_Blocking(sr)
    end)
    if ok and loaded and loaded:IsValid() then
        iconCache[iconName] = loaded
        return loaded
    end
    iconCache[iconName] = false
    return nil
end

local function setImageIcon(imgWidget, iconName, tintCol)
    if not imgWidget or not imgWidget:IsValid() then return end
    local tex = loadIconTexture(iconName)
    if tex and tex:IsValid() then
        pcall(function()
            imgWidget:SetBrushFromTexture(tex, false)
            imgWidget:SetColorAndOpacity(tintCol or COL.WHITE)
            imgWidget:SetVisibility(0)
        end)
    else
        pcall(function() imgWidget:SetVisibility(1) end)
    end
end

local function makeWidget(cls, tree)
    return StaticConstructObject(cls, tree)
end

local function makeText(tree, str, fontSize, color, wrap)
    local cls = ensureClasses()
    local txt = makeWidget(cls.TextBlock, tree)
    pcall(function() txt:SetText(FText(str or "")) end)
    pcall(function()
        local f = txt.Font
        f.Size = fontSize or 14
        txt:SetFont(f)
    end)
    pcall(function() txt:SetColorAndOpacity(slateColor(color or COL.TEXT_MAIN)) end)
    if wrap then
        pcall(function() txt:SetAutoWrapText(true) end)
    end
    return txt
end

local function makeIconBox(tree, boxSize, iconSize)
    local cls = ensureClasses()
    local well = makeWidget(cls.Border, tree)
    pcall(function()
        local br = well.Background
        br.DrawAs = 4
        pcall(function() br.ResourceObject = nil end)
        br.TintColor = slateColor(COL.WELL_BG)
        br.OutlineSettings.CornerRadii = { X = 4.0, Y = 4.0, Z = 4.0, W = 4.0 }
        br.OutlineSettings.RoundingType = 0
        br.OutlineSettings.Width = 1.0
        br.OutlineSettings.Color = slateColor(COL.BORDER_CARD)
        br.OutlineSettings.bUseBrushTransparency = false
        well:SetBrush(br)
        well:SetBrushColor(COL.WHITE)
        well:SetHorizontalAlignment(2) -- Center
        well:SetVerticalAlignment(2)   -- Center
        well:SetPadding(makeMargin(2, 2, 2, 2))
    end)

    local sb = makeWidget(cls.SizeBox, tree)
    pcall(function()
        sb:SetWidthOverride(boxSize)
        sb:SetHeightOverride(boxSize)
    end)
    sb:AddChild(well)

    local img = makeWidget(cls.Image, tree)
    local imgBox = makeWidget(cls.SizeBox, tree)
    pcall(function()
        imgBox:SetWidthOverride(iconSize)
        imgBox:SetHeightOverride(iconSize)
    end)
    imgBox:AddChild(img)
    well:AddChild(imgBox)
    return sb, well, img
end

local function applyRoundedBorder(border, fillCol, borderCol, radius, borderWidth, padL, padT, padR, padB)
    pcall(function()
        local br = border.Background
        br.DrawAs = 4
        pcall(function() br.ResourceObject = nil end)
        br.TintColor = slateColor(fillCol)
        br.OutlineSettings.CornerRadii = { X = radius, Y = radius, Z = radius, W = radius }
        br.OutlineSettings.RoundingType = 0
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
    if not cls.BackgroundBlur or not cls.BackgroundBlur:IsValid() then return child end
    local blur = makeWidget(cls.BackgroundBlur, tree)
    if not blur or not blur:IsValid() then return child end
    pcall(function()
        blur:SetBlurStrength(strength or 9.0)
        blur:SetApplyAlphaToBlur(true)
        blur:SetCornerRadius({ X = radius, Y = radius, Z = radius, W = radius })
        blur:SetHorizontalAlignment(0)
        blur:SetVerticalAlignment(0)
        blur:SetPadding(makeMargin(0, 0, 0, 0))
    end)
    local slot = blur:AddChild(child)
    if slot and slot:IsValid() then
        pcall(function()
            slot:SetHorizontalAlignment(0)
            slot:SetVerticalAlignment(0)
            slot:SetPadding(makeMargin(0, 0, 0, 0))
        end)
    end
    return blur
end

local function addVChild(vbox, child, padBottom, fillRule)
    local slot = vbox:AddChildToVerticalBox(child)
    if slot and slot:IsValid() then
        pcall(function()
            slot:SetPadding(makeMargin(0, 0, 0, padBottom or 0))
            slot:SetHorizontalAlignment(0)
            if fillRule == 1 then
                slot:SetSize({ SizeRule = 1, Value = 1.0 })
            end
        end)
    end
    return slot
end

local function addHChild(hbox, child, padRight, fillRule, vAlign)
    local slot = hbox:AddChildToHorizontalBox(child)
    if slot and slot:IsValid() then
        pcall(function()
            slot:SetPadding(makeMargin(0, 0, padRight or 0, 0))
            slot:SetVerticalAlignment(vAlign or 0)
            if fillRule == 1 then
                slot:SetSize({ SizeRule = 1, Value = 1.0 })
            end
        end)
    end
    return slot
end

-- ============================================================================
-- 3. MODULE STATE & REFERENCES
-- ============================================================================
local researchMod = nil
local recipesMod  = nil
local callbacks   = {}
local devMode     = false
local closeHint   = "Esc / F7"

local rootWidget     = nil
local ownedWorldAddr = nil
local ownedPcAddr    = nil
local isOpen         = false

local activeBranchIdx = 1
local selectedNodeId  = nil

local buttons    = {}
local tabEntries = {}
local tierPools  = { {}, {}, {} } -- 3 visual tier columns, each holding up to 4 rich icon cards!

-- Dynamic references
local headerMoneyTxt   = nil
local headerTierTxt    = nil
local progressTxt      = nil
local progressFillBox  = nil
local branchIconImg    = nil
local branchTitleTxt   = nil
local branchDescTxt    = nil
local detIconWell      = nil
local detIconImg       = nil
local detTitleTxt      = nil
local detTierTxt       = nil
local detDescTxt       = nil
local detPrereqTxt     = nil
local detCostMoneyTxt  = nil
local detCostItemTxts  = {}
local detUnlocksTxt    = nil
local detStatusTxt     = nil
local unlockBtnEntry   = nil
local toastTxt         = nil

-- ============================================================================
-- 4. BUTTON STYLING
-- ============================================================================
local function applyButtonVariant(entry, variantName)
    local vName = variantName or "default"
    if entry.lastVariant == vName then return end
    entry.lastVariant = vName
    local v = VARIANTS[vName] or VARIANTS.default
    local btn = entry.btn
    pcall(function()
        btn:SetBackgroundColor(COL.WHITE)
        local st = btn.WidgetStyle
        local hoverW = (v.borderW > 0) and math.max(v.borderW, 1.3) or 0.0
        local states = {
            { key = "Normal",  fill = v.fillN, border = v.borderN, bw = v.borderW },
            { key = "Hovered", fill = v.fillH, border = v.borderH, bw = hoverW },
            { key = "Pressed", fill = v.fillP, border = v.borderP, bw = hoverW },
        }
        for _, s in ipairs(states) do
            local br = st[s.key]
            br.DrawAs = 4
            pcall(function() br.ResourceObject = nil end)
            br.TintColor = slateColor(s.fill)
            br.OutlineSettings.CornerRadii = { X = v.radius, Y = v.radius, Z = v.radius, W = v.radius }
            br.OutlineSettings.RoundingType = 0
            br.OutlineSettings.Width = s.bw
            br.OutlineSettings.Color = slateColor(s.border)
            br.OutlineSettings.bUseBrushTransparency = false
        end
        if entry.isTab then
            st.NormalPadding  = makeMargin(0, 7, 8, 7)
            st.PressedPadding = makeMargin(0, 8, 8, 6)
        elseif entry.isNode then
            st.NormalPadding  = makeMargin(7, 7, 7, 7)
            st.PressedPadding = makeMargin(7, 8, 7, 6)
        elseif entry.compact then
            st.NormalPadding  = makeMargin(10, 5, 10, 5)
            st.PressedPadding = makeMargin(10, 6, 10, 4)
        else
            st.NormalPadding  = makeMargin(12, 9, 12, 9)
            st.PressedPadding = makeMargin(12, 10, 12, 8)
        end
        btn:SetStyle(st)
    end)
    if entry.labelTxt and entry.labelTxt:IsValid() then
        pcall(function() entry.labelTxt:SetColorAndOpacity(slateColor(v.text)) end)
    end
end

local function makeSimpleButton(tree, label, fontSize, variantName, onClick, compact)
    local cls = ensureClasses()
    local btn = makeWidget(cls.Button, tree)
    local txt = makeText(tree, label, fontSize or 13, COL.TEXT_MAIN, false)
    pcall(function() txt:SetJustification(1) end)
    local slot = btn:AddChild(txt)
    if slot and slot:IsValid() then
        pcall(function() slot:SetHorizontalAlignment(0); slot:SetVerticalAlignment(2) end)
    end
    local entry = {
        btn = btn, labelTxt = txt, onClick = onClick,
        compact = compact, isTab = false, isNode = false,
        lastVariant = nil, wasPressed = false, lastClick = 0.0,
    }
    applyButtonVariant(entry, variantName or "default")
    buttons[#buttons + 1] = entry
    return btn, entry
end

-- ============================================================================
-- 5. DATA HELPERS
-- ============================================================================
local function getPlayerMoney()
    if callbacks.getMoney then
        local ok, val = pcall(callbacks.getMoney)
        if ok and type(val) == "number" then return val end
    end
    return 0
end

local function getPlayerInv()
    if callbacks.getInventory then
        local ok, val = pcall(callbacks.getInventory)
        if ok and type(val) == "table" then return val end
    end
    return {}
end

local function itemLabel(id)
    if recipesMod and recipesMod.getItemName then
        return recipesMod.getItemName(id)
    end
    return tostring(id)
end

local function getCurrentTier()
    if not researchMod then return 1 end
    local best = 1
    for _, n in ipairs(researchMod.NODES) do
        if researchMod.isUnlocked(n.id) and n.tier > best then
            best = n.tier
        end
    end
    return best
end

-- ============================================================================
-- 6. REFRESH ALL DYNAMIC UI CONTENT (ICONS, 3 TIER COLUMNS, HERO DETAILS)
-- ============================================================================
function M.refresh()
    if not rootWidget or not rootWidget:IsValid() or not researchMod then return end

    local money = getPlayerMoney()
    local inv   = getPlayerInv()
    local done, total = researchMod.getProgress()
    local curTier = getCurrentTier()

    if headerMoneyTxt and headerMoneyTxt:IsValid() then
        pcall(function() headerMoneyTxt:SetText(FText(string.format("$%d", money))) end)
    end
    if headerTierTxt and headerTierTxt:IsValid() then
        pcall(function() headerTierTxt:SetText(FText(string.format("ТИР %d   •   ИЗУЧЕНО: %d / %d", curTier, done, total))) end)
    end
    if progressTxt and progressTxt:IsValid() then
        pcall(function() progressTxt:SetText(FText(string.format("Общий прогресс: %d / %d", done, total))) end)
    end
    if progressFillBox and progressFillBox:IsValid() then
        local pct = (total > 0) and (done / total) or 0.0
        pcall(function() progressFillBox:SetWidthOverride(math.max(2.0, 228.0 * pct)) end)
    end

    -- Sidebar branch tabs + icons + per-branch counters
    for idx, t in ipairs(tabEntries) do
        local br = researchMod.BRANCHES[idx]
        local isAct = (idx == activeBranchIdx)
        applyButtonVariant(t.btnEntry, isAct and "tabActive" or "tabInactive")
        if t.barBorder and t.barBorder:IsValid() then
            pcall(function() t.barBorder:SetBrushColor(isAct and COL.GOLD or COL.TRANSPARENT) end)
        end
        if br then
            local bNodes = researchMod.getNodesByBranch(br.id)
            local bDone = 0
            for _, n in ipairs(bNodes) do
                if researchMod.isUnlocked(n.id) then bDone = bDone + 1 end
            end
            if t.countTxt and t.countTxt:IsValid() then
                pcall(function()
                    t.countTxt:SetText(FText(string.format("%d/%d", bDone, #bNodes)))
                    t.countTxt:SetColorAndOpacity(slateColor(bDone == #bNodes and COL.GOLD or (isAct and COL.TEXT_BRIGHT or COL.TEXT_MUTED)))
                end)
            end
            setImageIcon(t.iconImg, "branch_" .. br.id, isAct and COL.WHITE or COL.ICON_LOCKED)
        end
    end

    -- Active branch header
    local branch = researchMod.BRANCHES[activeBranchIdx] or researchMod.BRANCHES[1]
    setImageIcon(branchIconImg, "branch_" .. branch.id, COL.WHITE)
    if branchTitleTxt and branchTitleTxt:IsValid() then
        pcall(function() branchTitleTxt:SetText(FText(branch.full or branch.title)) end)
    end
    if branchDescTxt and branchDescTxt:IsValid() then
        pcall(function() branchDescTxt:SetText(FText(branch.desc or "")) end)
    end

    -- Group active branch nodes into Tier 1 / Tier 2 / Tier 3 columns
    local byTier = { {}, {}, {} }
    local bNodes = researchMod.getNodesByBranch(branch.id)
    local foundSel = false
    for _, n in ipairs(bNodes) do
        local tIdx = math.max(1, math.min(3, n.tier or 1))
        byTier[tIdx][#byTier[tIdx] + 1] = n
        if n.id == selectedNodeId then foundSel = true end
    end
    if not foundSel and bNodes[1] then
        selectedNodeId = bNodes[1].id
    end

    -- Populate 3 visual Tier columns
    for tIdx = 1, 3 do
        local list = byTier[tIdx]
        local pool = tierPools[tIdx]
        for i, slot in ipairs(pool) do
            local node = list[i]
            if node then
                slot.nodeId = node.id
                pcall(function() slot.btn:SetVisibility(0) end)

                local isUnl  = researchMod.isUnlocked(node.id)
                local canUnl = researchMod.canUnlock(node.id, money, inv)
                local preMet = researchMod.arePrereqsMet(node.id)
                local isSel  = (node.id == selectedNodeId)

                local variant = "default"
                local wellBorder = COL.BORDER_CARD
                local iconTint = COL.WHITE
                local statusStr, statusCol

                if isSel then
                    variant = "active"
                    wellBorder = COL.GOLD
                elseif isUnl then
                    variant = "unlocked"
                    wellBorder = COL.GOLD_DIM
                elseif canUnl then
                    variant = "outline"
                    wellBorder = COL.TEXT_SECTION
                elseif not preMet then
                    variant = "cardLocked"
                    iconTint = COL.ICON_LOCKED
                end

                if isUnl then
                    statusStr = "Изучено"
                    statusCol = COL.GOLD
                elseif canUnl then
                    statusStr = string.format("$%d  •  Готово", node.costMoney or 0)
                    statusCol = COL.TEXT_BRIGHT
                elseif preMet then
                    statusStr = string.format("$%d  •  Ресурсы", node.costMoney or 0)
                    statusCol = COL.TEXT_MAIN
                else
                    statusStr = "Закрыто"
                    statusCol = COL.TEXT_MUTED
                end

                applyButtonVariant(slot.btnEntry, variant)
                applyRoundedBorder(slot.iconWell, COL.WELL_BG, wellBorder, 4.0, isSel and 1.4 or 1.0, 2, 2, 2, 2)
                setImageIcon(slot.iconImg, node.id, iconTint)

                pcall(function()
                    slot.titleTxt:SetText(FText(node.title))
                    slot.titleTxt:SetColorAndOpacity(slateColor(isSel and COL.GOLD or (isUnl and COL.TEXT_BRIGHT or (preMet and COL.TEXT_MAIN or COL.TEXT_MUTED))))
                    slot.subTxt:SetText(FText(statusStr))
                    slot.subTxt:SetColorAndOpacity(slateColor(statusCol))
                end)
            else
                slot.nodeId = nil
                pcall(function() slot.btn:SetVisibility(1) end)
            end
        end
    end

    -- Populate Hero Right Details Panel
    local node = selectedNodeId and researchMod.getNode(selectedNodeId) or nil
    if not node then return end

    local isUnl = researchMod.isUnlocked(node.id)
    local canUnl, reason = researchMod.canUnlock(node.id, money, inv)

    applyRoundedBorder(detIconWell, COL.WELL_BG, (isUnl or canUnl) and COL.GOLD or COL.BORDER_PANEL, 5.0, 1.4, 3, 3, 3, 3)
    setImageIcon(detIconImg, node.id, (isUnl or researchMod.arePrereqsMet(node.id)) and COL.WHITE or COL.ICON_LOCKED)

    pcall(function() detTitleTxt:SetText(FText(node.title)) end)
    pcall(function()
        detTierTxt:SetText(FText(string.format("ТИР %d  •  %s", node.tier, isUnl and "ИЗУЧЕНО" or (canUnl and "ДОСТУПНО" or "НЕ ИЗУЧЕНО"))))
        detTierTxt:SetColorAndOpacity(slateColor(isUnl and COL.GOLD or (canUnl and COL.TEXT_BRIGHT or COL.TEXT_SECTION)))
    end)
    pcall(function() detDescTxt:SetText(FText(node.desc or "")) end)

    if #node.prereqs == 0 then
        pcall(function()
            detPrereqTxt:SetText(FText("Базовый узел (пред. технологии не нужны)"))
            detPrereqTxt:SetColorAndOpacity(slateColor(COL.TEXT_MUTED))
        end)
    else
        local parts = {}
        local allMet = true
        for _, pid in ipairs(node.prereqs) do
            local pn = researchMod.getNode(pid)
            local met = researchMod.isUnlocked(pid)
            if not met then allMet = false end
            parts[#parts + 1] = (met and "[OK] " or "[X] ") .. (pn and pn.title or pid)
        end
        pcall(function()
            detPrereqTxt:SetText(FText("Требуется: " .. table.concat(parts, ", ")))
            detPrereqTxt:SetColorAndOpacity(slateColor(allMet and COL.TEXT_MAIN or COL.TEXT_DANGER))
        end)
    end

    local needMoney = node.costMoney or 0
    local hasMoney = (money >= needMoney)
    pcall(function()
        detCostMoneyTxt:SetText(FText(string.format("• Деньги: $%d  (у вас $%d)", needMoney, money)))
        detCostMoneyTxt:SetColorAndOpacity(slateColor((isUnl or hasMoney) and COL.TEXT_BRIGHT or COL.TEXT_DANGER))
    end)

    for idx = 1, #detCostItemTxts do
        local txt = detCostItemTxts[idx]
        local req = node.costItems and node.costItems[idx] or nil
        if req then
            local have = tonumber(inv[req.id]) or 0
            local okItem = (have >= req.count)
            pcall(function()
                txt:SetVisibility(0)
                txt:SetText(FText(string.format("• %s: %d / %d", itemLabel(req.id), have, req.count)))
                txt:SetColorAndOpacity(slateColor((isUnl or okItem) and COL.TEXT_BRIGHT or COL.TEXT_DANGER))
            end)
        else
            pcall(function() txt:SetVisibility(1) end)
        end
    end

    pcall(function() detUnlocksTxt:SetText(FText(node.unlocksText or "—")) end)
    pcall(function()
        detStatusTxt:SetText(FText(reason or ""))
        detStatusTxt:SetColorAndOpacity(slateColor(isUnl and COL.GOLD or (canUnl and COL.TEXT_BRIGHT or COL.TEXT_DANGER)))
    end)

    if unlockBtnEntry then
        if isUnl then
            applyButtonVariant(unlockBtnEntry, "active")
            pcall(function() unlockBtnEntry.labelTxt:SetText(FText("ИЗУЧЕНО")) end)
        elseif canUnl then
            applyButtonVariant(unlockBtnEntry, "outline")
            pcall(function() unlockBtnEntry.labelTxt:SetText(FText("ИЗУЧИТЬ ТЕХНОЛОГИЮ")) end)
        else
            applyButtonVariant(unlockBtnEntry, "cardLocked")
            pcall(function() unlockBtnEntry.labelTxt:SetText(FText("НЕДОСТУПНО")) end)
        end
    end
end

function M.setToast(msg)
    if toastTxt and toastTxt:IsValid() then
        pcall(function() toastTxt:SetText(FText(msg or "")) end)
    end
end

-- ============================================================================
-- 7. BUILD VISUAL 3-COLUMN TECH TREE UMG WIDGET (1220x740)
-- ============================================================================
local function buildTree(widget)
    local cls = ensureClasses()
    local tree = widget.WidgetTree
    if not tree or not tree:IsValid() then return false end

    local rootCanvas = tree.RootWidget
    if not rootCanvas or not rootCanvas:IsValid() or not rootCanvas:IsA(cls.CanvasPanel) then
        rootCanvas = makeWidget(cls.CanvasPanel, tree)
        tree.RootWidget = rootCanvas
    end

    -- Fullscreen subtle scrim
    local scrim = makeWidget(cls.Border, tree)
    pcall(function() scrim:SetBrushColor(COL.SCRIM_BG) end)
    local sSlot = rootCanvas:AddChildToCanvas(scrim)
    if sSlot and sSlot:IsValid() then
        pcall(function()
            sSlot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } })
            sSlot:SetOffsets(makeMargin(0, 0, 0, 0))
        end)
    end

    -- Centered 1220x740 main window wrapped in UBackgroundBlur(9.0)
    local mainBorder = makeWidget(cls.Border, tree)
    applyRoundedBorder(mainBorder, COL.PANEL_BG, COL.BORDER_PANEL, 6.0, 1.5, 18, 14, 18, 14)

    local sizeBox = makeWidget(cls.SizeBox, tree)
    pcall(function()
        sizeBox:SetWidthOverride(1580.0)
        sizeBox:SetHeightOverride(860.0)
    end)
    sizeBox:AddChild(mainBorder)

    local blurred = wrapWithBlur(tree, sizeBox, 9.0, 6.0)
    local wSlot = rootCanvas:AddChildToCanvas(blurred)
    if wSlot and wSlot:IsValid() then
        pcall(function()
            wSlot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } })
            wSlot:SetAlignment({ X = 0.5, Y = 0.5 })
            wSlot:SetAutoSize(true)
            wSlot:SetPosition({ X = 0, Y = 0 })
        end)
    end

    local rootVBox = makeWidget(cls.VerticalBox, tree)
    mainBorder:AddChild(rootVBox)

    -- --- HEADER BAR ---
    local headerH = makeWidget(cls.HorizontalBox, tree)
    addVChild(rootVBox, headerH, 10, 0)

    local titleCol = makeWidget(cls.VerticalBox, tree)
    addHChild(headerH, titleCol, 12, 1, 2)
    addVChild(titleCol, makeText(tree, "ИНЖЕНЕРНЫЙ СТОЛ  —  ДЕРЕВО ТЕХНОЛОГИЙ", 18, COL.TEXT_BRIGHT, false), 2, 0)
    headerTierTxt = makeText(tree, "ТИР 1   •   ИЗУЧЕНО: 0 / 20", 11, COL.GOLD, false)
    addVChild(titleCol, headerTierTxt, 0, 0)

    -- Framed balance pill
    local moneyPill = makeWidget(cls.Border, tree)
    applyRoundedBorder(moneyPill, COL.GOLD_TINT_BG, COL.GOLD_DIM, 4.0, 1.0, 14, 5, 14, 5)
    headerMoneyTxt = makeText(tree, "$0", 15, COL.GOLD, false)
    moneyPill:AddChild(headerMoneyTxt)
    addHChild(headerH, moneyPill, 12, 0, 2)

    local closeBtn = makeSimpleButton(tree, "Закрыть (" .. closeHint .. ")", 12, "danger", function()
        if callbacks.onClose then callbacks.onClose() end
    end, true)
    addHChild(headerH, closeBtn, 0, 0, 2)

    -- 1.5px signature Ranch Simulator divider
    local divLine = makeWidget(cls.Border, tree)
    pcall(function() divLine:SetBrushColor(COL.BORDER_PANEL) end)
    local divBox = makeWidget(cls.SizeBox, tree)
    pcall(function() divBox:SetHeightOverride(1.5) end)
    divBox:AddChild(divLine)
    addVChild(rootVBox, divBox, 12, 0)

    -- --- 3-SECTION BODY (LEFT SIDEBAR 226px | CENTER 3-TIER TREE | RIGHT HERO DETAILS 320px) ---
    local bodyH = makeWidget(cls.HorizontalBox, tree)
    addVChild(rootVBox, bodyH, 10, 1)

    -- 1) LEFT SIDEBAR (260 px)
    local sideCard = makeWidget(cls.Border, tree)
    applyRoundedBorder(sideCard, COL.CARD_BG, COL.BORDER_CARD, 4.0, 1.0, 10, 12, 10, 12)
    local sideBox = makeWidget(cls.SizeBox, tree)
    pcall(function() sideBox:SetWidthOverride(260.0) end)
    sideBox:AddChild(sideCard)
    addHChild(bodyH, sideBox, 12, 0, 0)

    local sideV = makeWidget(cls.VerticalBox, tree)
    sideCard:AddChild(sideV)
    addVChild(sideV, makeText(tree, "ВЕТКИ РАЗВИТИЯ", 11, COL.TEXT_SECTION, false), 8, 0)

    for idx, br in ipairs(researchMod.BRANCHES) do
        local tabBtn = makeWidget(cls.Button, tree)
        local rowH = makeWidget(cls.HorizontalBox, tree)

        local barBox = makeWidget(cls.SizeBox, tree)
        pcall(function() barBox:SetWidthOverride(3.5); barBox:SetHeightOverride(30.0) end)
        local barBorder = makeWidget(cls.Border, tree)
        pcall(function() barBorder:SetBrushColor(idx == 1 and COL.GOLD or COL.TRANSPARENT) end)
        barBox:AddChild(barBorder)
        addHChild(rowH, barBox, 8, 0, 2)

        local iconImg = makeWidget(cls.Image, tree)
        local iconSb = makeWidget(cls.SizeBox, tree)
        pcall(function() iconSb:SetWidthOverride(24.0); iconSb:SetHeightOverride(24.0) end)
        iconSb:AddChild(iconImg)
        addHChild(rowH, iconSb, 8, 0, 2)

        local lbl = makeText(tree, br.title, 12, idx == 1 and COL.TEXT_BRIGHT or COL.TEXT_MUTED, false)
        addHChild(rowH, lbl, 6, 1, 2)

        local cTxt = makeText(tree, "0/5", 11, COL.TEXT_MUTED, false)
        addHChild(rowH, cTxt, 2, 0, 2)

        local tSlot = tabBtn:AddChild(rowH)
        if tSlot and tSlot:IsValid() then
            pcall(function() tSlot:SetHorizontalAlignment(0); tSlot:SetVerticalAlignment(2) end)
        end

        local myIdx = idx
        local bEntry = {
            btn = tabBtn, labelTxt = lbl, isTab = true, isNode = false, compact = false,
            onClick = function()
                activeBranchIdx = myIdx
                selectedNodeId = nil
                M.refresh()
            end,
            lastVariant = nil, wasPressed = false, lastClick = 0.0,
        }
        applyButtonVariant(bEntry, idx == 1 and "tabActive" or "tabInactive")
        buttons[#buttons + 1] = bEntry
        tabEntries[idx] = { btnEntry = bEntry, barBorder = barBorder, iconImg = iconImg, countTxt = cTxt }
        addVChild(sideV, tabBtn, 5, 0)
    end

    addVChild(sideV, makeWidget(cls.Spacer, tree), 0, 1)

    -- Visual Gold Progress Bar at bottom of sidebar
    progressTxt = makeText(tree, "Общий прогресс: 0 / 20", 11, COL.GOLD, false)
    addVChild(sideV, progressTxt, 5, 0)

    local trackBorder = makeWidget(cls.Border, tree)
    applyRoundedBorder(trackBorder, COL.WELL_BG, COL.BORDER_CARD, 3.0, 1.0, 1, 1, 1, 1)
    pcall(function() trackBorder:SetHorizontalAlignment(1) end) -- Left
    local trackBox = makeWidget(cls.SizeBox, tree)
    pcall(function() trackBox:SetWidthOverride(232.0); trackBox:SetHeightOverride(8.0) end)
    trackBox:AddChild(trackBorder)

    local fillBorder = makeWidget(cls.Border, tree)
    pcall(function() fillBorder:SetBrushColor(COL.GOLD) end)
    progressFillBox = makeWidget(cls.SizeBox, tree)
    pcall(function() progressFillBox:SetWidthOverride(4.0); progressFillBox:SetHeightOverride(6.0) end)
    progressFillBox:AddChild(fillBorder)
    trackBorder:AddChild(progressFillBox)
    addVChild(sideV, trackBox, 0, 0)

    -- 2) CENTER VISUAL 3-COLUMN TIER TREE (TIER I -> TIER II -> TIER III)
    local centerCard = makeWidget(cls.Border, tree)
    applyRoundedBorder(centerCard, COL.CARD_BG, COL.BORDER_CARD, 4.0, 1.0, 12, 10, 12, 10)
    addHChild(bodyH, centerCard, 12, 1, 0)

    local centerV = makeWidget(cls.VerticalBox, tree)
    centerCard:AddChild(centerV)

    -- Branch title strip with 32px icon
    local brHeaderH = makeWidget(cls.HorizontalBox, tree)
    addVChild(centerV, brHeaderH, 10, 0)

    local brIconWrap, _, brImg = makeIconBox(tree, 38.0, 30.0)
    branchIconImg = brImg
    addHChild(brHeaderH, brIconWrap, 10, 0, 2)

    local brTextV = makeWidget(cls.VerticalBox, tree)
    addHChild(brHeaderH, brTextV, 0, 1, 2)
    branchTitleTxt = makeText(tree, "", 15, COL.TEXT_BRIGHT, false)
    addVChild(brTextV, branchTitleTxt, 2, 0)
    branchDescTxt = makeText(tree, "", 11, COL.TEXT_MUTED, true)
    addVChild(brTextV, branchDescTxt, 0, 0)

    -- 3-Column Tier Progression Container
    local tiersH = makeWidget(cls.HorizontalBox, tree)
    addVChild(centerV, tiersH, 0, 1)

    local TIER_HEADERS = { "ТИР I  •  ОСНОВЫ", "ТИР II  •  ПРОМЫШЛ.", "ТИР III  •  ХАЙ-ТЕК" }
    for tIdx = 1, 3 do
        local colCard = makeWidget(cls.Border, tree)
        applyRoundedBorder(colCard, COL.WELL_BG, COL.BORDER_CARD, 4.0, 1.0, 7, 8, 7, 8)
        addHChild(tiersH, colCard, (tIdx < 3) and 4 or 0, 1, 0)

        local colV = makeWidget(cls.VerticalBox, tree)
        colCard:AddChild(colV)

        -- Tier Column Header Pill
        local thBorder = makeWidget(cls.Border, tree)
        applyRoundedBorder(thBorder, COL.PANEL_BG, COL.BORDER_PANEL, 3.0, 1.0, 6, 4, 6, 4)
        local thTxt = makeText(tree, TIER_HEADERS[tIdx], 10, tIdx == 1 and COL.TEXT_BRIGHT or (tIdx == 2 and COL.GOLD or COL.TEXT_SECTION), false)
        pcall(function() thTxt:SetJustification(1) end)
        thBorder:AddChild(thTxt)
        addVChild(colV, thBorder, 8, 0)

        -- Up to 4 rich icon-first tech node cards per tier column
        tierPools[tIdx] = {}
        for i = 1, 4 do
            local cBtn = makeWidget(cls.Button, tree)
            local cRow = makeWidget(cls.HorizontalBox, tree)

            local iconWrap, iconWell, iconImg = makeIconBox(tree, 48.0, 40.0)
            addHChild(cRow, iconWrap, 10, 0, 2)

            local txtCol = makeWidget(cls.VerticalBox, tree)
            addHChild(cRow, txtCol, 0, 1, 2)

            local tTxt = makeText(tree, "", 12, COL.TEXT_BRIGHT, true)
            local sTxt = makeText(tree, "", 10.5, COL.TEXT_MUTED, true)
            addVChild(txtCol, tTxt, 3, 0)
            addVChild(txtCol, sTxt, 0, 0)

            local cSlot = cBtn:AddChild(cRow)
            if cSlot and cSlot:IsValid() then
                pcall(function() cSlot:SetHorizontalAlignment(0); cSlot:SetVerticalAlignment(2) end)
            end

            local slotRec = {
                nodeId = nil, btn = cBtn, iconWell = iconWell, iconImg = iconImg,
                titleTxt = tTxt, subTxt = sTxt,
            }
            local bEntry = {
                btn = cBtn, labelTxt = tTxt, isTab = false, isNode = true, compact = false,
                onClick = function()
                    if slotRec.nodeId then
                        selectedNodeId = slotRec.nodeId
                        M.refresh()
                    end
                end,
                lastVariant = nil, wasPressed = false, lastClick = 0.0,
            }
            slotRec.btnEntry = bEntry
            applyButtonVariant(bEntry, "default")
            buttons[#buttons + 1] = bEntry
            tierPools[tIdx][i] = slotRec
            addVChild(colV, cBtn, 7, 0)
        end

        -- Subtle progression chevron between Tier columns
        if tIdx < 3 then
            local arrowTxt = makeText(tree, "›", 20, COL.GOLD_DIM, false)
            pcall(function() arrowTxt:SetJustification(1) end)
            addHChild(tiersH, arrowTxt, 4, 0, 2)
        end
    end

    -- 3) RIGHT HERO DETAILS INSPECTOR (360 px)
    local detCard = makeWidget(cls.Border, tree)
    applyRoundedBorder(detCard, COL.CARD_BG, COL.BORDER_CARD, 4.0, 1.0, 16, 14, 16, 14)
    local detBox = makeWidget(cls.SizeBox, tree)
    pcall(function() detBox:SetWidthOverride(360.0) end)
    detBox:AddChild(detCard)
    addHChild(bodyH, detBox, 0, 0, 0)

    local detV = makeWidget(cls.VerticalBox, tree)
    detCard:AddChild(detV)

    -- Hero Icon (68x68) + Title & Tier Badge
    local heroH = makeWidget(cls.HorizontalBox, tree)
    addVChild(detV, heroH, 10, 0)

    local heroIconWrap, heroWell, heroImg = makeIconBox(tree, 68.0, 56.0)
    detIconWell = heroWell
    detIconImg  = heroImg
    addHChild(heroH, heroIconWrap, 12, 0, 2)

    local heroTxtV = makeWidget(cls.VerticalBox, tree)
    addHChild(heroH, heroTxtV, 0, 1, 2)
    detTitleTxt = makeText(tree, "Выберите технологию", 14, COL.GOLD, true)
    addVChild(heroTxtV, detTitleTxt, 3, 0)
    detTierTxt = makeText(tree, "", 10, COL.TEXT_SECTION, false)
    addVChild(heroTxtV, detTierTxt, 0, 0)

    -- Thin divider
    local dLine = makeWidget(cls.Border, tree)
    pcall(function() dLine:SetBrushColor(COL.BORDER_CARD) end)
    local dBox = makeWidget(cls.SizeBox, tree)
    pcall(function() dBox:SetHeightOverride(1.0) end)
    dBox:AddChild(dLine)
    addVChild(detV, dBox, 10, 0)

    detDescTxt = makeText(tree, "", 12, COL.TEXT_MAIN, true)
    addVChild(detV, detDescTxt, 10, 0)

    -- Requirements Box
    local reqCard = makeWidget(cls.Border, tree)
    applyRoundedBorder(reqCard, COL.WELL_BG, COL.BORDER_CARD, 4.0, 1.0, 10, 8, 10, 8)
    local reqV = makeWidget(cls.VerticalBox, tree)
    reqCard:AddChild(reqV)
    addVChild(reqV, makeText(tree, "НЕОБХОДИМО ДЛЯ ИЗУЧЕНИЯ", 10, COL.TEXT_SECTION, false), 5, 0)
    detPrereqTxt = makeText(tree, "", 11, COL.TEXT_MUTED, true)
    addVChild(reqV, detPrereqTxt, 6, 0)
    detCostMoneyTxt = makeText(tree, "", 12, COL.TEXT_BRIGHT, false)
    addVChild(reqV, detCostMoneyTxt, 3, 0)
    for k = 1, 5 do
        local it = makeText(tree, "", 11, COL.TEXT_MAIN, false)
        detCostItemTxts[k] = it
        addVChild(reqV, it, 2, 0)
    end
    addVChild(detV, reqCard, 10, 0)

    -- Unlocks Box (warm gold-tinted dark card!)
    local unlCard = makeWidget(cls.Border, tree)
    applyRoundedBorder(unlCard, COL.GOLD_TINT_BG, COL.GOLD_DIM, 4.0, 1.0, 10, 8, 10, 8)
    local unlV = makeWidget(cls.VerticalBox, tree)
    unlCard:AddChild(unlV)
    addVChild(unlV, makeText(tree, "ОТКРЫВАЕТ", 10, COL.GOLD, false), 4, 0)
    detUnlocksTxt = makeText(tree, "", 11, COL.TEXT_BRIGHT, true)
    addVChild(unlV, detUnlocksTxt, 0, 0)
    addVChild(detV, unlCard, 10, 0)

    addVChild(detV, makeWidget(cls.Spacer, tree), 0, 1)

    detStatusTxt = makeText(tree, "", 11, COL.TEXT_MUTED, true)
    addVChild(detV, detStatusTxt, 6, 0)

    local uBtn, uEntry = makeSimpleButton(tree, "ИЗУЧИТЬ ТЕХНОЛОГИЮ", 13, "outline", function()
        if not selectedNodeId then return end
        local money = getPlayerMoney()
        local inv   = getPlayerInv()
        local can, reason = researchMod.canUnlock(selectedNodeId, money, inv)
        if not can then
            M.setToast(reason)
            return
        end
        local ok, msg = researchMod.unlock(selectedNodeId, callbacks.spendResources)
        M.setToast(msg)
        M.refresh()
    end, false)
    unlockBtnEntry = uEntry
    addVChild(detV, uBtn, 0, 0)

    -- --- OPTIONAL DEV TEST STRIP (ONLY WHEN devMode = true) ---
    if devMode then
        local devH = makeWidget(cls.HorizontalBox, tree)
        addVChild(rootVBox, devH, 5, 0)
        local b1 = makeSimpleButton(tree, "[Тест: +$1000]", 11, "default", function()
            if callbacks.onDevAddMoney then callbacks.onDevAddMoney(1000) end
            M.setToast("Тест: добавлено +$1000")
            M.refresh()
        end, true)
        local b2 = makeSimpleButton(tree, "[Тест: Выдать ресурсы]", 11, "default", function()
            if callbacks.onDevAddItems then callbacks.onDevAddItems() end
            M.setToast("Тест: выданы ресурсы всех тиров (+10 шт.)")
            M.refresh()
        end, true)
        local b3 = makeSimpleButton(tree, "[Сбросить дерево]", 11, "danger", function()
            if callbacks.onDevReset then callbacks.onDevReset() end
            M.setToast("Тест: дерево исследований сброшено")
            M.refresh()
        end, true)
        addHChild(devH, b1, 8, 0, 2)
        addHChild(devH, b2, 8, 0, 2)
        addHChild(devH, b3, 0, 0, 2)
    end

    -- --- BOTTOM STATUS TOAST ---
    toastTxt = makeText(tree, "Выберите ветку слева и карточку технологии в колонках Тир I – III.", 11, COL.TEXT_MUTED, false)
    addVChild(rootVBox, toastTxt, 0, 0)

    return true
end

-- ============================================================================
-- 8. PUBLIC LIFECYCLE API (SAFE ACROSS WORLD/SAVE TRANSITIONS)
-- ============================================================================
function M.init(opts)
    opts         = opts or {}
    researchMod  = opts.research
    recipesMod   = opts.recipes
    callbacks    = opts.callbacks or {}
    devMode      = (opts.devMode == true)
    closeHint    = opts.closeHint or "Esc / F7"
    if opts.iconBasePath then
        iconBasePath = opts.iconBasePath
    end
end

function M.destroy()
    pcall(function()
        if rootWidget and rootWidget:IsValid() then rootWidget:RemoveFromParent() end
    end)
    rootWidget      = nil
    ownedWorldAddr  = nil
    ownedPcAddr     = nil
    isOpen          = false
    buttons         = {}
    tabEntries      = {}
    tierPools       = { {}, {}, {} }
    detCostItemTxts = {}
    unlockBtnEntry  = nil
    iconCache       = {}
end

function M.ensureWidget(pc, world)
    if not pc or not pc:IsValid() or not world or not world:IsValid() then return false end
    local wAddr = world:GetAddress()
    local pAddr = pc:GetAddress()
    if rootWidget and rootWidget:IsValid() and ownedWorldAddr == wAddr and ownedPcAddr == pAddr then
        return true
    end
    M.destroy()
    local cls = ensureClasses()
    if not cls.WBL or not cls.WBL:IsValid() or not cls.UserWidget then return false end
    local ok, w = pcall(function() return cls.WBL:Create(world, cls.UserWidget, pc) end)
    if not ok or not w or not w:IsValid() then return false end
    if not buildTree(w) then return false end
    w:AddToViewport(450)
    w:SetVisibility(1)
    rootWidget     = w
    ownedWorldAddr = wAddr
    ownedPcAddr    = pAddr
    return true
end

local function restoreGameInput(pc)
    if not pc or not pc:IsValid() then return end
    local cls = ensureClasses()
    pcall(function() pc.bShowMouseCursor = false end)
    pcall(function() cls.WBL:SetInputMode_GameOnly(pc, false) end)
    pcall(function() cls.WBL:SetFocusToGameViewport() end)
    pcall(function() pc:ResetIgnoreInputFlags() end)
end

function M.isOpen()
    return isOpen
end

function M.setOpen(pc, world, open, fromEsc)
    if not M.ensureWidget(pc, world) then return false end
    local cls = ensureClasses()
    if open == true then
        isOpen = true
        pcall(function() rootWidget:SetVisibility(0) end)
        M.refresh()
        pcall(function() pc.bShowMouseCursor = true end)
        pcall(function() cls.WBL:SetInputMode_GameAndUIEx(pc, rootWidget, 0, false, false) end)
    else
        isOpen = false
        pcall(function() rootWidget:SetVisibility(1) end)
        if not fromEsc then
            restoreGameInput(pc)
        end
    end
    return true
end

function M.toggle(pc, world)
    return M.setOpen(pc, world, not isOpen, false)
end

function M.pollButtons()
    if not isOpen or not rootWidget or not rootWidget:IsValid() then return end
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
                end
            end
            e.wasPressed = isDown
        end
    end
end

return M
