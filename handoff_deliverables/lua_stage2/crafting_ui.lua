-- RanchAutomation Stage 2 — Native UMG Station Crafting / Smelting UI (Ranch Simulator Native Style)
-- Supports any station in recipes.lua (simple_smelter, advanced_smelter, mech_workbench, mini_refinery, electronics_assembler).
-- Reads/consumes/outputs directly through storage.lua & checks research.lua unlocks.

local M = {}

local COL = {
    TRANSPARENT   = { R = 0.0,    G = 0.0,    B = 0.0,    A = 0.0  },
    WHITE         = { R = 1.0,    G = 1.0,    B = 1.0,    A = 1.0  },
    SCRIM_BG      = { R = 0.0,    G = 0.0,    B = 0.0,    A = 0.34 },
    PANEL_BG      = { R = 0.0110, G = 0.0165, B = 0.0245, A = 0.88 },
    CARD_BG       = { R = 0.0065, G = 0.0102, B = 0.0158, A = 0.84 },
    WELL_BG       = { R = 0.0040, G = 0.0065, B = 0.0105, A = 0.92 },
    GOLD_TINT_BG  = { R = 0.0185, G = 0.0190, B = 0.0130, A = 0.88 },
    BORDER_PANEL  = { R = 0.0409, G = 0.0561, B = 0.0823, A = 0.92 },
    BORDER_CARD   = { R = 0.0280, G = 0.0360, B = 0.0520, A = 0.78 },
    GOLD          = { R = 0.6939, G = 0.6308, B = 0.3185, A = 1.0  },
    GOLD_DIM      = { R = 0.3200, G = 0.2850, B = 0.1450, A = 0.85 },
    TEXT_BRIGHT   = { R = 0.88,   G = 0.91,   B = 0.95,   A = 1.0  },
    TEXT_MAIN     = { R = 0.61,   G = 0.66,   B = 0.74,   A = 1.0  },
    TEXT_SECTION  = { R = 0.47,   G = 0.53,   B = 0.63,   A = 1.0  },
    TEXT_MUTED    = { R = 0.27,   G = 0.32,   B = 0.41,   A = 1.0  },
    TEXT_DANGER   = { R = 0.81,   G = 0.48,   B = 0.49,   A = 1.0  },
}

local VARIANTS = {
    default = {
        fillN = { R = 0.0095, G = 0.0135, B = 0.0205, A = 0.92 },
        fillH = { R = 0.0180, G = 0.0250, B = 0.0380, A = 0.96 },
        fillP = { R = 0.0065, G = 0.0095, B = 0.0145, A = 0.96 },
        borderN = { R = 0.0610, G = 0.0760, B = 0.1190, A = 0.85 },
        borderH = COL.GOLD, borderP = COL.GOLD, borderW = 1.0, radius = 4.0, text = COL.TEXT_MAIN,
    },
    outline = {
        fillN = { R = 0.0130, G = 0.0185, B = 0.0280, A = 0.94 },
        fillH = { R = 0.0240, G = 0.0320, B = 0.0480, A = 0.98 },
        fillP = { R = 0.0080, G = 0.0110, B = 0.0170, A = 0.98 },
        borderN = { R = 0.2120, G = 0.2380, B = 0.2790, A = 0.92 },
        borderH = COL.GOLD, borderP = COL.GOLD, borderW = 1.3, radius = 4.0, text = COL.TEXT_BRIGHT,
    },
    active = {
        fillN = { R = 0.0210, G = 0.0220, B = 0.0150, A = 0.96 },
        fillH = { R = 0.0300, G = 0.0310, B = 0.0210, A = 0.98 },
        fillP = { R = 0.0150, G = 0.0160, B = 0.0110, A = 0.98 },
        borderN = COL.GOLD, borderH = COL.GOLD, borderP = COL.GOLD, borderW = 1.5, radius = 4.0, text = COL.GOLD,
    },
    danger = {
        fillN = { R = 0.0170, G = 0.0100, B = 0.0110, A = 0.92 },
        fillH = { R = 0.0290, G = 0.0140, B = 0.0160, A = 0.96 },
        fillP = { R = 0.0120, G = 0.0070, B = 0.0080, A = 0.96 },
        borderN = { R = 0.3600, G = 0.0760, B = 0.0840, A = 0.92 },
        borderH = { R = 0.5600, G = 0.1300, B = 0.1400, A = 1.0  },
        borderP = { R = 0.5600, G = 0.1300, B = 0.1400, A = 1.0  },
        borderW = 1.2, radius = 3.0, text = COL.TEXT_DANGER,
    },
    locked = {
        fillN = { R = 0.0070, G = 0.0100, B = 0.0155, A = 0.82 },
        fillH = { R = 0.0130, G = 0.0180, B = 0.0270, A = 0.92 },
        fillP = { R = 0.0060, G = 0.0085, B = 0.0130, A = 0.94 },
        borderN = { R = 0.0300, G = 0.0380, B = 0.0540, A = 0.68 },
        borderH = { R = 0.1500, G = 0.1700, B = 0.2100, A = 0.85 },
        borderP = COL.GOLD, borderW = 1.0, radius = 4.0, text = COL.TEXT_MUTED,
    },
}

