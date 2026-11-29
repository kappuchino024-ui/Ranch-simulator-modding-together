-- RanchAutomation Stage 2 — Native UMG Resource Storage Rack UI (Ranch Simulator Native Style)
-- Opens when pressing [E] near SM_ResourceStorage: shows all stored ores/ingots/parts,
-- absorbs nearby dropped props into the rack, and lets you add/remove items used by Research & Crafting.

local M = {}

local COL = {
    TRANSPARENT   = { R = 0.0,    G = 0.0,    B = 0.0,    A = 0.0  },
    WHITE         = { R = 1.0,    G = 1.0,    B = 1.0,    A = 1.0  },
    SCRIM_BG      = { R = 0.0,    G = 0.0,    B = 0.0,    A = 0.34 },
    PANEL_BG      = { R = 0.0110, G = 0.0165, B = 0.0245, A = 0.88 },
    CARD_BG       = { R = 0.0065, G = 0.0102, B = 0.0158, A = 0.84 },
    WELL_BG       = { R = 0.0040, G = 0.0065, B = 0.0105, A = 0.92 },
    BORDER_PANEL  = { R = 0.0409, G = 0.0561, B = 0.0823, A = 0.92 },
    BORDER_CARD   = { R = 0.0280, G = 0.0360, B = 0.0520, A = 0.78 },
    GOLD          = { R = 0.6939, G = 0.6308, B = 0.3185, A = 1.0  },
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
        borderH = COL.GOLD, borderP = COL.GOLD, borderW = 1.0, radius = 3.0, text = COL.TEXT_MAIN,
    },
    outline = {
        fillN = { R = 0.0130, G = 0.0185, B = 0.0280, A = 0.94 },
        fillH = { R = 0.0240, G = 0.0320, B = 0.0480, A = 0.98 },
        fillP = { R = 0.0080, G = 0.0110, B = 0.0170, A = 0.98 },
        borderN = { R = 0.2120, G = 0.2380, B = 0.2790, A = 0.92 },
        borderH = COL.GOLD, borderP = COL.GOLD, borderW = 1.2, radius = 3.0, text = COL.TEXT_BRIGHT,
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
}

