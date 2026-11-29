-- RanchAutomation Stage 2 — Recipes & Stations Registry (Autonomous Handoff Module)
-- Strict ID contract: raw resource IDs match mods/RanchAutomation/Scripts/config.lua 1-to-1.

local M = {}

-- ============================================================================
-- 1. ITEM DISPLAY NAMES & CATEGORIES (Raw + Processed Components)
-- ============================================================================
M.ITEMS = {
    -- Raw resources (existing config.lua IDs — DO NOT RENAME)
    scrap_metal       = { name = "Металлолом",             tier = 1, category = "raw" },
    cheap_plastic     = { name = "Дешёвый пластик",        tier = 1, category = "raw" },
    old_parts         = { name = "Старые запчасти",        tier = 1, category = "raw" },
    iron_ore          = { name = "Железная руда",          tier = 1, category = "raw" },
    coal              = { name = "Уголь",                  tier = 1, category = "raw" },
    limestone         = { name = "Известняк",              tier = 1, category = "raw" },
    silica_sand       = { name = "Кварцевый песок",        tier = 1, category = "raw" },
    mineral_salt      = { name = "Минеральная соль",       tier = 2, category = "raw" },
    copper_ore        = { name = "Медная руда",            tier = 2, category = "raw" },
    sulfur            = { name = "Сера",                   tier = 2, category = "raw" },
    quartz            = { name = "Кварц",                  tier = 3, category = "raw" },
    lithium_ore       = { name = "Литиевая руда",          tier = 3, category = "raw" },
    -- Vanilla resources used in recipes
    raw_oil           = { name = "Сырая нефть",            tier = 2, category = "vanilla" },
    wood_logs         = { name = "Дрова / Брёвна",         tier = 1, category = "vanilla" },
    water             = { name = "Вода",                   tier = 1, category = "vanilla" },
    -- Standardized Stage 2-3 processed components
    iron_ingot        = { name = "Железный слиток",        tier = 1, category = "smelting" },
    steel_ingot       = { name = "Стальной слиток",        tier = 2, category = "smelting" },
    copper_ingot      = { name = "Медный слиток",          tier = 2, category = "smelting" },
    glass_sheet       = { name = "Лист стекла",            tier = 2, category = "smelting" },
    gears_parts       = { name = "Шестерни и трубы",       tier = 1, category = "mechanics" },
    copper_wire       = { name = "Медная проволока",       tier = 2, category = "mechanics" },
    electric_motor    = { name = "Электромотор",           tier = 2, category = "mechanics" },
    heavy_pickaxe     = { name = "Усиленная кирка (Т2)",   tier = 2, category = "tools" },
    ind_plastic       = { name = "Промышленный пластик",   tier = 2, category = "petrochem" },
    rubber_belt       = { name = "Вулканизированная резина", tier = 2, category = "petrochem" },
    homemade_fuel     = { name = "Самодельный бензин",     tier = 2, category = "petrochem" },
    liquid_fertilizer = { name = "Жидкое удобрение",       tier = 2, category = "petrochem" },
    silicon_wafer     = { name = "Кремниевая пластина",    tier = 3, category = "electronics" },
    battery_cell      = { name = "Аккумуляторная ячейка",  tier = 3, category = "electronics" },
    microchip         = { name = "Микрочип",               tier = 3, category = "electronics" },
}

-- ============================================================================
-- 2. CRAFTING STATIONS
-- ============================================================================
M.STATIONS = {
    simple_smelter = {
        id          = "simple_smelter",
        name        = "Простая плавильная печь",
        tier        = 1,
        powerType   = "fuel",       -- wood_logs / coal
        acceptedFuel = { "wood_logs", "coal" },
        powerWatts  = 0,
        researchReq = nil,          -- Available at start of Stage 2
    },
    advanced_smelter = {
        id          = "advanced_smelter",
        name        = "Улучшенная печь",
        tier        = 2,
        powerType   = "hybrid",     -- coal OR electricity
        acceptedFuel = { "coal" },
        powerWatts  = 450,
        researchReq = "tech_adv_smelter",
    },
    mech_workbench = {
        id          = "mech_workbench",
        name        = "Механический верстак",
        tier        = 1,
        powerType   = "manual",
        acceptedFuel = {},
        powerWatts  = 0,
        researchReq = "tech_mech_workbench",
    },
    mini_refinery = {
        id          = "mini_refinery",
        name        = "Мини-НПЗ / Химреактор",
        tier        = 2,
        powerType   = "electric",
        acceptedFuel = {},
        powerWatts  = 800,
        researchReq = "tech_mini_refinery",
    },
    electronics_assembler = {
        id          = "electronics_assembler",
        name        = "Сборочный станок электроники",
        tier        = 3,
        powerType   = "electric",
        acceptedFuel = {},
        powerWatts  = 1200,
        researchReq = "tech_electronics_assembler",
    },
}