local function slateColor(c) return { SpecifiedColor = c, ColorUseRule = 0 } end
local function makeMargin(l, t, r, b) return { Left = l or 0, Top = t or 0, Right = r or 0, bottom = b or 0 } end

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
        TextBlock      = StaticFindObject("/Script/UMG.TextBlock"),
        SizeBox        = StaticFindObject("/Script/UMG.SizeBox"),
        Spacer         = StaticFindObject("/Script/UMG.Spacer"),
        UserWidget     = StaticFindObject("/Script/UMG.UserWidget"),
        WBL            = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"),
    }
    return C
end

local function makeWidget(cls, tree) return StaticConstructObject(cls, tree) end

local function makeText(tree, str, fontSize, color, wrap)
    local cls = ensureClasses()
    local txt = makeWidget(cls.TextBlock, tree)
    pcall(function() txt:SetText(FText(str or "")) end)
    pcall(function() local f = txt.Font; f.Size = fontSize or 13; txt:SetFont(f) end)
    pcall(function() txt:SetColorAndOpacity(slateColor(color or COL.TEXT_MAIN)) end)
    if wrap then pcall(function() txt:SetAutoWrapText(true) end) end
    return txt
end

local function applyRoundedBorder(border, fillCol, borderCol, radius, bw, pl, pt, pr, pb)
    pcall(function()
        local br = border.Background
        br.DrawAs = 4
        pcall(function() br.ResourceObject = nil end)
        br.TintColor = slateColor(fillCol)
        br.OutlineSettings.CornerRadii = { X = radius, Y = radius, Z = radius, W = radius }
        br.OutlineSettings.RoundingType = 0
        br.OutlineSettings.Width = bw or 1.0
        br.OutlineSettings.Color = slateColor(borderCol)
        br.OutlineSettings.bUseBrushTransparency = false
        border:SetBrush(br)
        border:SetBrushColor(COL.WHITE)
        border:SetPadding(makeMargin(pl, pt, pr, pb))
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
        blur:SetHorizontalAlignment(0); blur:SetVerticalAlignment(0)
        blur:SetPadding(makeMargin(0, 0, 0, 0))
    end)
    local slot = blur:AddChild(child)
    if slot and slot:IsValid() then
        pcall(function() slot:SetHorizontalAlignment(0); slot:SetVerticalAlignment(0); slot:SetPadding(makeMargin(0,0,0,0)) end)
    end
    return blur
end