-- Ordered display list of key Stage 1-3 resources in the Storage Rack
local DISPLAY_ITEMS = {
    "scrap_metal", "iron_ore", "coal", "limestone", "silica_sand",
    "copper_ore", "sulfur", "mineral_salt", "quartz", "lithium_ore",
    "iron_ingot", "steel_ingot", "copper_ingot", "glass_sheet",
    "gears_parts", "copper_wire", "electric_motor", "ind_plastic",
    "rubber_belt", "silicon_wafer", "battery_cell", "microchip",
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
local function makeText(tree, str, fontSize, color)
    local cls = ensureClasses()
    local txt = makeWidget(cls.TextBlock, tree)
    pcall(function() txt:SetText(FText(str or "")) end)
    pcall(function() local f = txt.Font; f.Size = fontSize or 12; txt:SetFont(f) end)
    pcall(function() txt:SetColorAndOpacity(slateColor(color or COL.TEXT_MAIN)) end)
    return txt
end

local function applyRoundedBorder(border, fillCol, borderCol, radius, bw, pl, pt, pr, pb)
    pcall(function()
        local br = border.Background
        br.DrawAs = 4; pcall(function() br.ResourceObject = nil end)
        br.TintColor = slateColor(fillCol)
        br.OutlineSettings.CornerRadii = { X = radius, Y = radius, Z = radius, W = radius }
        br.OutlineSettings.RoundingType = 0; br.OutlineSettings.Width = bw or 1.0
        br.OutlineSettings.Color = slateColor(borderCol); br.OutlineSettings.bUseBrushTransparency = false
        border:SetBrush(br); border:SetBrushColor(COL.WHITE); border:SetPadding(makeMargin(pl, pt, pr, pb))
    end)
end

local function wrapWithBlur(tree, child, strength, radius)
    local cls = ensureClasses()
    if not cls.BackgroundBlur or not cls.BackgroundBlur:IsValid() then return child end
    local blur = makeWidget(cls.BackgroundBlur, tree)
    if not blur or not blur:IsValid() then return child end
    pcall(function()
        blur:SetBlurStrength(strength or 9.0); blur:SetApplyAlphaToBlur(true)
        blur:SetCornerRadius({ X = radius, Y = radius, Z = radius, W = radius })
        blur:SetHorizontalAlignment(0); blur:SetVerticalAlignment(0); blur:SetPadding(makeMargin(0,0,0,0))
    end)
    local sl = blur:AddChild(child)
    if sl and sl:IsValid() then pcall(function() sl:SetHorizontalAlignment(0); sl:SetVerticalAlignment(0); sl:SetPadding(makeMargin(0,0,0,0)) end) end
    return blur
end

local function addV(vb, ch, pb, fill)
    local sl = vb:AddChildToVerticalBox(ch)
    if sl and sl:IsValid() then pcall(function() sl:SetPadding(makeMargin(0,0,0,pb or 0)); sl:SetHorizontalAlignment(0); if fill==1 then sl:SetSize({SizeRule=1,Value=1.0}) end end) end
end
local function addH(hb, ch, pr, fill, va)
    local sl = hb:AddChildToHorizontalBox(ch)
    if sl and sl:IsValid() then pcall(function() sl:SetPadding(makeMargin(0,0,pr or 0,0)); sl:SetVerticalAlignment(va or 0); if fill==1 then sl:SetSize({SizeRule=1,Value=1.0}) end end) end
end

local storageMod, recipesMod, callbacks = nil, nil, {}
local rootWidget, ownedWorldAddr, ownedPcAddr, isOpen = nil, nil, nil, false
local buttons = {}
local itemRows = {} -- { id, countTxt }
local headerTotalTxt, toastTxt = nil, nil

local function makeBtn(tree, label, fs, vName, onClick)
    local cls = ensureClasses()
    local btn = makeWidget(cls.Button, tree)
    local txt = makeText(tree, label, fs or 11, COL.TEXT_MAIN)
    pcall(function() txt:SetJustification(1) end)
    local sl = btn:AddChild(txt)
    if sl and sl:IsValid() then pcall(function() sl:SetHorizontalAlignment(0); sl:SetVerticalAlignment(2) end) end
    local v = VARIANTS[vName or "default"] or VARIANTS.default
    pcall(function()
        btn:SetBackgroundColor(COL.WHITE)
        local st = btn.WidgetStyle
        for _, s in ipairs({{k="Normal",f=v.fillN,b=v.borderN},{k="Hovered",f=v.fillH,b=v.borderH},{k="Pressed",f=v.fillP,b=v.borderP}}) do
            local br = st[s.k]; br.DrawAs = 4; pcall(function() br.ResourceObject = nil end)
            br.TintColor = slateColor(s.f); br.OutlineSettings.CornerRadii = {X=v.radius,Y=v.radius,Z=v.radius,W=v.radius}
            br.OutlineSettings.RoundingType = 0; br.OutlineSettings.Width = v.borderW; br.OutlineSettings.Color = slateColor(s.b)
            br.OutlineSettings.bUseBrushTransparency = false
        end
        st.NormalPadding = makeMargin(8, 4, 8, 4); st.PressedPadding = makeMargin(8, 5, 8, 3)
        btn:SetStyle(st)
        txt:SetColorAndOpacity(slateColor(v.text))
    end)
    buttons[#buttons + 1] = { btn = btn, onClick = onClick, wasPressed = false, lastClick = 0.0 }
    return btn
end

function M.refresh()
    if not rootWidget or not rootWidget:IsValid() or not storageMod then return end
    if headerTotalTxt and headerTotalTxt:IsValid() then
        pcall(function() headerTotalTxt:SetText(FText("Всего на складе: " .. storageMod.getTotalCount() .. " шт.  (доступно для Инженерного стола и станков)")) end)
    end
    for _, row in ipairs(itemRows) do
        local cnt = storageMod.getCount(row.id)
        pcall(function()
            row.countTxt:SetText(FText(tostring(cnt)))
            row.countTxt:SetColorAndOpacity(slateColor(cnt > 0 and COL.GOLD or COL.TEXT_MUTED))
        end)
    end
end

function M.setToast(msg)
    if toastTxt and toastTxt:IsValid() then pcall(function() toastTxt:SetText(FText(msg or "")) end) end
end

local function buildTree(widget)
    local cls = ensureClasses()
    local tree = widget.WidgetTree
    if not tree or not tree:IsValid() then return false end
    local rootCanvas = tree.RootWidget
    if not rootCanvas or not rootCanvas:IsValid() or not rootCanvas:IsA(cls.CanvasPanel) then
        rootCanvas = makeWidget(cls.CanvasPanel, tree); tree.RootWidget = rootCanvas
    end

    local scrim = makeWidget(cls.Border, tree); pcall(function() scrim:SetBrushColor(COL.SCRIM_BG) end)
    local ss = rootCanvas:AddChildToCanvas(scrim)
    if ss and ss:IsValid() then pcall(function() ss:SetAnchors({Minimum={X=0,Y=0},Maximum={X=1,Y=1}}); ss:SetOffsets(makeMargin(0,0,0,0)) end) end

    local panel = makeWidget(cls.Border, tree)
    applyRoundedBorder(panel, COL.PANEL_BG, COL.BORDER_PANEL, 6.0, 1.5, 18, 16, 18, 14)
    local sb = makeWidget(cls.SizeBox, tree); pcall(function() sb:SetWidthOverride(980.0); sb:SetHeightOverride(660.0) end)
    sb:AddChild(panel)
    local bl = wrapWithBlur(tree, sb, 9.0, 6.0)
    local ws = rootCanvas:AddChildToCanvas(bl)
    if ws and ws:IsValid() then pcall(function() ws:SetAnchors({Minimum={X=0.5,Y=0.5},Maximum={X=0.5,Y=0.5}}); ws:SetAlignment({X=0.5,Y=0.5}); ws:SetAutoSize(true); ws:SetPosition({X=0,Y=0}) end) end

    local rootV = makeWidget(cls.VerticalBox, tree); panel:AddChild(rootV)

    -- Header
    local hdr = makeWidget(cls.HorizontalBox, tree); addV(rootV, hdr, 10, 0)
    local tc = makeWidget(cls.VerticalBox, tree); addH(hdr, tc, 12, 1, 2)
    addV(tc, makeText(tree, "СКЛАД РЕСУРСОВ  —  СНАБЖЕНИЕ ИНЖЕНЕРНОГО СТОЛА", 17, COL.TEXT_BRIGHT), 2, 0)
    headerTotalTxt = makeText(tree, "", 11, COL.GOLD); addV(tc, headerTotalTxt, 0, 0)
    addH(hdr, makeBtn(tree, "Собрать предметы рядом", 11, "outline", function()
        if callbacks.onAbsorbNearby then
            local msg = callbacks.onAbsorbNearby()
            if msg then M.setToast(msg) end
        end
        M.refresh()
    end), 10, 0, 2)
    addH(hdr, makeBtn(tree, "Закрыть (Esc)", 11, "danger", function()
        if callbacks.onClose then callbacks.onClose() end
    end), 0, 0, 2)

    local div = makeWidget(cls.Border, tree); pcall(function() div:SetBrushColor(COL.BORDER_PANEL) end)
    local divB = makeWidget(cls.SizeBox, tree); pcall(function() divB:SetHeightOverride(1.5) end); divB:AddChild(div)
    addV(rootV, divB, 10, 0)

    -- 2-Column Resource Grid (11 rows x 2 columns = 22 resources)
    local gridH = makeWidget(cls.HorizontalBox, tree); addV(rootV, gridH, 10, 1)
    local cols = { makeWidget(cls.VerticalBox, tree), makeWidget(cls.VerticalBox, tree) }
    for cIdx = 1, 2 do
        local cCard = makeWidget(cls.Border, tree)
        applyRoundedBorder(cCard, COL.CARD_BG, COL.BORDER_CARD, 4.0, 1.0, 10, 8, 10, 8)
        cCard:AddChild(cols[cIdx])
        addH(gridH, cCard, cIdx == 1 and 10 or 0, 1, 0)
    end

    for idx, itemId in ipairs(DISPLAY_ITEMS) do
        local colV = (idx <= 11) and cols[1] or cols[2]
        local rowB = makeWidget(cls.Border, tree)
        applyRoundedBorder(rowB, COL.WELL_BG, COL.BORDER_CARD, 3.0, 1.0, 8, 4, 8, 4)
        local rowH = makeWidget(cls.HorizontalBox, tree); rowB:AddChild(rowH)

        local iName = (recipesMod and recipesMod.getItemName) and recipesMod.getItemName(itemId) or itemId
        addH(rowH, makeText(tree, iName, 12, COL.TEXT_BRIGHT), 8, 1, 2)
        local cTxt = makeText(tree, "0", 13, COL.GOLD)
        local cBox = makeWidget(cls.SizeBox, tree); pcall(function() cBox:SetWidthOverride(38.0) end); cBox:AddChild(cTxt)
        addH(rowH, cBox, 6, 0, 2)

        local myId = itemId
        addH(rowH, makeBtn(tree, "-1", 10, "default", function() storageMod.removeItem(myId, 1); M.refresh() end), 4, 0, 2)
        addH(rowH, makeBtn(tree, "+1", 10, "default", function() storageMod.addItem(myId, 1); M.refresh() end), 4, 0, 2)
        addH(rowH, makeBtn(tree, "+5", 10, "outline", function() storageMod.addItem(myId, 5); M.refresh() end), 0, 0, 2)

        itemRows[#itemRows + 1] = { id = itemId, countTxt = cTxt }
        addV(colV, rowB, 4, 0)
    end

    toastTxt = makeText(tree, "Положите слитки/детали рядом со складом и нажмите [Собрать предметы рядом] или добавляйте вручную.", 11, COL.TEXT_MUTED)
    addV(rootV, toastTxt, 0, 0)
    return true
end

function M.init(opts)
    opts = opts or {}
    storageMod = opts.storage; recipesMod = opts.recipes; callbacks = opts.callbacks or {}
end

function M.destroy()
    pcall(function() if rootWidget and rootWidget:IsValid() then rootWidget:RemoveFromParent() end end)
    rootWidget = nil; ownedWorldAddr = nil; ownedPcAddr = nil; isOpen = false; buttons = {}; itemRows = {}
end

function M.ensureWidget(pc, world)
    if not pc or not pc:IsValid() or not world or not world:IsValid() then return false end
    local wa, pa = world:GetAddress(), pc:GetAddress()
    if rootWidget and rootWidget:IsValid() and ownedWorldAddr == wa and ownedPcAddr == pa then return true end
    M.destroy()
    local cls = ensureClasses()
    if not cls.WBL or not cls.WBL:IsValid() then return false end
    local ok, w = pcall(function() return cls.WBL:Create(world, cls.UserWidget, pc) end)
    if not ok or not w or not w:IsValid() then return false end
    if not buildTree(w) then return false end
    w:AddToViewport(456); w:SetVisibility(1)
    rootWidget = w; ownedWorldAddr = wa; ownedPcAddr = pa
    return true
end

function M.isOpen() return isOpen end

function M.open(pc, world, initialToast)
    if not M.ensureWidget(pc, world) then return false end
    local cls = ensureClasses()
    isOpen = true
    pcall(function() rootWidget:SetVisibility(0) end)
    M.refresh()
    if initialToast then M.setToast(initialToast) end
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
            if isDown and not e.wasPressed and (now - e.lastClick) >= 0.16 then
                e.lastClick = now
                if e.onClick then pcall(e.onClick) end
            end
            e.wasPressed = isDown
        end
    end
end

return M
