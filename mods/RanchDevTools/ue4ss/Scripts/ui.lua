-- RanchDevTools v1.0 — Native In-Game UMG Interface
-- Builds sleek dark-glass menu (WBP_DevToolsMenu_C) and HUD badge (WBP_DevToolsHUD_C).

local M = {}

local MENU_CLASS_PATH = "/Game/Mods/RanchDevTools/WBP_DevToolsMenu.WBP_DevToolsMenu_C"
local HUD_CLASS_PATH  = "/Game/Mods/RanchDevTools/WBP_DevToolsHUD.WBP_DevToolsHUD_C"
local TEX_PANEL_PATH  = "/Game/Mods/RanchDevTools/T_DevPanelBg.T_DevPanelBg"
local TEX_CARD_PATH   = "/Game/Mods/RanchDevTools/T_DevCardBg.T_DevCardBg"
local TEX_BTN_PATH    = "/Game/Mods/RanchDevTools/T_DevBtnBg.T_DevBtnBg"
local TEX_HUD_PATH    = "/Game/Mods/RanchDevTools/T_DevHudBg.T_DevHudBg"

-- Color palette (RGBA floats)
local COL = {
    TRANSPARENT = { R = 0.0,  G = 0.0,  B = 0.0,  A = 0.0  },
    PANEL_BG    = { R = 0.08, G = 0.10, B = 0.14, A = 0.96 },
    CARD_BG     = { R = 0.12, G = 0.14, B = 0.20, A = 0.94 },
    HUD_BG      = { R = 0.06, G = 0.08, B = 0.12, A = 0.88 },
    WHITE       = { R = 1.0,  G = 1.0,  B = 1.0,  A = 1.0  },
    TEXT_MAIN   = { R = 0.92, G = 0.94, B = 0.98, A = 1.0  },
    TEXT_MUTED  = { R = 0.62, G = 0.68, B = 0.80, A = 1.0  },
    TEXT_ACCENT = { R = 0.42, G = 0.72, B = 1.0,  A = 1.0  },
    TEXT_GREEN  = { R = 0.40, G = 0.90, B = 0.55, A = 1.0  },
    TEXT_RED    = { R = 0.96, G = 0.42, B = 0.42, A = 1.0  },
    BTN_SLATE   = { R = 0.18, G = 0.21, B = 0.29, A = 1.0  },
    BTN_BLUE    = { R = 0.22, G = 0.45, B = 0.82, A = 1.0  },
    BTN_GREEN   = { R = 0.17, G = 0.58, B = 0.34, A = 1.0  },
    BTN_RED     = { R = 0.68, G = 0.20, B = 0.22, A = 1.0  },
    BTN_AMBER   = { R = 0.72, G = 0.48, B = 0.14, A = 1.0  },
}

local function slateColor(c)
    return { SpecifiedColor = c, ColorUseRule = 0 }
end

local function loadAssetBlocking(assetPath)
    local obj = StaticFindObject(assetPath)
    if obj and obj:IsValid() then return obj end
    local ok, loaded = pcall(function()
        local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if not ksl or not ksl:IsValid() then return nil end
        local sp = ksl:MakeSoftObjectPath(assetPath)
        local sr = ksl:Conv_SoftObjPathToSoftObjRef(sp)
        return ksl:LoadAsset_Blocking(sr)
    end)
    if ok and loaded and loaded:IsValid() then return loaded end
    return nil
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
        CanvasPanel   = StaticFindObject("/Script/UMG.CanvasPanel"),
        VerticalBox   = StaticFindObject("/Script/UMG.VerticalBox"),
        HorizontalBox = StaticFindObject("/Script/UMG.HorizontalBox"),
        Border        = StaticFindObject("/Script/UMG.Border"),
        Button        = StaticFindObject("/Script/UMG.Button"),
        TextBlock     = StaticFindObject("/Script/UMG.TextBlock"),
        EditableText  = StaticFindObject("/Script/UMG.EditableTextBox"),
        Spacer        = StaticFindObject("/Script/UMG.Spacer"),
        UserWidget    = StaticFindObject("/Script/UMG.UserWidget"),
        WBL           = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"),
    }
    return C