local function addVChild(vbox, child, padB, fillRule)
    local slot = vbox:AddChildToVerticalBox(child)
    if slot and slot:IsValid() then
        pcall(function()
            slot:SetPadding(makeMargin(0, 0, 0, padB or 0))
            slot:SetHorizontalAlignment(0)
            if fillRule == 1 then slot:SetSize({ SizeRule = 1, Value = 1.0 }) end
        end)
    end
    return slot
end

local function addHChild(hbox, child, padR, fillRule, vAlign)
    local slot = hbox:AddChildToHorizontalBox(child)
    if slot and slot:IsValid() then
        pcall(function()
            slot:SetPadding(makeMargin(0, 0, padR or 0, 0))
            slot:SetVerticalAlignment(vAlign or 0)
            if fillRule == 1 then slot:SetSize({ SizeRule = 1, Value = 1.0 }) end
        end)
    end
    return slot
end

-- Module state
local recipesMod  = nil
local researchMod = nil
local storageMod  = nil
local callbacks   = {}

local rootWidget     = nil
local ownedWorldAddr = nil
local ownedPcAddr    = nil
local isOpen         = false
local activeStation  = "simple_smelter"
local selectedRecId  = nil

local buttons        = {}
local recipeSlots    = {}
local headerTitleTxt = nil
local headerSubTxt   = nil
local detNameTxt     = nil
local detMetaTxt     = nil
local detInputTxts   = {}
local detOutputTxts  = {}
local detStatusTxt   = nil
local craftBtnEntry  = nil
local toastTxt       = nil

local function applyButtonVariant(entry, vName)
    vName = vName or "default"
    if entry.lastVariant == vName then return end
    entry.lastVariant = vName
    local v = VARIANTS[vName] or VARIANTS.default
    pcall(function()
        entry.btn:SetBackgroundColor(COL.WHITE)
        local st = entry.btn.WidgetStyle
        local hw = math.max(v.borderW, 1.2)
        for _, s in ipairs({
            { key = "Normal",  fill = v.fillN, border = v.borderN, bw = v.borderW },
            { key = "Hovered", fill = v.fillH, border = v.borderH, bw = hw },
            { key = "Pressed", fill = v.fillP, border = v.borderP, bw = hw },
        }) do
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
        st.NormalPadding  = makeMargin(12, 8, 12, 8)
        st.PressedPadding = makeMargin(12, 9, 12, 7)
        entry.btn:SetStyle(st)
    end)
    if entry.labelTxt and entry.labelTxt:IsValid() then
        pcall(function() entry.labelTxt:SetColorAndOpacity(slateColor(v.text)) end)
    end
end

