-- RanchAutomation Stage 2 — Technology Research Tree (Tiers 1–3, 4 Branches)
-- Pure state module: zero writes to core mod files; exportState()/importState() ready for state.lua.

local M = {}

-- ============================================================================
-- 1. 4 LOGICAL RESEARCH BRANCHES
-- ============================================================================
M.BRANCHES = {
    {
        id    = "metallurgy",
        title = "Металлургия",
        full  = "Металлургия и Переработка",
        desc  = "Плавильные печи, сталь, стекло, механический верстак, нефтехимия и электроника.",
    },
    {
        id    = "tools_mining",
        title = "Инструменты",
        full  = "Инструменты и Добыча",
        desc  = "Усиленные кирки, автономные буровые установки и высокоскоростная добыча руд.",
    },
    {
        id    = "energy_logistics",
        title = "Энергия и Сеть",
        full  = "Энергетика и Логистика",
        desc  = "Генераторы, электросети, сплайновые трубы, конвейеры, батареи и транспортные дроны.",
    },
    {
        id    = "farm_automation",
        title = "Автоматизация",
        full  = "Автоматизация ранчо",
        desc  = "Роборуки Тиров 1–3, сборщики яиц, портальный кран FarmBot, авто-курятник и агродрон.",
    },
}

-- ============================================================================
-- 2. RESEARCH NODES (TIERS 1–3)
-- ============================================================================
M.NODES = {
    -- -------------------- BRANCH 1: METALLURGY --------------------
    {
        id          = "tech_mech_workbench",
        branch      = "metallurgy",
        tier        = 1,
        title       = "Механический верстак",
        desc        = "Тяжёлая станина с прессом и наковальней для изготовления шестерён, труб и проволоки.",
        prereqs     = {},
        costMoney   = 250,
        costItems   = { { id = "iron_ingot", count = 4 }, { id = "scrap_metal", count = 6 } },
        unlocksText = "Станок: Механический верстак; рецепты: Шестерни, Медная проволока",
    },
    {
        id          = "tech_adv_smelter",
        branch      = "metallurgy",
        tier        = 1,
        title       = "Улучшенная печь",
        desc        = "Высокотемпературная печь на угле или электричестве для выплавки меди и сложных сплавов.",
        prereqs     = {},
        costMoney   = 400,
        costItems   = { { id = "iron_ingot", count = 6 }, { id = "coal", count = 6 } },
        unlocksText = "Станок: Улучшенная печь; рецепт: Медный слиток",
    },
    {
        id          = "tech_steel_glass",
        branch      = "metallurgy",
        tier        = 2,
        title       = "Сталь и листовое стекло",
        desc        = "Технология науглероживания железа и плавки кварцевого песка с известняком.",
        prereqs     = { "tech_adv_smelter" },
        costMoney   = 750,
        costItems   = { { id = "iron_ingot", count = 6 }, { id = "coal", count = 8 }, { id = "silica_sand", count = 6 } },
        unlocksText = "Рецепты в Улучшенной печи: Стальной слиток, Лист стекла",
    },
    {
        id          = "tech_mini_refinery",
        branch      = "metallurgy",
        tier        = 2,
        title       = "Мини-НПЗ",
        desc        = "Компактная крекинг-установка для перегонки сырой нефти в пластик, бензин и резину.",
        prereqs     = { "tech_steel_glass", "tech_mech_workbench" },
        costMoney   = 1400,
        costItems   = { { id = "steel_ingot", count = 6 }, { id = "gears_parts", count = 6 }, { id = "copper_ingot", count = 4 } },
        unlocksText = "Станок: Мини-НПЗ; рецепты: Пром. пластик, Бензин, Вулканизированная резина",
    },
    {
        id          = "tech_chem_reactor",
        branch      = "metallurgy",
        tier        = 2,
        title       = "Химический реактор",
        desc        = "Модуль синтеза минеральных удобрений из селитры, известняка и воды.",
        prereqs     = { "tech_mini_refinery" },
        costMoney   = 1600,
        costItems   = { { id = "steel_ingot", count = 4 }, { id = "glass_sheet", count = 4 }, { id = "mineral_salt", count = 6 } },
        unlocksText = "Рецепт в Мини-НПЗ: Жидкое удобрение (+50% роста грядок)",
    },
    {
        id          = "tech_electronics_assembler",
        branch      = "metallurgy",
        tier        = 3,
        title       = "Сборка электроники",
        desc        = "Прецизионный станок чистой сборки для кремниевых пластин и микроконтроллеров Тира 3.",
        prereqs     = { "tech_mini_refinery" },
        costMoney   = 3200,
        costItems   = { { id = "steel_ingot", count = 8 }, { id = "ind_plastic", count = 6 }, { id = "copper_wire", count = 10 }, { id = "quartz", count = 6 } },
        unlocksText = "Станок: Сборочный станок электроники; рецепты: Кремниевая пластина, Микрочип",
    },

    -- -------------------- BRANCH 2: TOOLS & MINING --------------------
    {
        id          = "tech_heavy_pickaxe",
        branch      = "tools_mining",
        tier        = 1,
        title       = "Усиленная кирка (Тир 2)",
        desc        = "Кованый стальной обух и армированная рукоять — пробивает глубокие жилы Шахты Яруса 1–2.",
        prereqs     = { "tech_steel_glass" },
        costMoney   = 600,
        costItems   = { { id = "steel_ingot", count = 4 }, { id = "cheap_plastic", count = 4 } },
        unlocksText = "Рецепт на верстаке: Усиленная кирка (добыча меди, серы, кварца и лития)",
    },
    {
        id          = "tech_auto_drill",
        branch      = "tools_mining",
        tier        = 2,
        title       = "Автономный бур",
        desc        = "Стационарная бензиновая буровая установка, добывающая руду на точках карьера без игрока.",
        prereqs     = { "tech_heavy_pickaxe", "tech_mech_workbench" },
        costMoney   = 1800,
        costItems   = { { id = "steel_ingot", count = 8 }, { id = "gears_parts", count = 8 }, { id = "rubber_belt", count = 4 } },
        unlocksText = "Постройка: Авто-бур (Тир 2, работает на бензине)",
    },
    {
        id          = "tech_electric_drill",
        branch      = "tools_mining",
        tier        = 3,
        title       = "Электро-бур (Тир 3)",
        desc        = "Мощный электрический бур с двойной скоростью добычи и прямым подключением к конвейеру.",
        prereqs     = { "tech_auto_drill", "tech_electronics_assembler" },
        costMoney   = 4200,
        costItems   = { { id = "steel_ingot", count = 10 }, { id = "electric_motor", count = 4 }, { id = "microchip", count = 3 } },
        unlocksText = "Постройка: Электро-бур Тир 3 (скорость x2.5, выход на конвейер)",
    },

    -- -------------------- BRANCH 3: ENERGY & LOGISTICS --------------------
    {
        id          = "tech_gas_generator",
        branch      = "energy_logistics",
        tier        = 1,
        title       = "Бензогенератор и сеть",
        desc        = "Первая электростанция на ранчо: генератор, деревянные опоры и воздушные кабели.",
        prereqs     = { "tech_mech_workbench" },
        costMoney   = 650,
        costItems   = { { id = "iron_ingot", count = 6 }, { id = "copper_wire", count = 6 }, { id = "gears_parts", count = 4 } },
        unlocksText = "Постройки: Бензогенератор (2.5 кВт), Опоры ЛЭП; рецепт: Электромотор",
    },
    {
        id          = "tech_spline_pipes",
        branch      = "energy_logistics",
        tier        = 2,
        title       = "Сплайновые трубы",
        desc        = "Прокладка трубопроводов для автоматической подачи воды, нефти и жидких удобрений.",
        prereqs     = { "tech_gas_generator" },
        costMoney   = 1100,
        costItems   = { { id = "steel_ingot", count = 6 }, { id = "gears_parts", count = 6 }, { id = "rubber_belt", count = 4 } },
        unlocksText = "Постройки: Водонапорная помпа, Сплайновые трубы, Распределитель",
    },
    {
        id          = "tech_conveyor_belts",
        branch      = "energy_logistics",
        tier        = 2,
        title       = "Конвейерные ленты",
        desc        = "Резиновые приводные ленты для транспортировки руды, слитков и продукции между станками.",
        prereqs     = { "tech_gas_generator", "tech_mini_refinery" },
        costMoney   = 1500,
        costItems   = { { id = "steel_ingot", count = 6 }, { id = "rubber_belt", count = 8 }, { id = "electric_motor", count = 2 } },
        unlocksText = "Постройки: Конвейерная лента, Загрузочная воронка",
    },
    {
        id          = "tech_solar_batteries",
        branch      = "energy_logistics",
        tier        = 3,
        title       = "Солнечные панели и батареи",
        desc        = "Чистая автономная энергетика: солнечные фермы днём и литиевые накопители ночью.",
        prereqs     = { "tech_electronics_assembler", "tech_gas_generator" },
        costMoney   = 3800,
        costItems   = { { id = "glass_sheet", count = 8 }, { id = "silicon_wafer", count = 6 }, { id = "lithium_ore", count = 8 } },
        unlocksText = "Постройки: Солнечная панель, Блок батарей; рецепт: Аккумуляторная ячейка",
    },
    {
        id          = "tech_sorters",
        branch      = "energy_logistics",
        tier        = 3,
        title       = "Умные сортировщики",
        desc        = "Фильтрующие узлы для конвейеров с автоматическим распределением товаров по складам.",
        prereqs     = { "tech_conveyor_belts", "tech_electronics_assembler" },
        costMoney   = 3400,
        costItems   = { { id = "ind_plastic", count = 6 }, { id = "microchip", count = 2 }, { id = "electric_motor", count = 2 } },
        unlocksText = "Постройка: Умный сортировщик конвейера (фильтр по ID)",
    },
    {
        id          = "tech_cargo_drones",
        branch      = "energy_logistics",
        tier        = 3,
        title       = "Транспортные дроны",
        desc        = "Воздушная доставка грузов между удалёнными точками добычи и главным складом ранчо.",
        prereqs     = { "tech_solar_batteries", "tech_sorters" },
        costMoney   = 5200,
        costItems   = { { id = "ind_plastic", count = 8 }, { id = "battery_cell", count = 6 }, { id = "microchip", count = 4 }, { id = "electric_motor", count = 4 } },
        unlocksText = "Постройки: Дрон-станция, Грузовой дрон (авто-маршруты)",
    },

    -- -------------------- BRANCH 4: FARM AUTOMATION --------------------
    {
        id          = "tech_roboarm_t1",
        branch      = "farm_automation",
        tier        = 1,
        title       = "Роборука Тир 1 (Бензиновая)",
        desc        = "Самодельный манипулятор из металлолома с бензобаком — поливает и собирает урожай в радиусе 4 м.",
        prereqs     = { "tech_mech_workbench" },
        costMoney   = 550,
        costItems   = { { id = "iron_ingot", count = 6 }, { id = "gears_parts", count = 4 }, { id = "old_parts", count = 4 } },
        unlocksText = "Постройка: Роборука-манипулятор Тир 1 (SM_RoboArm_T1)",
    },
    {
        id          = "tech_egg_collector",
        branch      = "farm_automation",
        tier        = 1,
        title       = "Авто-сборщик яиц",
        desc        = "Механический лоток для курятника, аккуратно складывающий яйца в общую корзину.",
        prereqs     = { "tech_mech_workbench" },
        costMoney   = 450,
        costItems   = { { id = "iron_ingot", count = 4 }, { id = "gears_parts", count = 3 }, { id = "cheap_plastic", count = 4 } },
        unlocksText = "Постройка: Авто-сборщик яиц для курятника",
    },
    {
        id          = "tech_farmbot_gantry",
        branch      = "farm_automation",
        tier        = 2,
        title       = "Индустриальный FarmBot (Тир 2)",
        desc        = "Промышленная роборука Тир 2 и портальная рама — обслуживает целую грядку, включая удобрения.",
        prereqs     = { "tech_roboarm_t1", "tech_gas_generator" },
        costMoney   = 2100,
        costItems   = { { id = "steel_ingot", count = 8 }, { id = "electric_motor", count = 3 }, { id = "rubber_belt", count = 4 } },
        unlocksText = "Постройки: Роборука Тир 2 (SM_RoboArm_T2), Портальный кран FarmBot",
    },
    {
        id          = "tech_auto_coop",
        branch      = "farm_automation",
        tier        = 2,
        title       = "Авто-поилка и кормушка",
        desc        = "Подключаемая к трубам и бункеру система автономного кормления и поения животных.",
        prereqs     = { "tech_egg_collector", "tech_spline_pipes" },
        costMoney   = 1700,
        costItems   = { { id = "steel_ingot", count = 6 }, { id = "ind_plastic", count = 4 }, { id = "gears_parts", count = 4 } },
        unlocksText = "Постройки: Авто-кормушка, Авто-поилка (подключение к трубам)",
    },
    {
        id          = "tech_agro_drone",
        branch      = "farm_automation",
        tier        = 3,
        title       = "Роборука Тир 3 и Агродрон",
        desc        = "Вершина автоматизации: прецизионный CNC-манипулятор Тир 3 и автономный агродрон для полей.",
        prereqs     = { "tech_farmbot_gantry", "tech_electronics_assembler", "tech_solar_batteries" },
        costMoney   = 4800,
        costItems   = { { id = "ind_plastic", count = 8 }, { id = "battery_cell", count = 4 }, { id = "microchip", count = 4 }, { id = "electric_motor", count = 3 } },
        unlocksText = "Постройки: Роборука Тир 3 (SM_RoboArm_T3), Агродрон (полив + сбор по всему ранчо)",
    },
}

