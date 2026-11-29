-- RanchAutomation Stage 2 — Standalone In-Game Test Harness (Autonomous Handoff Module)
-- Controls:
--   [E] near closest station:
--       • SM_EngineeringDesk     -> Engineering Desk Research Tree UI
--       • SM_ResourceStorage     -> Absorb nearby dropped props + open dedicated Storage Rack UI
--       • SM_SimpleSmelter / SM_MechWorkbench / SM_AdvancedSmelter / SM_MiniRefinery / SM_ElectronicsAssembler -> Station Crafting UI
--   [F7]  -> Toggle Engineering Desk UI anywhere
--   [ESC] -> Close any open Stage 2 UI cleanly

local function scriptDir()
    local info = debug.getinfo(1, "S")
    local src = info and info.source or ""
    if src:sub(1, 1) == "@" then src = src:sub(2) end
    return src:match("^(.*[/\\])") or ""
end

local dir = scriptDir()
if dir ~= "" then
    package.path = dir .. "?.lua;" .. package.path
end

local Recipes    = require("recipes")
local Research   = require("research")
local Storage    = require("storage")
local ResearchUI = require("research_ui")
local CraftingUI = require("crafting_ui")
local StorageUI  = require("storage_ui")

local MESH_TO_ITEM_ID = {
    SM_Ingot_Iron   = "iron_ingot",
    SM_Ingot_Steel  = "steel_ingot",
    SM_Ingot_Copper = "copper_ingot",
    SM_GlassSheet   = "glass_sheet",
    SM_GearPart     = "gears_parts",
    SM_CopperCoil   = "copper_wire",
    SM_HeavyPickaxe = "heavy_pickaxe",
}

local INTERACTABLE_STATIONS = {
    { mesh = "SM_EngineeringDesk",      kind = "desk" },
    { mesh = "SM_ResourceStorage",      kind = "storage" },
    { mesh = "SM_SimpleSmelter",        kind = "craft", station = "simple_smelter" },
    { mesh = "SM_MechWorkbench",        kind = "craft", station = "mech_workbench" },
    { mesh = "SM_AdvancedSmelter",      kind = "craft", station = "advanced_smelter" },
    { mesh = "SM_MiniRefinery",         kind = "craft", station = "mini_refinery" },
    { mesh = "SM_ElectronicsAssembler", kind = "craft", station = "electronics_assembler" },
}

-- Isolated in-memory test wallet & physical Resource Storage Rack
local testMoney = 500
Storage.importState({
    iron_ingot  = 6,
    scrap_metal = 8,
    coal        = 6,
    silica_sand = 4,
})

local lastStorageLoc = nil

local function getLocalPCAndWorld()
    local pcs = FindAllOf("PlayerController")
    if not pcs then return nil, nil end
    for i = 1, #pcs do
        local pc = pcs[i]
        if pc and pc:IsValid() and pc:IsLocalController() then
            local okW, w = pcall(function() return pc:GetWorld() end)
            if okW and w and w:IsValid() then return pc, w end
        end
    end
    return nil, nil
end

--- Finds the SINGLE CLOSEST interactable station within maxRadiusCm so adjacent stations never collide!
local function findClosestStation(pc, maxRadiusCm)
    local okP, pawn = pcall(function() return pc:K2_GetPawn() end)
    if not okP or not pawn or not pawn:IsValid() then return nil, nil end
    local pLoc = pawn:K2_GetActorLocation()
    if not pLoc then return nil, nil end

    local actors = FindAllOf("StaticMeshActor")
    if not actors then return nil, nil end
    local bestSpec, bestLoc, bestD2 = nil, nil, maxRadiusCm * maxRadiusCm

    for i = 1, #actors do
        local a = actors[i]
        if a and a:IsValid() then
            local okM, fullName = pcall(function()
                local smc = a.StaticMeshComponent
                if not smc or not smc:IsValid() then return nil end
                local sm = smc.StaticMesh
                if not sm or not sm:IsValid() then return nil end
                return tostring(sm:GetFullName())
            end)
            if okM and fullName then
                for _, spec in ipairs(INTERACTABLE_STATIONS) do
                    if fullName:find(spec.mesh, 1, true) then
                        local aLoc = a:K2_GetActorLocation()
                        if aLoc then
                            local dx, dy, dz = aLoc.X - pLoc.X, aLoc.Y - pLoc.Y, aLoc.Z - pLoc.Z
                            local d2 = dx * dx + dy * dy + dz * dz
                            if d2 <= bestD2 then
                                bestSpec, bestLoc, bestD2 = spec, aLoc, d2
                            end
                        end
                        break
                    end
                end
            end
        end
    end
    return bestSpec, bestLoc
end