end

-- Module state
local menuWidget = nil
local hudWidget = nil
local ownedWorldAddr = nil
local ownedPcAddr = nil
local menuOpen = false
local activeTab = 1

local buttons = {} -- { btn, onClick, getColor, labelTxt, getText, wasPressed, lastClick }
local tabButtons = {}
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
local spawnerPage = 1
local filteredCatalog = {}
local fullCatalog = {}

local texPanel, texCard, texBtn, texHud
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

local function makeSpacer(tree, w, h)
    local cls = ensureClasses()
    local sp = makeWidget(cls.Spacer, tree)
    pcall(function() sp:SetSize({ X = w or 8, Y = h or 8 }) end)
    return sp
end

local function makeCard(tree, pad)
    local cls = ensureClasses()
    local border = makeWidget(cls.Border, tree)
    pcall(function()
        if texCard and texCard:IsValid() then
            border:SetBrushFromTexture(texCard)
            border:SetBrushColor(COL.WHITE)
        else
            border:SetBrushColor(COL.CARD_BG)
        end
        local p = pad or 10
        border:SetPadding({ Left = p, Top = p, Right = p, Bottom = p })
    end)
    return border
end

local function applyBtnTexture(btn)
    if not texBtn or not texBtn:IsValid() then return end
    pcall(function()
        local st = btn.WidgetStyle
        local margin = { Left = 0.25, Top = 0.25, Right = 0.25, Bottom = 0.25 }
        for _, key in ipairs({ "Normal", "Hovered", "Pressed" }) do
            local br = st[key]
            br.ResourceObject = texBtn
            br.DrawAs = 1 -- Box 9-slice
            br.Margin = margin
            br.ImageSize = { X = 256, Y = 64 }
        end
        btn:SetStyle(st)
    end)
end

local function makeButton(tree, label, fontSize, onClick, getColor, getText)
    local cls = ensureClasses()
    local btn = makeWidget(cls.Button, tree)
    applyBtnTexture(btn)
    local initCol = getColor and getColor() or COL.BTN_SLATE
    pcall(function() btn:SetBackgroundColor(initCol) end)

    local txt = makeText(tree, getText and getText() or label, fontSize or 13, COL.WHITE, false)
    pcall(function() txt:SetJustification(1) end) -- Center
    btn:AddChild(txt)

    local entry = {
        btn = btn,
        labelTxt = txt,
        onClick = onClick,
        getColor = getColor,
        getText = getText,
        wasPressed = false,
        lastClick = 0,
    }
    buttons[#buttons + 1] = entry
    return btn, txt, entry
end

local function addVChild(vbox, child, padBottom, fillWeight)
    local slot = vbox:AddChildToVerticalBox(child)
    if slot and slot:IsValid() then
        pcall(function()
            slot:SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = padBottom or 6 })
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