-- Fast lookup maps
local branchById = {}
for _, b in ipairs(M.BRANCHES) do
    branchById[b.id] = b
end

local nodeById = {}
for _, n in ipairs(M.NODES) do
    nodeById[n.id] = n
end

-- ============================================================================
-- 3. INTERNAL STATE (isolated, exportable/importable for state.lua)
-- ============================================================================
local unlocked = {}

function M.exportState()
    local copy = {}
    for k, v in pairs(unlocked) do
        if v == true then copy[k] = true end
    end
    return { unlocked = copy }
end

function M.importState(tbl)
    unlocked = {}
    if type(tbl) ~= "table" then return end
    local src = type(tbl.unlocked) == "table" and tbl.unlocked or tbl
    for k, v in pairs(src) do
        if v == true and nodeById[k] then
            unlocked[k] = true
        end
    end
end

function M.resetState()
    unlocked = {}
end

function M.getUnlockedMap()
    return unlocked
end

-- ============================================================================
-- 4. QUERY & UNLOCK API
-- ============================================================================
function M.getBranch(branchId)
    return branchById[branchId]
end

function M.getNode(nodeId)
    return nodeById[nodeId]
end

function M.getNodesByBranch(branchId)
    local out = {}
    for _, n in ipairs(M.NODES) do
        if n.branch == branchId then
            out[#out + 1] = n
        end
    end
    return out
end

function M.getProgress()
    local done = 0
    for _, n in ipairs(M.NODES) do
        if unlocked[n.id] then done = done + 1 end
    end
    return done, #M.NODES
end

function M.isUnlocked(nodeId)
    return unlocked[nodeId] == true
end

function M.arePrereqsMet(nodeId)
    local node = nodeById[nodeId]
    if not node then return false end
    for _, pid in ipairs(node.prereqs) do
        if not unlocked[pid] then
            return false
        end
    end
    return true
end

--- Checks if nodeId can be unlocked with current playerMoney and inventoryMap ({ [itemId] = count }).
--- Returns: bool, reasonStr
function M.canUnlock(nodeId, playerMoney, inventoryMap)
    local node = nodeById[nodeId]
    if not node then
        return false, "Технология не найдена"
    end
    if unlocked[nodeId] then
        return false, "Уже изучено"
    end
    local missingPre = {}
    for _, pid in ipairs(node.prereqs) do
        if not unlocked[pid] then
            local pNode = nodeById[pid]
            missingPre[#missingPre + 1] = pNode and pNode.title or pid
        end
    end
    if #missingPre > 0 then
        return false, "Требуется: " .. table.concat(missingPre, ", ")
    end
    local money = tonumber(playerMoney) or 0
    if money < (node.costMoney or 0) then
        return false, string.format("Недостаточно средств ($%d / $%d)", money, node.costMoney or 0)
    end
    local inv = inventoryMap or {}
    local missingItems = {}
    for _, req in ipairs(node.costItems or {}) do
        local have = tonumber(inv[req.id]) or 0
        if have < req.count then
            missingItems[#missingItems + 1] = string.format("%s (%d/%d)", req.id, have, req.count)
        end
    end
    if #missingItems > 0 then
        return false, "Не хватает ресурсов: " .. table.concat(missingItems, ", ")
    end
    return true, "Доступно к изучению"
end

--- Attempts to unlock nodeId.
--- spendCallback(costMoney, costItems) should deduct money & items and return (true) or (false, errMsg).
--- Returns: bool, msg
function M.unlock(nodeId, spendCallback)
    local node = nodeById[nodeId]
    if not node then
        return false, "Технология не найдена"
    end
    if unlocked[nodeId] then
        return false, "Уже изучено"
    end
    if not M.arePrereqsMet(nodeId) then
        return false, "Не выполнены предварительные исследования"
    end
    if type(spendCallback) == "function" then
        local ok, err = spendCallback(node.costMoney or 0, node.costItems or {})
        if not ok then
            return false, err or "Не удалось списать ресурсы"
        end
    end
    unlocked[nodeId] = true
    return true, "Изучено: " .. node.title
end

return M