-- ============================================================================
-- 3. RECIPES
-- ============================================================================
M.RECIPES = {
    -- --- Simple Smelter (Tier 1) ---
    {
        id          = "smelt_iron_ore",
        name        = "Плавка железной руды",
        station     = "simple_smelter",
        tier        = 1,
        researchReq = nil,
        craftSec    = 12,
        fuelUnits   = 2,
        powerWatts  = 0,
        inputs      = { { id = "iron_ore", count = 2 } },
        outputs     = { { id = "iron_ingot", count = 1 } },
    },
    {
        id          = "smelt_scrap_iron",
        name        = "Переплавка металлолома",
        station     = "simple_smelter",
        tier        = 1,
        researchReq = nil,
        craftSec    = 10,
        fuelUnits   = 1,
        powerWatts  = 0,
        inputs      = { { id = "scrap_metal", count = 3 } },
        outputs     = { { id = "iron_ingot", count = 1 } },
    },

    -- --- Advanced Smelter (Tier 1-2) ---
    {
        id          = "smelt_steel",
        name        = "Выплавка стали",
        station     = "advanced_smelter",
        tier        = 2,
        researchReq = "tech_steel_glass",
        craftSec    = 18,
        fuelUnits   = 3,
        powerWatts  = 450,
        inputs      = { { id = "iron_ingot", count = 2 }, { id = "coal", count = 2 } },
        outputs     = { { id = "steel_ingot", count = 1 } },
    },
    {
        id          = "smelt_copper",
        name        = "Плавка меди",
        station     = "advanced_smelter",
        tier        = 2,
        researchReq = "tech_adv_smelter",
        craftSec    = 14,
        fuelUnits   = 2,
        powerWatts  = 400,
        inputs      = { { id = "copper_ore", count = 2 } },
        outputs     = { { id = "copper_ingot", count = 1 } },
    },
    {
        id          = "smelt_glass",
        name        = "Листовое стекло",
        station     = "advanced_smelter",
        tier        = 2,
        researchReq = "tech_steel_glass",
        craftSec    = 15,
        fuelUnits   = 2,
        powerWatts  = 400,
        inputs      = { { id = "silica_sand", count = 3 }, { id = "limestone", count = 1 } },
        outputs     = { { id = "glass_sheet", count = 1 } },
    },

    -- --- Mechanical Workbench (Tier 1-2) ---
    {
        id          = "craft_gears_parts",
        name        = "Шестерни и трубы",
        station     = "mech_workbench",
        tier        = 1,
        researchReq = "tech_mech_workbench",
        craftSec    = 10,
        fuelUnits   = 0,
        powerWatts  = 0,
        inputs      = {
            { id = "iron_ingot",  count = 2 },
            { id = "scrap_metal", count = 2 },
            { id = "old_parts",   count = 1 },
        },
        outputs     = { { id = "gears_parts", count = 2 } },
    },
    {
        id          = "craft_copper_wire",
        name        = "Медная проволока",
        station     = "mech_workbench",
        tier        = 2,
        researchReq = "tech_mech_workbench",
        craftSec    = 8,
        fuelUnits   = 0,
        powerWatts  = 0,
        inputs      = { { id = "copper_ingot", count = 1 } },
        outputs     = { { id = "copper_wire", count = 3 } },
    },
    {
        id          = "craft_electric_motor",
        name        = "Электромотор",
        station     = "mech_workbench",
        tier        = 2,
        researchReq = "tech_gas_generator",
        craftSec    = 20,
        fuelUnits   = 0,
        powerWatts  = 0,
        inputs      = {
            { id = "steel_ingot", count = 2 },
            { id = "copper_wire", count = 4 },
            { id = "gears_parts", count = 2 },
        },
        outputs     = { { id = "electric_motor", count = 1 } },
    },
    {
        id          = "craft_heavy_pickaxe",
        name        = "Усиленная кирка (Тир 2)",
        station     = "mech_workbench",
        tier        = 2,
        researchReq = "tech_heavy_pickaxe",
        craftSec    = 16,
        fuelUnits   = 0,
        powerWatts  = 0,
        inputs      = {
            { id = "steel_ingot",   count = 3 },
            { id = "wood_logs",     count = 1 },
            { id = "cheap_plastic", count = 2 },
        },
        outputs     = { { id = "heavy_pickaxe", count = 1 } },
    },

    -- --- Mini Refinery / Chemical Reactor (Tier 2) ---
    {
        id          = "refine_oil_plastic_fuel",
        name        = "Перегонка нефти (Пластик + Бензин)",
        station     = "mini_refinery",
        tier        = 2,
        researchReq = "tech_mini_refinery",
        craftSec    = 24,
        fuelUnits   = 0,
        powerWatts  = 800,
        inputs      = { { id = "raw_oil", count = 2 } },
        outputs     = {
            { id = "ind_plastic",   count = 2 },
            { id = "homemade_fuel", count = 2 },
        },
    },
    {
        id          = "refine_rubber_belt",
        name        = "Вулканизация резины",
        station     = "mini_refinery",
        tier        = 2,
        researchReq = "tech_mini_refinery",
        craftSec    = 18,
        fuelUnits   = 0,
        powerWatts  = 750,
        inputs      = { { id = "raw_oil", count = 1 }, { id = "sulfur", count = 2 } },
        outputs     = { { id = "rubber_belt", count = 2 } },
    },
    {
        id          = "refine_liquid_fertilizer",
        name        = "Синтез жидкого удобрения",
        station     = "mini_refinery",
        tier        = 2,
        researchReq = "tech_chem_reactor",
        craftSec    = 20,
        fuelUnits   = 0,
        powerWatts  = 650,
        inputs      = {
            { id = "mineral_salt", count = 2 },
            { id = "limestone",    count = 1 },
            { id = "water",        count = 2 },
        },
        outputs     = { { id = "liquid_fertilizer", count = 3 } },
    },

    -- --- Electronics Assembler (Tier 3) ---
    {
        id          = "craft_silicon_wafer",
        name        = "Кремниевая пластина",
        station     = "electronics_assembler",
        tier        = 3,
        researchReq = "tech_electronics_assembler",
        craftSec    = 25,
        fuelUnits   = 0,
        powerWatts  = 1100,
        inputs      = {
            { id = "quartz",      count = 3 },
            { id = "glass_sheet", count = 1 },
            { id = "copper_wire", count = 2 },
        },
        outputs     = { { id = "silicon_wafer", count = 2 } },
    },
    {
        id          = "craft_battery_cell",
        name        = "Аккумуляторная ячейка",
        station     = "electronics_assembler",
        tier        = 3,
        researchReq = "tech_solar_batteries",
        craftSec    = 28,
        fuelUnits   = 0,
        powerWatts  = 1200,
        inputs      = {
            { id = "lithium_ore",  count = 3 },
            { id = "sulfur",       count = 2 },
            { id = "copper_ingot", count = 2 },
        },
        outputs     = { { id = "battery_cell", count = 2 } },
    },
    {
        id          = "craft_microchip",
        name        = "Микрочип управления",
        station     = "electronics_assembler",
        tier        = 3,
        researchReq = "tech_electronics_assembler",
        craftSec    = 32,
        fuelUnits   = 0,
        powerWatts  = 1200,
        inputs      = {
            { id = "silicon_wafer", count = 2 },
            { id = "ind_plastic",   count = 2 },
            { id = "copper_wire",   count = 4 },
        },
        outputs     = { { id = "microchip", count = 1 } },
    },
}