local function makeSimpleButton(tree, label, fontSize, vName, onClick)
    local cls = ensureClasses()
    local btn = makeWidget(cls.Button, tree)
    local txt = makeText(tree, label, fontSize or 13, COL.TEXT_MAIN, false)
    pcall(function() txt:SetJustification(1) end)
    local slot = btn:AddChild(txt)
    if slot and slot:IsValid() then pcall(function() slot:SetHorizontalAlignment(0); slot:SetVerticalAlignment(2) end) end
    local e = { btn = btn, labelTxt = txt, onClick = onClick, lastVariant = nil, wasPressed = false, lastClick = 0.0 }
    applyButtonVariant(e, vName)
    buttons[#buttons + 1] = e
    return btn, e
end

function M.refresh()
    if not rootWidget or not rootWidget:IsValid() or not recipesMod then return end
    local stInfo = recipesMod.getStation(activeStation)
    local inv = storageMod and storageMod.getAll() or {}
    local unl = researchMod and researchMod.getUnlockedMap() or {}

    if headerTitleTxt and headerTitleTxt:IsValid() then
        pcall(function() headerTitleTxt:SetText(FText(stInfo and stInfo.name or activeStation)) end)
    end
    if headerSubTxt and headerSubTxt:IsValid() then
        local pwr = (stInfo and stInfo.powerWatts and stInfo.powerWatts > 0) and (stInfo.powerWatts .. " Вт") or "Топливо / Ручной"
        pcall(function() headerSubTxt:SetText(FText(string.format("ТИР %d  •  %s  •  Склад: %d шт.", stInfo and stInfo.tier or 1, pwr, storageMod and storageMod.getTotalCount() or 0))) end)
    end

    -- Collect all recipes for this station (even locked ones so player sees what research unlocks!)
    local list = recipesMod.getRecipesByStation(activeStation, nil)
    local foundSel = false
    for _, r in ipairs(list) do
        if r.id == selectedRecId then foundSel = true; break end
    end
    if not foundSel and list[1] then selectedRecId = list[1].id end

    for i, slot in ipairs(recipeSlots) do
        local r = list[i]
        if r then
            slot.recId = r.id
            pcall(function() slot.btn:SetVisibility(0) end)
            local can, _ = recipesMod.canCraft(r.id, inv, unl)
            local isSel = (r.id == selectedRecId)
            local resLocked = (r.researchReq ~= nil and not unl[r.researchReq])

            applyButtonVariant(slot.btnEntry, isSel and "active" or (resLocked and "locked" or (can and "outline" or "default")))
            pcall(function()
                slot.titleTxt:SetText(FText(r.name))
                slot.titleTxt:SetColorAndOpacity(slateColor(isSel and COL.GOLD or (resLocked and COL.TEXT_MUTED or COL.TEXT_BRIGHT)))
                local sub = resLocked and "Нужно исследование" or (can and ("Готово  •  " .. r.craftSec .. " сек.") or ("Нет ресурсов  •  " .. r.craftSec .. " сек."))
                slot.subTxt:SetText(FText(sub))
                slot.subTxt:SetColorAndOpacity(slateColor(resLocked and COL.TEXT_DANGER or (can and COL.GOLD or COL.TEXT_MUTED)))
            end)
        else
            slot.recId = nil
            pcall(function() slot.btn:SetVisibility(1) end)
        end
    end

    local r = selectedRecId and recipesMod.getRecipe(selectedRecId) or nil
    if not r then return end
    local can, reason = recipesMod.canCraft(r.id, inv, unl)

    pcall(function() detNameTxt:SetText(FText(r.name)) end)
    pcall(function()
        local energyStr = (r.powerWatts and r.powerWatts > 0) and (r.powerWatts .. " Вт") or ((r.fuelUnits and r.fuelUnits > 0) and ("Топливо: " .. r.fuelUnits) or "Без топлива")
        detMetaTxt:SetText(FText(string.format("Время: %d сек.  •  %s", r.craftSec or 10, energyStr)))
    end)

    for k = 1, #detInputTxts do
        local req = r.inputs and r.inputs[k] or nil
        if req then
            local have = tonumber(inv[req.id]) or 0
            pcall(function()
                detInputTxts[k]:SetVisibility(0)
                detInputTxts[k]:SetText(FText(string.format("• %s: %d / %d", recipesMod.getItemName(req.id), have, req.count)))
                detInputTxts[k]:SetColorAndOpacity(slateColor((have >= req.count) and COL.TEXT_BRIGHT or COL.TEXT_DANGER))
            end)
        else
            pcall(function() detInputTxts[k]:SetVisibility(1) end)
        end
    end

    for k = 1, #detOutputTxts do
        local out = r.outputs and r.outputs[k] or nil
        if out then
            pcall(function()
                detOutputTxts[k]:SetVisibility(0)
                detOutputTxts[k]:SetText(FText(string.format("+ %s  ×%d", recipesMod.getItemName(out.id), out.count)))
            end)
        else
            pcall(function() detOutputTxts[k]:SetVisibility(1) end)
        end
    end

    pcall(function()
        detStatusTxt:SetText(FText(reason or ""))
        detStatusTxt:SetColorAndOpacity(slateColor(can and COL.GOLD or COL.TEXT_DANGER))
    end)

    if craftBtnEntry then
        applyButtonVariant(craftBtnEntry, can and "outline" or "locked")
        pcall(function() craftBtnEntry.labelTxt:SetText(FText(can and "ПРОИЗВЕСТИ  (НА СКЛАД)" or "НЕДОСТУПНО")) end)
    end
end

local function buildTree(widget)
    local cls = ensureClasses()
    local tree = widget.WidgetTree
    if not tree or not tree:IsValid() then return false end

    local rootCanvas = tree.RootWidget
    if not rootCanvas or not rootCanvas:IsValid() or not rootCanvas:IsA(cls.CanvasPanel) then
        rootCanvas = makeWidget(cls.CanvasPanel, tree)
        tree.RootWidget = rootCanvas
    end

    local scrim = makeWidget(cls.Border, tree)
    pcall(function() scrim:SetBrushColor(COL.SCRIM_BG) end)
    local sSlot = rootCanvas:AddChildToCanvas(scrim)
    if sSlot and sSlot:IsValid() then
        pcall(function() sSlot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } }); sSlot:SetOffsets(makeMargin(0,0,0,0)) end)
    end

    local mainBorder = makeWidget(cls.Border, tree)
    applyRoundedBorder(mainBorder, COL.PANEL_BG, COL.BORDER_PANEL, 6.0, 1.5, 18, 16, 18, 14)
    local sizeBox = makeWidget(cls.SizeBox, tree)
    pcall(function() sizeBox:SetWidthOverride(920.0); sizeBox:SetHeightOverride(580.0) end)
    sizeBox:AddChild(mainBorder)

    local blurred = wrapWithBlur(tree, sizeBox, 9.0, 6.0)
    local wSlot = rootCanvas:AddChildToCanvas(blurred)
    if wSlot and wSlot:IsValid() then
        pcall(function()
            wSlot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } })
            wSlot:SetAlignment({ X = 0.5, Y = 0.5 }); wSlot:SetAutoSize(true); wSlot:SetPosition({ X = 0, Y = 0 })
        end)
    end

    local rootV = makeWidget(cls.VerticalBox, tree)
    mainBorder:AddChild(rootV)

    -- Header
    local hdrH = makeWidget(cls.HorizontalBox, tree)
    addVChild(rootV, hdrH, 10, 0)
    local tCol = makeWidget(cls.VerticalBox, tree)
    addHChild(hdrH, tCol, 12, 1, 2)
    headerTitleTxt = makeText(tree, "СТАНЦИЯ", 18, COL.TEXT_BRIGHT, false)
    headerSubTxt   = makeText(tree, "", 11, COL.GOLD, false)
    addVChild(tCol, headerTitleTxt, 2, 0)
    addVChild(tCol, headerSubTxt, 0, 0)
    local closeBtn = makeSimpleButton(tree, "Закрыть (Esc)", 12, "danger", function()
        if callbacks.onClose then callbacks.onClose() end
    end)
    addHChild(hdrH, closeBtn, 0, 0, 2)

    local div = makeWidget(cls.Border, tree); pcall(function() div:SetBrushColor(COL.BORDER_PANEL) end)
    local divB = makeWidget(cls.SizeBox, tree); pcall(function() divB:SetHeightOverride(1.5) end); divB:AddChild(div)
    addVChild(rootV, divB, 12, 0)

    -- 2-Column Body: Left Recipes | Right Details & Craft
    local bodyH = makeWidget(cls.HorizontalBox, tree)
    addVChild(rootV, bodyH, 10, 1)

    local leftCard = makeWidget(cls.Border, tree)
    applyRoundedBorder(leftCard, COL.CARD_BG, COL.BORDER_CARD, 4.0, 1.0, 12, 10, 12, 10)
    addHChild(bodyH, leftCard, 12, 1, 0)
    local leftV = makeWidget(cls.VerticalBox, tree)
    leftCard:AddChild(leftV)
    addVChild(leftV, makeText(tree, "РЕЦЕПТЫ СТАНКА", 11, COL.TEXT_SECTION, false), 8, 0)

    for i = 1, 6 do
        local btn = makeWidget(cls.Button, tree)
        local col = makeWidget(cls.VerticalBox, tree)
        local tt  = makeText(tree, "", 13, COL.TEXT_BRIGHT, false)
        local st  = makeText(tree, "", 10.5, COL.TEXT_MUTED, false)
        addVChild(col, tt, 2, 0); addVChild(col, st, 0, 0)
        local sl = btn:AddChild(col)
        if sl and sl:IsValid() then pcall(function() sl:SetHorizontalAlignment(0); sl:SetVerticalAlignment(2) end) end
        local rec = { recId = nil, btn = btn, titleTxt = tt, subTxt = st }
        local be = {
            btn = btn, labelTxt = tt, lastVariant = nil, wasPressed = false, lastClick = 0.0,
            onClick = function() if rec.recId then selectedRecId = rec.recId; M.refresh() end end,
        }
        rec.btnEntry = be
        applyButtonVariant(be, "default")
        buttons[#buttons + 1] = be
        recipeSlots[i] = rec
        addVChild(leftV, btn, 7, 0)
    end

    -- Right Panel (360 px)
    local rightCard = makeWidget(cls.Border, tree)
    applyRoundedBorder(rightCard, COL.CARD_BG, COL.BORDER_CARD, 4.0, 1.0, 14, 12, 14, 12)
    local rBox = makeWidget(cls.SizeBox, tree)
    pcall(function() rBox:SetWidthOverride(360.0) end)
    rBox:AddChild(rightCard)
    addHChild(bodyH, rBox, 0, 0, 0)

    local rV = makeWidget(cls.VerticalBox, tree)
    rightCard:AddChild(rV)
    detNameTxt = makeText(tree, "", 16, COL.GOLD, true)
    detMetaTxt = makeText(tree, "", 11, COL.TEXT_SECTION, false)
    addVChild(rV, detNameTxt, 3, 0)
    addVChild(rV, detMetaTxt, 12, 0)

    local inCard = makeWidget(cls.Border, tree)
    applyRoundedBorder(inCard, COL.WELL_BG, COL.BORDER_CARD, 4.0, 1.0, 10, 8, 10, 8)
    local inV = makeWidget(cls.VerticalBox, tree); inCard:AddChild(inV)
    addVChild(inV, makeText(tree, "ТРЕБУЕТСЯ СО СКЛАДА", 10, COL.TEXT_SECTION, false), 5, 0)
    for k = 1, 4 do
        local t = makeText(tree, "", 12, COL.TEXT_MAIN, false)
        detInputTxts[k] = t; addVChild(inV, t, 3, 0)
    end
    addVChild(rV, inCard, 10, 0)

    local outCard = makeWidget(cls.Border, tree)
    applyRoundedBorder(outCard, COL.GOLD_TINT_BG, COL.GOLD_DIM, 4.0, 1.0, 10, 8, 10, 8)
    local outV = makeWidget(cls.VerticalBox, tree); outCard:AddChild(outV)
    addVChild(outV, makeText(tree, "РЕЗУЛЬТАТ ПРОИЗВОДСТВА", 10, COL.GOLD, false), 5, 0)
    for k = 1, 3 do
        local t = makeText(tree, "", 12, COL.TEXT_BRIGHT, false)
        detOutputTxts[k] = t; addVChild(outV, t, 2, 0)
    end
    addVChild(rV, outCard, 10, 0)

    addVChild(rV, makeWidget(cls.Spacer, tree), 0, 1)
    detStatusTxt = makeText(tree, "", 11, COL.TEXT_MUTED, true)
    addVChild(rV, detStatusTxt, 6, 0)

    local cBtn, cEntry = makeSimpleButton(tree, "ПРОИЗВЕСТИ", 13, "outline", function()
        if not selectedRecId or not recipesMod or not storageMod then return end
        local inv = storageMod.getAll()
        local unl = researchMod and researchMod.getUnlockedMap() or {}
        local can, reason = recipesMod.canCraft(selectedRecId, inv, unl)
        if not can then
            if toastTxt and toastTxt:IsValid() then pcall(function() toastTxt:SetText(FText(reason)) end) end
            return
        end
        local r = recipesMod.getRecipe(selectedRecId)
        local ok, err = storageMod.consumeItems(r.inputs)
        if not ok then
            if toastTxt and toastTxt:IsValid() then pcall(function() toastTxt:SetText(FText(err)) end) end
            return
        end
        for _, out in ipairs(r.outputs) do
            storageMod.addItem(out.id, out.count)
        end
        if toastTxt and toastTxt:IsValid() then
            pcall(function() toastTxt:SetText(FText("Произведено и отправлено на склад: " .. r.name)) end)
        end
        M.refresh()
    end)
    craftBtnEntry = cEntry
    addVChild(rV, cBtn, 0, 0)

    toastTxt = makeText(tree, "Выберите рецепт слева. Ресурсы берутся со Склада ресурсов.", 11, COL.TEXT_MUTED, false)
    addVChild(rootV, toastTxt, 0, 0)
    return true
end

function M.init(opts)
    opts = opts or {}
    recipesMod  = opts.recipes
    researchMod = opts.research
    storageMod  = opts.storage
    callbacks   = opts.callbacks or {}
end

function M.destroy()
    pcall(function() if rootWidget and rootWidget:IsValid() then rootWidget:RemoveFromParent() end end)
    rootWidget = nil; ownedWorldAddr = nil; ownedPcAddr = nil; isOpen = false
    buttons = {}; recipeSlots = {}; detInputTxts = {}; detOutputTxts = {}; craftBtnEntry = nil
end

function M.ensureWidget(pc, world)
    if not pc or not pc:IsValid() or not world or not world:IsValid() then return false end
    local wAddr, pAddr = world:GetAddress(), pc:GetAddress()
    if rootWidget and rootWidget:IsValid() and ownedWorldAddr == wAddr and ownedPcAddr == pAddr then return true end
    M.destroy()
    local cls = ensureClasses()
    if not cls.WBL or not cls.WBL:IsValid() then return false end
    local ok, w = pcall(function() return cls.WBL:Create(world, cls.UserWidget, pc) end)
    if not ok or not w or not w:IsValid() then return false end
    if not buildTree(w) then return false end
    w:AddToViewport(455)
    w:SetVisibility(1)
    rootWidget = w; ownedWorldAddr = wAddr; ownedPcAddr = pAddr
    return true
end

function M.isOpen() return isOpen end

function M.openStation(pc, world, stationId)
    if not M.ensureWidget(pc, world) then return false end
    local cls = ensureClasses()
    activeStation = stationId or "simple_smelter"
    selectedRecId = nil
    isOpen = true
    pcall(function() rootWidget:SetVisibility(0) end)
    M.refresh()
    pcall(function() pc.bShowMouseCursor = true end)
    pcall(function() cls.WBL:SetInputMode_GameAndUIEx(pc, rootWidget, 0, false, false) end)
    return true
end

function M.close(pc, fromEsc)
    if not isOpen then return end
    isOpen = false
    if rootWidget and rootWidget:IsValid() then pcall(function() rootWidget:SetVisibility(1) end) end
    if not fromEsc and pc and pc:IsValid() then
        local cls = ensureClasses()
        pcall(function() pc.bShowMouseCursor = false end)
        pcall(function() cls.WBL:SetInputMode_GameOnly(pc, false) end)
        pcall(function() cls.WBL:SetFocusToGameViewport() end)
        pcall(function() pc:ResetIgnoreInputFlags() end)
    end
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
                if e.onClick then pcall(e.onClick) end
            end
            e.wasPressed = isDown
        end
    end
end

return M