local function absorbNearbyResourcesIntoStorage(storageLoc)
    if not storageLoc then return 0, {} end
    local actors = FindAllOf("StaticMeshActor")
    if not actors then return 0, {} end
    local absorbedCount = 0
    local absorbedNames = {}
    local r2 = 350.0 * 350.0

    for i = 1, #actors do
        local a = actors[i]
        if a and a:IsValid() then
            local okM, meshName = pcall(function()
                local smc = a.StaticMeshComponent
                if not smc or not smc:IsValid() then return nil end
                local sm = smc.StaticMesh
                if not sm or not sm:IsValid() then return nil end
                return tostring(sm:GetFullName())
            end)
            if okM and meshName then
                local matchedItem = nil
                for mKey, itemId in pairs(MESH_TO_ITEM_ID) do
                    if meshName:find(mKey, 1, true) then
                        matchedItem = itemId
                        break
                    end
                end
                if matchedItem then
                    local aLoc = a:K2_GetActorLocation()
                    if aLoc then
                        local dx = aLoc.X - storageLoc.X
                        local dy = aLoc.Y - storageLoc.Y
                        local dz = aLoc.Z - storageLoc.Z
                        if (dx * dx + dy * dy + dz * dz) <= r2 then
                            Storage.addItem(matchedItem, 1)
                            pcall(function() a:K2_DestroyActor() end)
                            absorbedCount = absorbedCount + 1
                            absorbedNames[#absorbedNames + 1] = Recipes.getItemName(matchedItem)
                        end
                    end
                end
            end
        end
    end
    return absorbedCount, absorbedNames
end

local function anyMenuOpen()
    return ResearchUI.isOpen() or CraftingUI.isOpen() or StorageUI.isOpen()
end

ResearchUI.init({
    research  = Research,
    recipes   = Recipes,
    devMode   = true,
    closeHint = "Esc / F7",
    callbacks = {
        getMoney = function() return testMoney end,
        getInventory = function() return Storage.getAll() end,
        spendResources = function(costMoney, costItems)
            if testMoney < costMoney then return false, "Недостаточно средств" end
            local ok, err = Storage.consumeItems(costItems)
            if not ok then return false, err end
            testMoney = testMoney - costMoney
            return true
        end,
        onDevAddMoney = function(amt) testMoney = testMoney + (amt or 1000) end,
        onDevAddItems = function()
            for id, _ in pairs(Recipes.ITEMS) do Storage.addItem(id, 10) end
        end,
        onDevReset = function()
            Research.resetState()
            Storage.clear()
            Storage.importState({ iron_ingot = 6, scrap_metal = 8, coal = 6, silica_sand = 4 })
            testMoney = 500
        end,
        onClose = function()
            local pc, w = getLocalPCAndWorld()
            if pc and w then ResearchUI.setOpen(pc, w, false, false) end
        end,
    },
})

CraftingUI.init({
    recipes  = Recipes,
    research = Research,
    storage  = Storage,
    callbacks = {
        onClose = function()
            local pc, _ = getLocalPCAndWorld()
            CraftingUI.close(pc, false)
        end,
    },
})

StorageUI.init({
    storage = Storage,
    recipes = Recipes,
    callbacks = {
        onAbsorbNearby = function()
            local cnt, names = absorbNearbyResourcesIntoStorage(lastStorageLoc)
            if cnt > 0 then
                return string.format("Загружено %d шт. (%s) на склад!", cnt, table.concat(names, ", "))
            end
            return "Рядом (в радиусе 3.5 м) нет новых слитков/деталей — можно добавить кнопками [+1] / [+5]."
        end,
        onClose = function()
            local pc, _ = getLocalPCAndWorld()
            StorageUI.close(pc, false)
        end,
    },
})

-- [E]: Interact with the EXACT CLOSEST station (Desk / Storage Rack / Smelter / Workbench)
RegisterKeyBind(Key.E, function()
    ExecuteInGameThread(function()
        if anyMenuOpen() then return end
        local pc, w = getLocalPCAndWorld()
        if not pc or not w then return end

        local spec, loc = findClosestStation(pc, 260.0)
        if not spec then return end

        if spec.kind == "desk" then
            ResearchUI.setOpen(pc, w, true, false)
        elseif spec.kind == "storage" then
            lastStorageLoc = loc
            local cnt, names = absorbNearbyResourcesIntoStorage(loc)
            local toast = (cnt > 0)
                and string.format("Авто-загрузка: принято %d шт. (%s) в склад!", cnt, table.concat(names, ", "))
                or "Склад открыт. Положите предметы рядом или используйте [+1] / [+5] — всё сразу доступно в Инженерном столе."
            StorageUI.open(pc, w, toast)
        elseif spec.kind == "craft" then
            CraftingUI.openStation(pc, w, spec.station)
        end
    end)
end)

-- [F7]: Toggle Engineering Desk UI anywhere
RegisterKeyBind(Key.F7, function()
    ExecuteInGameThread(function()
        local pc, w = getLocalPCAndWorld()
        if pc and w then
            if CraftingUI.isOpen() then CraftingUI.close(pc, false) end
            if StorageUI.isOpen() then StorageUI.close(pc, false) end
            ResearchUI.toggle(pc, w)
        end
    end)
end)

-- [ESC]: Close any open Stage 2 UI cleanly
RegisterKeyBind(Key.ESCAPE, function()
    ExecuteInGameThread(function()
        local pc, w = getLocalPCAndWorld()
        if ResearchUI.isOpen() and pc and w then ResearchUI.setOpen(pc, w, false, true) end
        if CraftingUI.isOpen() and pc then CraftingUI.close(pc, true) end
        if StorageUI.isOpen() and pc then StorageUI.close(pc, true) end
    end)
end)

-- 30ms UI button polling loop
LoopAsync(30, function()
    if anyMenuOpen() then
        ExecuteInGameThread(function()
            pcall(ResearchUI.pollButtons)
            pcall(CraftingUI.pollButtons)
            pcall(StorageUI.pollButtons)
        end)
    end
    return false
end)

print("[Stage2Test] Ready! [E] on Desk = Research | [E] on Storage = Storage Rack UI | [E] on Smelter/Workbench = Crafting UI | [F7] = Desk.\n")