local function addHChild(hbox, child, padRight, fillWeight)
    local slot = hbox:AddChildToHorizontalBox(child)
    if slot and slot:IsValid() then
        pcall(function()
            slot:SetPadding({ Left = 0, Top = 0, Right = padRight or 8, Bottom = 0 })
            slot:SetVerticalAlignment(0) -- Fill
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

local function makeSection(tree, parentVBox, title)
    local card = makeCard(tree, 10)
    local col = makeCol(tree)
    card:AddChild(col)
    local hdr = makeText(tree, title, 14, COL.TEXT_ACCENT, false)
    addVChild(col, hdr, 8, 0)
    addVChild(parentVBox, card, 10, 0)
    return col
end

local function makeToggleRow(tree, parentVBox, labelA, onA, colA, txtA, labelB, onB, colB, txtB)
    local row = makeRow(tree)
    local b1 = makeButton(tree, labelA, 13, onA, colA, txtA)
    addHChild(row, b1, 8, 1.0)
    if labelB then
        local b2 = makeButton(tree, labelB, 13, onB, colB, txtB)
        addHChild(row, b2, 0, 1.0)
    end
    addVChild(parentVBox, row, 6, 0)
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

function M.refreshVisuals()
    if not menuWidget or not menuWidget:IsValid() then return end
    for i = 1, #tabPanels do
        local p = tabPanels[i]
        if p and p:IsValid() then
            p:SetVisibility(i == activeTab and 0 or 1)
        end
    end
    for i = 1, #buttons do
        local e = buttons[i]
        if e.btn and e.btn:IsValid() then
            if e.getColor then
                pcall(function() e.btn:SetBackgroundColor(e.getColor()) end)
            end
            if e.getText and e.labelTxt and e.labelTxt:IsValid() then
                pcall(function() e.labelTxt:SetText(FText(e.getText())) end)
            end
        end
    end
end

local function selectTab(idx)
    activeTab = idx
    M.refreshVisuals()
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

    -- Centered 900x600 Dark-Glass Container
    local mainPanel = makeWidget(cls.Border, tree)
    pcall(function()
        if texPanel and texPanel:IsValid() then
            mainPanel:SetBrushFromTexture(texPanel)
            mainPanel:SetBrushColor(COL.WHITE)
        else
            mainPanel:SetBrushColor(COL.PANEL_BG)
        end
        mainPanel:SetPadding({ Left = 16, Top = 14, Right = 16, Bottom = 14 })
    end)

    local panelSlot = rootCanvas:AddChildToCanvas(mainPanel)
    if panelSlot and panelSlot:IsValid() then
        pcall(function()
            panelSlot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } })
            panelSlot:SetAlignment({ X = 0.5, Y = 0.5 })
            panelSlot:SetSize({ X = 900, Y = 600 })
            panelSlot:SetPosition({ X = 0, Y = 0 })
        end)
    end

    local rootVBox = makeCol(tree)
    mainPanel:AddChild(rootVBox)

    -- 1. Header Bar
    local hdrRow = makeRow(tree)
    local titleTxt = makeText(tree, "RANCH DEV TOOLS  v1.3", 19, COL.TEXT_ACCENT, false)
    addHChild(hdrRow, titleTxt, 12, 1.0)
    local fixFocusBtn = makeButton(tree, "Сброс ввода", 12, function()
        if handlers.forceRestoreInput then handlers.forceRestoreInput() end
    end, function() return COL.BTN_AMBER end)
    addHChild(hdrRow, fixFocusBtn, 8, 0)
    local closeBtn = makeButton(tree, "Закрыть (F1)", 13, function()
        if handlers.onToggleMenu then handlers.onToggleMenu() end
    end, function() return COL.BTN_RED end)
    addHChild(hdrRow, closeBtn, 0, 0)
    addVChild(rootVBox, hdrRow, 10, 0)

    -- 2. Body: Sidebar (left) + Content (right)
    local bodyRow = makeRow(tree)
    local sideCard = makeCard(tree, 8)
    local sideCol = makeCol(tree)
    sideCard:AddChild(sideCol)
    addHChild(bodyRow, sideCard, 12, 0)

    local tabNames = {
        "1. Стройка",
        "2. Ластик",
        "3. Спавнер",
        "4. Мир и Время",
        "5. Игрок",
        "6. Инспектор",
    }
    tabButtons = {}
    for idx, tName in ipairs(tabNames) do
        local tb = makeButton(tree, tName, 14, function()
            selectTab(idx)
        end, function()
            return (activeTab == idx) and COL.BTN_BLUE or COL.BTN_SLATE
        end)
        addVChild(sideCol, tb, 6, 0)
        tabButtons[idx] = tb
    end

    local contentCard = makeCard(tree, 12)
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
            function() return handlers.getState().freeBuild and COL.BTN_GREEN or COL.BTN_SLATE end,
            function() return "Бесплатная стройка: " .. (handlers.getState().freeBuild and "ВКЛ" or "ВЫКЛ") end,
            "Авто-достройка чертежей",
            function() handlers.toggleAutoBuild() end,
            function() return handlers.getState().autoBuild and COL.BTN_GREEN or COL.BTN_SLATE end,
            function() return "Авто-достройка: " .. (handlers.getState().autoBuild and "ВКЛ" or "ВЫКЛ") end
        )
        local s2 = makeSection(tree, p, "Быстрые действия с чертежами")
        makeToggleRow(tree, s2,
            "Достроить под прицелом (F3)",
            function() handlers.instantBuildCrosshair() end,
            function() return COL.BTN_BLUE end,
            nil,
            "Достроить все вокруг (50 м)",
            function() handlers.instantBuildAll() end,
            function() return COL.BTN_AMBER end,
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
            function() return handlers.getState().eraserMode and COL.BTN_RED or COL.BTN_SLATE end,
            function() return "Режим ластика (F2): " .. (handlers.getState().eraserMode and "АКТИВЕН" or "ВЫКЛ") end
        )
        local s2 = makeSection(tree, p, "Разрешённые категории для удаления")
        makeToggleRow(tree, s2,
            "Постройки",
            function() handlers.toggleEraseFilter("buildings") end,
            function() return handlers.getState().eraseBuildings and COL.BTN_GREEN or COL.BTN_SLATE end,
            function() return "Постройки: " .. (handlers.getState().eraseBuildings and "ДА" or "НЕТ") end,
            "Предметы / Брёвна",
            function() handlers.toggleEraseFilter("items") end,
            function() return handlers.getState().eraseItems and COL.BTN_GREEN or COL.BTN_SLATE end,
            function() return "Предметы / Брёвна: " .. (handlers.getState().eraseItems and "ДА" or "НЕТ") end
        )
        makeToggleRow(tree, s2,
            "Транспорт",
            function() handlers.toggleEraseFilter("vehicles") end,
            function() return handlers.getState().eraseVehicles and COL.BTN_GREEN or COL.BTN_SLATE end,
            function() return "Транспорт: " .. (handlers.getState().eraseVehicles and "ДА" or "НЕТ") end,
            "Животные",
            function() handlers.toggleEraseFilter("animals") end,
            function() return handlers.getState().eraseAnimals and COL.BTN_GREEN or COL.BTN_SLATE end,
            function() return "Животные: " .. (handlers.getState().eraseAnimals and "ДА" or "НЕТ") end
        )
        local s3 = makeSection(tree, p, "Действия")
        makeToggleRow(tree, s3,
            "Удалить под прицелом (F2)",
            function() handlers.eraseTarget(true) end,
            function() return COL.BTN_RED end,
            nil,
            "Очистить брёвна/мусор (15 м)",
            function() handlers.cleanupLooseItems() end,
            function() return COL.BTN_AMBER end,
            nil
        )
        makeToggleRow(tree, s3,
            "Откатить удаление (Ctrl+Z) [0]",
            function() handlers.undoErase() end,
            function() return (handlers.getUndoCount() > 0) and COL.BTN_BLUE or COL.BTN_SLATE end,
            function() return string.format("Откатить удаление (Ctrl+Z) [%d]", handlers.getUndoCount()) end,
            nil, nil, nil, nil
        )
        local note = makeText(tree, "Защита мира включена всегда: землю, дороги, магазины, небо и игроков удалить нельзя.", 12, COL.TEXT_MUTED, true)
        addVChild(p, note, 4, 0)
    end

    -- TAB 3: Spawner
    do
        local p = createTabPanel(3)
        local topRow = makeRow(tree)
        spawnerSearchBox = makeWidget(cls.EditableText, tree)
        pcall(function()
            spawnerSearchBox:SetHintText(FText("Поиск по названию (например: wood, cow, saw, tractor)..."))
        end)
        addHChild(topRow, spawnerSearchBox, 8, 1.0)

        for _, q in ipairs({ 1, 5, 10 }) do
            local qb = makeButton(tree, "x" .. q, 13, function()
                spawnerQty = q
                M.refreshVisuals()
            end, function()
                return (spawnerQty == q) and COL.BTN_GREEN or COL.BTN_SLATE
            end)
            addHChild(topRow, qb, 4, 0)
        end
        addVChild(p, topRow, 6, 0)

        -- Category filter row
        local catRow = makeRow(tree)
        local cats = {
            { id = "All", label = "Все" },
            { id = "Hardware", label = "Магазин" },
            { id = "Animals", label = "Животные" },
            { id = "Materials", label = "Материалы" },
            { id = "Vehicles", label = "Авто" },
        }
        for _, cInfo in ipairs(cats) do
            local cb = makeButton(tree, cInfo.label, 12, function()
                spawnerCategory = cInfo.id
                spawnerPage = 1
                rebuildFilteredCatalog()
                M.refreshVisuals()
            end, function()
                return (spawnerCategory == cInfo.id) and COL.BTN_BLUE or COL.BTN_SLATE
            end)
            addHChild(catRow, cb, 6, 1.0)
        end
        addVChild(p, catRow, 8, 0)

        -- 10 reusable item rows
        spawnerRowButtons = {}
        for r = 1, 10 do
            local rowIdx = r
            local rb, rtxt = makeButton(tree, "...", 12, function()
                local item = spawnerRowEntries[rowIdx]
                if item then
                    handlers.spawnItem(item, spawnerQty)
                end
            end, function() return COL.BTN_SLATE end)
            pcall(function() rtxt:SetJustification(0) end) -- Left
            addVChild(p, rb, 3, 0)
            spawnerRowButtons[r] = { btn = rb, txt = rtxt }
        end

        -- Pagination row
        local navRow = makeRow(tree)
        local prevB = makeButton(tree, "< Назад", 12, function()
            if spawnerPage > 1 then
                spawnerPage = spawnerPage - 1
                rebuildFilteredCatalog()
            end
        end, function() return COL.BTN_SLATE end)
        addHChild(navRow, prevB, 8, 0)

        spawnerPageTxt = makeText(tree, "Стр. 1 / 1", 13, COL.TEXT_MUTED, false)
        pcall(function() spawnerPageTxt:SetJustification(1) end)
        addHChild(navRow, spawnerPageTxt, 8, 1.0)

        local nextB = makeButton(tree, "Вперёд >", 12, function()
            local total = math.max(1, math.ceil(#filteredCatalog / 10))
            if spawnerPage < total then
                spawnerPage = spawnerPage + 1
                rebuildFilteredCatalog()
            end
        end, function() return COL.BTN_SLATE end)
        addHChild(navRow, nextB, 0, 0)
        addVChild(p, navRow, 0, 0)

        rebuildFilteredCatalog()
    end

    -- TAB 4: World & Time
    do
        local p = createTabPanel(4)
        local s1 = makeSection(tree, p, "Экономика")
        local r1 = makeRow(tree)
        for _, amt in ipairs({ 1000, 50000, 500000 }) do
            local b = makeButton(tree, "+$" .. amt, 13, function()
                handlers.addMoney(amt)
            end, function() return COL.BTN_GREEN end)
            addHChild(r1, b, 6, 1.0)
        end
        addVChild(s1, r1, 2, 0)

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
            end, function() return COL.BTN_SLATE end)
            addHChild(r2, b, 6, 1.0)
        end
        local skipB = makeButton(tree, "+1 День", 12, function()
            handlers.skipDay()
        end, function() return COL.BTN_AMBER end)
        addHChild(r2, skipB, 0, 1.0)
        addVChild(s2, r2, 2, 0)

        local s3 = makeSection(tree, p, "Скорость времени (Time Dilation)")
        local r3 = makeRow(tree)
        for _, ts in ipairs({ 0.2, 1.0, 2.0, 5.0, 10.0 }) do
            local b = makeButton(tree, ts .. "x", 13, function()
                handlers.setTimeScale(ts)
            end, function()
                return (math.abs(handlers.getState().timeScale - ts) < 0.05) and COL.BTN_BLUE or COL.BTN_SLATE
            end)
            addHChild(r3, b, 6, 1.0)
        end
        addVChild(s3, r3, 2, 0)

        local s4 = makeSection(tree, p, "Погода")
        local r4 = makeRow(tree)
        local weathers = {
            { lbl = "Ясно",   preset = "Clear_Skies" },
            { lbl = "Облачно", preset = "Cloudy" },
            { lbl = "Дождь",  preset = "Rain" },
            { lbl = "Гроза",  preset = "Rain_Thunderstorm" },
            { lbl = "Снег",   preset = "Snow" },
        }
        for _, w in ipairs(weathers) do
            local b = makeButton(tree, w.lbl, 12, function()
                handlers.setWeather(w.preset, w.lbl)
            end, function() return COL.BTN_SLATE end)
            addHChild(r4, b, 6, 1.0)
        end
        addVChild(s4, r4, 2, 0)
    end

    -- TAB 5: Player & Teleports
    do
        local p = createTabPanel(5)
        local s1 = makeSection(tree, p, "Режимы игрока")
        makeToggleRow(tree, s1,
            "Полёт / NoClip (F4)",
            function() handlers.toggleFly() end,
            function() return handlers.getState().flyMode and COL.BTN_GREEN or COL.BTN_SLATE end,
            function() return "Полёт (F4 | Space↑ Ctrl↓): " .. (handlers.getState().flyMode and "ВКЛ" or "ВЫКЛ") end,
            "Бессмертие (GodMode)",
            function() handlers.toggleGod() end,
            function() return handlers.getState().godMode and COL.BTN_GREEN or COL.BTN_SLATE end,
            function() return "Бессмертие: " .. (handlers.getState().godMode and "ВКЛ" or "ВЫКЛ") end
        )
        makeToggleRow(tree, s1,
            "Беск. патроны",
            function() handlers.toggleInfAmmo() end,
            function() return handlers.getState().infAmmo and COL.BTN_GREEN or COL.BTN_SLATE end,
            function() return "Беск. патроны: " .. (handlers.getState().infAmmo and "ВКЛ" or "ВЫКЛ") end,
            "Заправить ближ. авто",
            function() handlers.refuelNearestVehicle() end,
            function() return COL.BTN_AMBER end,
            nil
        )

        local spdRow = makeRow(tree)
        for _, sp in ipairs({ 1.0, 2.0, 4.0 }) do
            local b = makeButton(tree, "Скорость " .. sp .. "x", 12, function()
                handlers.setSpeedMult(sp)
            end, function()
                return (math.abs(handlers.getState().speedMult - sp) < 0.05) and COL.BTN_BLUE or COL.BTN_SLATE
            end)
            addHChild(spdRow, b, 6, 1.0)
        end
        local tpAim = makeButton(tree, "ТП к прицелу", 12, function()
            handlers.teleportToCrosshair()
        end, function() return COL.BTN_BLUE end)
        addHChild(spdRow, tpAim, 0, 1.0)
        addVChild(s1, spdRow, 2, 0)

        local s2 = makeSection(tree, p, "Быстрые телепорты (локации)")
        local wpRow = makeRow(tree)
        local places = {
            { id = "ranch",    lbl = "Ранчо" },
            { id = "hardware", lbl = "Hardware Store" },
            { id = "animals",  lbl = "Маг. животных" },
            { id = "carshop",  lbl = "Автосалон" },
            { id = "gas",      lbl = "Заправка" },
        }
        for _, pl in ipairs(places) do
            local b = makeButton(tree, pl.lbl, 11, function()
                handlers.teleportLandmark(pl.id, pl.lbl)
            end, function() return COL.BTN_SLATE end)
            addHChild(wpRow, b, 5, 1.0)
        end
        addVChild(s2, wpRow, 6, 0)

        local custRow = makeRow(tree)
        for _, slotId in ipairs({ 1, 2 }) do
            local sb = makeButton(tree, "Сохр. Точку " .. slotId, 11, function()
                handlers.saveCustomWaypoint(slotId)
            end, function() return COL.BTN_AMBER end)
            addHChild(custRow, sb, 5, 1.0)
            local tb = makeButton(tree, "ТП Точка " .. slotId, 11, function()
                handlers.loadCustomWaypoint(slotId)
            end, function() return COL.BTN_BLUE end)
            addHChild(custRow, tb, 6, 1.0)
        end
        addVChild(s2, custRow, 2, 0)
    end

    -- TAB 6: Inspector & Hotkeys
    do
        local p = createTabPanel(6)
        local s1 = makeSection(tree, p, "Инспектор объектов под прицелом")
        makeToggleRow(tree, s1,
            "HUD-инспектор",
            function() handlers.toggleHudInspector() end,
            function() return handlers.getState().hudInspector and COL.BTN_GREEN or COL.BTN_SLATE end,
            function() return "HUD-инспектор: " .. (handlers.getState().hudInspector and "ВКЛ" or "ВЫКЛ") end,
            "Инспектировать сейчас (F5)",
            function() handlers.inspectTarget(true) end,
            function() return COL.BTN_BLUE end,
            nil
        )
        inspectorTxt = makeText(tree, "Наведи прицел на любой объект в мире и нажми F5 (или включи HUD-инспектор).", 12, COL.TEXT_MAIN, true)
        addVChild(s1, inspectorTxt, 6, 0)

        local s2 = makeSection(tree, p, "Горячие клавиши")
        local keysTxt = makeText(tree,
            "F1 (или Esc) — Открыть / закрыть это меню\n" ..
            "F2 — Уничтожить объект под прицелом (только при активном Ластике)\n" ..
            "Ctrl + Z — Откатить последнее удаление Ластика (до 25 объектов)\n" ..
            "F3 — Мгновенно достроить чертёж под прицелом\n" ..
            "F4 — Вкл / выкл Полёт (Space вверх, Left Ctrl вниз, Shift ускорение ×2)\n" ..
            "F5 — Инспектировать объект + записать в inspector_log.txt",
            12, COL.TEXT_MUTED, true
        )
        addVChild(s2, keysTxt, 2, 0)
    end

    -- 3. Bottom Toast Bar
    toastTxt = makeText(tree, "Готово. Все читы по умолчанию выключены (F1 — скрыть меню).", 12, COL.TEXT_GREEN, false)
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
    pcall(function()
        if texHud and texHud:IsValid() then
            pill:SetBrushFromTexture(texHud)
            pill:SetBrushColor(COL.WHITE)
        else
            pill:SetBrushColor(COL.HUD_BG)
        end
        pill:SetPadding({ Left = 14, Top = 7, Right = 14, Bottom = 7 })
    end)

    local slot = rootCanvas:AddChildToCanvas(pill)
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
    hudLine1Txt = makeText(tree, "", 13, COL.TEXT_ACCENT, false)
    pcall(function() hudLine1Txt:SetJustification(1) end)
    addVChild(col, hudLine1Txt, 2, 0)

    hudLine2Txt = makeText(tree, "", 12, COL.TEXT_MAIN, false)
    pcall(function() hudLine2Txt:SetJustification(1) end)
    addVChild(col, hudLine2Txt, 0, 0)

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
    menuWidget = nil
    hudWidget = nil
    ownedWorldAddr = nil
    ownedPcAddr = nil
    menuOpen = false
    buttons = {}
    tabButtons = {}
    tabPanels = {}
    toastTxt = nil
    hudLine1Txt = nil
    hudLine2Txt = nil
    inspectorTxt = nil
    spawnerSearchBox = nil
    spawnerPageTxt = nil
    spawnerRowButtons = {}
end

function M.ensureWidgets(pc, world)
    if not pc or not pc:IsValid() or not world or not world:IsValid() then return false end
    local wAddr = world:GetAddress()
    local pAddr = pc:GetAddress()
    if menuWidget and menuWidget:IsValid() and hudWidget and hudWidget:IsValid()
       and ownedWorldAddr == wAddr and ownedPcAddr == pAddr then
        return true
    end

    M.destroy()
    local cls = ensureClasses()
    if not cls.WBL or not cls.WBL:IsValid() or not cls.CanvasPanel then return false end

    texPanel = loadAssetBlocking(TEX_PANEL_PATH)
    texCard  = loadAssetBlocking(TEX_CARD_PATH)
    texBtn   = loadAssetBlocking(TEX_BTN_PATH)
    texHud   = loadAssetBlocking(TEX_HUD_PATH)

    local menuCls = loadClassBlocking(MENU_CLASS_PATH) or cls.UserWidget
    local hudCls  = loadClassBlocking(HUD_CLASS_PATH) or cls.UserWidget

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

return M