-- Fast lookup map by recipe ID
local recipeById = {}
for _, r in ipairs(M.RECIPES) do
    recipeById[r.id] = r
end

-- ============================================================================
-- 4. PURE PUBLIC API
-- ============================================================================
function M.getItemName(itemId)
    local info = M.ITEMS[itemId]
    return info and info.name or tostring(itemId)
end

function M.getStation(stationId)
    return M.STATIONS[stationId]
end

function M.getRecipe(id)
    return recipeById[id]
end

--- Returns list of recipes for a station.
--- If unlockedResearchMap is provided (table<nodeId, true>), filters to only unlocked recipes.
function M.getRecipesByStation(stationId, unlockedResearchMap)
    local out = {}
    for _, r in ipairs(M.RECIPES) do
        if r.station == stationId then
            if unlockedResearchMap == nil or r.researchReq == nil or unlockedResearchMap[r.researchReq] == true then
                out[#out + 1] = r
            end
        end
    end
    return out
end

--- Checks whether recipeId can be crafted with given inventoryMap ({ [itemId] = count }) and unlockedResearchMap.
--- Returns: bool, reasonStr
function M.canCraft(recipeId, inventoryMap, unlockedResearchMap)
    local r = recipeById[recipeId]
    if not r then
        return false, "Рецепт не найден: " .. tostring(recipeId)
    end
    if r.researchReq ~= nil then
        if not unlockedResearchMap or not unlockedResearchMap[r.researchReq] then
            return false, "Требуется исследование: " .. tostring(r.researchReq)
        end
    end
    local inv = inventoryMap or {}
    local missing = {}
    for _, inp in ipairs(r.inputs) do
        local have = tonumber(inv[inp.id]) or 0
        if have < inp.count then
            missing[#missing + 1] = string.format("%s (%d/%d)", M.getItemName(inp.id), have, inp.count)
        end
    end
    if #missing > 0 then
        return false, "Не хватает: " .. table.concat(missing, ", ")
    end
    return true, "Готово к производству"
end

return M
