-- RanchQoL v2.3 for Ranch Simulator (UE 5.7 / UE4SS v4.0+)
--   1. NoCropCollision (event-driven, zero polling lag)
--   2. Separate "5-Slot Sawmill" item in the Hardware Store ($199 — same price as Cheap Table Saw!):
--      - Vanilla Cheap Table Saw stays 100% vanilla!
--      - Buying "5-Slot Sawmill" in the Hardware Store (or pressing F11) spawns a tagged 5-Slot Sawmill
--        persisted by GUID across saves (multisaw_guids.txt)!
--      - Custom cooked 3D sleek 5-channel sawmill mesh (/Game/Mods/MultiSaw/SM_MultiSaw_Frame)
--      - 5 spinning circular blades aligned on Roll (X-axis), auto-cleaned when boxed
--      - 4 COMPLETELY INDEPENDENT cutting lanes (Slots #2..#5) + glowing GREEN preview zones
--   3. MultiLogCarry (FIXED):
--      - Pick up & visually carry up to 5 BP_Log_C logs at once in your arms (checks full 166cm log length!)
--      - Aim at any ground log while holding 1..4 logs -> press [E] to stack it visibly in your arms!

local config = require("config")

local ECC_WORLD_DYNAMIC = 2
local ECR_IGNORE = 0

local MULTI_SAW_MESH_PATH = "/Game/Mods/MultiSaw/SM_MultiSaw_Frame.SM_MultiSaw_Frame"
local LOG_MESH_PATH       = "/Game/Props/Meshes/SM_log2.SM_log2"
local BLADE_MESH_PATH     = "/Game/Props/CraftTools/Meshes/SM_CheapTableSaw_CircularMachine_001.SM_CheapTableSaw_CircularMachine_001"
local MULTISAW_SHOP_TAG   = "multisaw5slot"
local MULTISAW_GUID_FILE  = "Mods\\RanchQoL\\multisaw_guids.txt"
local MULTISAW_SCALE_Z    = 1.004   -- Replicated Z-scale marker (0.4% invisible, syncs Host <-> Client!)
local MULTISAW_FUEL_SIG   = 0.0777  -- Client -> Server RPC signal via RS_ReplicateFuel when Client buys saw!

-- Exact vanilla TrunkAnimation geometry & timing from BP_TableSawCheap.uasset:
local SAW_SLOT_DX   = { -24.5, 24.5, -49.0, 49.0 } -- Slots #2, #3, #4, #5
local SLOT_Y_START  = -100.0
local SLOT_Y_END    = 91.0
local SLOT_Z_LOCAL  = 120.48
local SLOT_X_BASE   = 19.49
local CUT_DURATION  = 14.0

-- Arm bundle offsets relative to primary held BP_Log (Right, Up) for Logs #2..#5
local CARRY_OFFSETS = {
    { r = -15.5, u = 13.5 },
    { r =  15.5, u = 13.5 },
    { r =  -8.0, u = 27.5 },
    { r =   8.0, u = 27.5 },
}

local cachedMultiSawMesh = nil
local cachedLogMesh      = nil
local cachedBladeMesh    = nil

local function log(msg)
    if config.VerboseLog then
        print("[RanchQoL] " .. msg .. "\n")
    end
end

local function isCDO(actor)
    if not actor or not actor:IsValid() then return true end
    local full = actor:GetFullName()
    if not full then return true end
    return string.find(full, "Default__", 1, true) ~= nil
end

local function getClassFullName(actor)
    if not actor or not actor:IsValid() then return nil end
    local cls = actor:GetClass()
    if not cls or not cls:IsValid() then return nil end
    return cls:GetFullName()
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

local function ensureSawAssets()
    if not (cachedMultiSawMesh and cachedMultiSawMesh:IsValid()) then
        cachedMultiSawMesh = loadAssetBlocking(MULTI_SAW_MESH_PATH)
        if cachedMultiSawMesh and cachedMultiSawMesh:IsValid() then
            log("Loaded custom 3D mesh: " .. MULTI_SAW_MESH_PATH)
        end
    end
    if not (cachedLogMesh and cachedLogMesh:IsValid()) then
        cachedLogMesh = loadAssetBlocking(LOG_MESH_PATH)
    end
    if not (cachedBladeMesh and cachedBladeMesh:IsValid()) then
        cachedBladeMesh = loadAssetBlocking(BLADE_MESH_PATH)
    end
end

local function getLocalChar()
    local pc = nil
    local pcs = FindAllOf("PlayerController")
    if pcs then
        for i = 1, #pcs do
            local c = pcs[i]
            if c and c:IsValid() and c:IsLocalController() then
                pc = c
                break
            end
        end
    end
    if not pc then return nil, nil end
    local okP, pawn = pcall(function() return pc:K2_GetPawn() end)
    if not okP or not (pawn and pawn:IsValid()) then
        okP, pawn = pcall(function() return pc.Pawn end)
    end
    if okP and pawn and pawn:IsValid() then
        return pawn, pc
    end
    return nil, pc
end

-- ============================================================================
-- PERSISTENT SEPARATE 5-SLOT SAWMILL REGISTRY (SURVIVES SAVE/LOAD!)
-- ============================================================================
local multiSawGuids = {}      -- guidStr -> true
local multiSawAddrs = {}      -- runtime addr -> true (for freshly spawned before Guid settles)
local pendingShopMultiSaws = 0
local pendingShopExpireAt  = 0.0

local function loadMultiSawGuids()
    local f = io.open(MULTISAW_GUID_FILE, "r")
    if not f then return end
    for line in f:lines() do
        local g = string.match(line, "^%s*(%S+)%s*$")
        if g and g ~= "" then
            multiSawGuids[g] = true
        end
    end
    f:close()
end

local function saveMultiSawGuids()
    local f = io.open(MULTISAW_GUID_FILE, "w")
    if not f then return end
    for g, _ in pairs(multiSawGuids) do
        f:write(g .. "\n")
    end
    f:close()
end

local function getActorGuidString(actor)
    if not actor or not actor:IsValid() then return nil end
    local ok, g = pcall(function()
        local out = {}
        actor:GetGuid(out)
        return out.Guid or out[1]
    end)
    if ok and g then
        local a = g.A or 0
        local b = g.B or 0
        local c = g.C or 0
        local d = g.D or 0
        if a ~= 0 or b ~= 0 or c ~= 0 or d ~= 0 then
            return string.format("%08X-%08X-%08X-%08X", a & 0xFFFFFFFF, b & 0xFFFFFFFF, c & 0xFFFFFFFF, d & 0xFFFFFFFF)
        end
    end
    return nil
end

local function markAsMultiSaw(saw)
    if not saw or not saw:IsValid() then return end
    local addr = saw:GetAddress()
    if addr then multiSawAddrs[addr] = true end
    local g = getActorGuidString(saw)
    if g and not multiSawGuids[g] then
        multiSawGuids[g] = true
        saveMultiSawGuids()
    end
    -- Co-op sync:
    --   If Host/Authority -> stamp replicated Z scale (1.004) so ALL clients automatically see 5-Slot Sawmill!
    --   If Client -> send RS_ReplicateFuel(0.0777) Server RPC so Host recognizes & stamps ScaleZ=1.004 for everyone!
    if saw:HasAuthority() then
        pcall(function()
            local sc = saw:GetActorScale3D()
            if sc and math.abs((sc.Z or 1.0) - MULTISAW_SCALE_Z) > 0.001 then
                saw:SetActorScale3D({ X = sc.X or 1.0, Y = sc.Y or 1.0, Z = MULTISAW_SCALE_Z })
            end
        end)
    else
        pcall(function()
            local fc = saw.FuelComponent
            if fc and fc:IsValid() then
                fc:RS_ReplicateFuel(MULTISAW_FUEL_SIG)
            end
        end)
    end
end

local function isRegisteredMultiSaw(saw)
    if not saw or not saw:IsValid() then return false end
    local addr = saw:GetAddress()
    if addr and multiSawAddrs[addr] then
        local g = getActorGuidString(saw)
        if g and not multiSawGuids[g] then
            multiSawGuids[g] = true
            saveMultiSawGuids()
        end
        return true
    end
    -- Check replicated Z-scale marker (synced automatically from Host to all Clients!)
    local okSc, sc = pcall(function() return saw:GetActorScale3D() end)
    if okSc and sc and math.abs((sc.Z or 1.0) - MULTISAW_SCALE_Z) < 0.002 then
        if addr then multiSawAddrs[addr] = true end
        return true
    end
    -- Check Client->Server fuel signal (if a Client bought a 5-Slot Sawmill!)
    local okFc, curFuel = pcall(function()
        local fc = saw.FuelComponent
        return (fc and fc:IsValid()) and fc.CurrentFuel or nil
    end)
    if okFc and type(curFuel) == "number" and math.abs(curFuel - MULTISAW_FUEL_SIG) < 0.004 then
        if addr then multiSawAddrs[addr] = true end
        if saw:HasAuthority() then
            -- Host promotes signal to permanent ScaleZ=1.004 + GUID, and clears temporary fuel signal!
            markAsMultiSaw(saw)
            pcall(function()
                saw.FuelComponent.CurrentFuel = 0.0
                saw.FuelComponent:RS_ReplicateFuel(0.0)
            end)
            log("Co-op Sync: Host received Client's 5-Slot Sawmill purchase & stamped replicated marker!")
        end
        return true
    end
    local g = getActorGuidString(saw)
    if g and multiSawGuids[g] then
        if addr then multiSawAddrs[addr] = true end
        if saw:HasAuthority() then
            pcall(function() saw:SetActorScale3D({ X = 1.0, Y = 1.0, Z = MULTISAW_SCALE_Z }) end)
        end
        return true
    end
    return false
end

loadMultiSawGuids()

-- ============================================================================
-- HARDWARE STORE INTEGRATION: ADD SEPARATE "5-Slot Sawmill" ($199) TO W_Shop
-- ============================================================================
local shopHooksRegistered = false

local function injectMultiSawIntoShop(shop)
    if not shop or not shop:IsValid() then return end
    pcall(function()
        local listItems = shop.ListItems
        local grid      = shop.ItemsGrid
        if not listItems or not grid or not grid:IsValid() then return end

        local cheapTemplate = nil
        local alreadyInjected = false

        listItems:ForEach(function(_, elem)
            local obj = elem and elem:get() or nil
            if obj and obj:IsValid() then
                local okN, ne = pcall(function() return obj.ShopItem.NameEqual_38_57AABE70475C0E2C2D0008845C7B831E end)
                if okN and ne then
                    local ns = ne:ToString()
                    if ns == MULTISAW_SHOP_TAG then
                        alreadyInjected = true
                    elseif ns == "cheaptablesaw" then
                        cheapTemplate = obj
                    end
                end
            end
        end)

        -- Also check ItemsGrid directly so we never inject duplicates across category switches
        pcall(function()
            local gridItems = grid:GetListItems()
            if gridItems then
                gridItems:ForEach(function(_, elem)
                    local obj = elem and elem:get() or nil
                    if obj and obj:IsValid() then
                        local okN, ne = pcall(function() return obj.ShopItem.NameEqual_38_57AABE70475C0E2C2D0008845C7B831E end)
                        if okN and ne and ne:ToString() == MULTISAW_SHOP_TAG then
                            alreadyInjected = true
                        end
                    end
                end)
            end
        end)

        if alreadyInjected or not cheapTemplate then return end

        local itemObjClass = cheapTemplate:GetClass()
        if not itemObjClass or not itemObjClass:IsValid() then return end

        local newObj = StaticConstructObject(itemObjClass, shop)
        if not newObj or not newObj:IsValid() then return end

        -- Copy Cheap Table Saw ShopItem struct and customize for our separate 5-Slot Sawmill!
        local srcItem = cheapTemplate.ShopItem
        local dstItem = newObj.ShopItem
        dstItem.Name_2_6F690F4B49A6ACC8364A72BD676777BD           = FText("5-Slot Sawmill")
        dstItem.NameEqual_38_57AABE70475C0E2C2D0008845C7B831E     = FName(MULTISAW_SHOP_TAG)
        dstItem.Image_5_4D6D6B2E46B1F6D667E283BBC74F8E45          = srcItem.Image_5_4D6D6B2E46B1F6D667E283BBC74F8E45
        dstItem.Price_8_8D1E308C48B2CD264D5506A2B4175887          = 1500.0
        dstItem.Class_11_4F67C12F49CBC809A95B90B31DB0ECB6         = srcItem.Class_11_4F67C12F49CBC809A95B90B31DB0ECB6
        dstItem.Amount_44_C4E7AEEC4A7C1692352288A6CF0002CB        = srcItem.Amount_44_C4E7AEEC4A7C1692352288A6CF0002CB
        dstItem.MaxAmount_45_76419A5145064527DB2437B723738A49     = srcItem.MaxAmount_45_76419A5145064527DB2437B723738A49
        dstItem["Stacked?_19_EBFCDBED4FBE03526506C6A8E295BAE9"]   = false
        dstItem["Available?_28_AEA92C7B4FD44B6BC177B19F5AA5B139"] = true
        dstItem["Animal?_31_AFAA344C4A8C54900C5703A16C767860"]    = false
        dstItem["Sellable?_43_9B45FC974C68BB75AA9DB49BEB527A2C"]  = true

        newObj.TileView = grid
        newObj.W_Shop   = shop

        grid:AddItem(newObj)
        log("Hardware Store: Added separate '5-Slot Sawmill' ($1500) next to Cheap Table Saw!")
    end)
end

-- Find the closest freshly-spawned (unplaced cardboard box) BP_TableSawCheap_C near the shop pickup zone!
local function claimNearestBoughtMultiSaw(shop, needed)
    if needed <= 0 then return 0 end
    local refLoc = nil
    pcall(function()
        if shop and shop:IsValid() and shop.ShopSellAreaRef and shop.ShopSellAreaRef:IsValid() then
            refLoc = shop.ShopSellAreaRef:K2_GetActorLocation()
        end
    end)
    if not refLoc then
        local ch = getLocalChar()
        if ch and ch:IsValid() then refLoc = ch:K2_GetActorLocation() end
    end

    local saws = FindAllOf("BP_TableSawCheap_C")
    if not saws then return 0 end

    local candidates = {}
    for i = 1, #saws do
        local a = saws[i]
        if a and a:IsValid() and not isCDO(a) and not isRegisteredMultiSaw(a) then
            local okP, placed = pcall(function() return a["bPlaced?"] end)
            if not (okP and placed == true) then
                local dist = 0.0
                if refLoc then
                    local al = a:K2_GetActorLocation()
                    if al then
                        local dx = al.X - refLoc.X
                        local dy = al.Y - refLoc.Y
                        local dz = al.Z - refLoc.Z
                        dist = math.sqrt(dx * dx + dy * dy + dz * dz)
                    end
                end
                if dist < 2500.0 then
                    candidates[#candidates + 1] = { saw = a, dist = dist }
                end
            end
        end
    end

    table.sort(candidates, function(x, y) return x.dist < y.dist end)
    local claimed = 0
    for i = 1, math.min(needed, #candidates) do
        markAsMultiSaw(candidates[i].saw)
        claimed = claimed + 1
        log(string.format("Hardware Store: Claimed & tagged bought 5-Slot Sawmill (dist=%.0fcm)!", candidates[i].dist))
    end
    return claimed
end

local function tryRegisterShopHooks()
    if shopHooksRegistered then return end
    local shopClass = StaticFindObject("/Game/CoreFiles/Widgets/ShopWidget/W_Shop.W_Shop_C")
    if not shopClass or not shopClass:IsValid() then return end
    shopHooksRegistered = true

    pcall(function()
        RegisterHook("/Game/CoreFiles/Widgets/ShopWidget/W_Shop.W_Shop_C:ConstuctWidgetItemsInMainScreen",
            function(selfParam)
                local shop = selfParam:get()
                if not shop or not shop:IsValid() then return end
                ExecuteWithDelay(60, function()
                    ExecuteInGameThread(function()
                        injectMultiSawIntoShop(shop)
                    end)
                end)
            end)
    end)

    pcall(function()
        RegisterHook("/Game/CoreFiles/Widgets/ShopWidget/W_Shop.W_Shop_C:ChangeCategory",
            function(selfParam)
                local shop = selfParam:get()
                if not shop or not shop:IsValid() then return end
                ExecuteWithDelay(40, function()
                    ExecuteInGameThread(function()
                        injectMultiSawIntoShop(shop)
                    end)
                end)
            end)
    end)

    -- Detect when player checks out & spawns bought "5-Slot Sawmill" items!
    pcall(function()
        RegisterHook("/Game/CoreFiles/Widgets/ShopWidget/W_Shop.W_Shop_C:SpawnItems",
            function(selfParam)
                local shop = selfParam:get()
                if not shop or not shop:IsValid() then return end
                local count = 0
                pcall(function()
                    local cart = shop.ItemsInCart
                    if not cart then return end
                    cart:ForEach(function(_, elem)
                        local item = elem and elem:get() or nil
                        if item then
                            local okN, ne = pcall(function() return item.NameEqual_38_57AABE70475C0E2C2D0008845C7B831E end)
                            if okN and ne and ne:ToString() == MULTISAW_SHOP_TAG then
                                local amt = math.max(1, math.floor((item.Amount_44_C4E7AEEC4A7C1692352288A6CF0002CB or 1) + 0.5))
                                count = count + amt
                            end
                        end
                    end)
                end)
                if count > 0 then
                    pendingShopMultiSaws = pendingShopMultiSaws + count
                    pendingShopExpireAt  = os.clock() + 10.0
                    log(string.format("Hardware Store: Player bought %d separate 5-Slot Sawmill(s)!", count))

                    -- Scan at 150ms, 600ms, 1400ms, 2500ms for the freshly spawned unplaced box near shop!
                    local remaining = count
                    for _, delayMs in ipairs({ 150, 600, 1400, 2500 }) do
                        ExecuteWithDelay(delayMs, function()
                            ExecuteInGameThread(function()
                                if remaining > 0 then
                                    local got = claimNearestBoughtMultiSaw(shop, remaining)
                                    remaining = remaining - got
                                    if got > 0 then
                                        pendingShopMultiSaws = math.max(0, pendingShopMultiSaws - got)
                                    end
                                end
                            end)
                        end)
                    end
                end
            end)
    end)

    log("Hardware Store hooks registered (separate '5-Slot Sawmill' $1500 ready).")
end

-- ============================================================================
-- FEATURE 1: NO COLLISION WITH PLANTED CROPS (EVENT-DRIVEN, ZERO POLLING LAG)
-- ============================================================================
local plantHooksRegistered = false
local worldScannedForCrops = false
local followUpScanDone = false
local lastCropCount = 0

local function isPlantedCropClass(clsFull)
    if not clsFull then return false end
    local lower = string.lower(clsFull)
    if string.find(lower, "/farmingsystem/blueprints/plant_types/", 1, true) then return true end
    if string.find(lower, "_bush_c", 1, true)
        or string.find(lower, "_vine_c", 1, true)
        or string.find(lower, "_stake_c", 1, true)
        or string.find(lower, "pineapple_head_c", 1, true) then
        return true
    end
    return false
end

local function applyNoCollisionToPlant(actor)
    if not actor or not actor:IsValid() or isCDO(actor) then return end
    local okM, mesh = pcall(function() return actor.Plant_Mesh end)
    if okM and mesh and mesh:IsValid() then
        pcall(function() mesh:SetCollisionResponseToChannel(ECC_WORLD_DYNAMIC, ECR_IGNORE) end)
    end
end

local function scanAllExistingCropsOnce()
    if not config.NoCropCollision or not config.NoCropCollision.Enabled then return end
    local actors = FindAllOf("Actor")
    if not actors then return end
    local count = 0
    for i = 1, #actors do
        local actor = actors[i]
        if actor and actor:IsValid() and not isCDO(actor) then
            if isPlantedCropClass(getClassFullName(actor)) then
                count = count + 1
                applyNoCollisionToPlant(actor)
            end
        end
    end
    if count ~= lastCropCount then
        lastCropCount = count
        log(string.format("NoCropCollision applied to %d planted crop(s).", count))
    end
end

local function tryRegisterPlantHooks()
    if plantHooksRegistered then return end
    if not config.NoCropCollision or not config.NoCropCollision.Enabled then
        plantHooksRegistered = true
        return
    end
    local masterClass = StaticFindObject("/Game/FarmingSystem/Blueprints/Masters/BP_Farming_Master.BP_Farming_Master_C")
    if not masterClass or not masterClass:IsValid() then return end
    plantHooksRegistered = true

    pcall(function()
        RegisterHook("/Game/FarmingSystem/Blueprints/Masters/BP_Farming_Master.BP_Farming_Master_C:ReceiveBeginPlay",
            function(selfParam)
                local plant = selfParam:get()
                if plant and plant:IsValid() then applyNoCollisionToPlant(plant) end
            end)
    end)
    pcall(function()
        RegisterHook("/Game/FarmingSystem/Blueprints/Masters/BP_Farming_Master.BP_Farming_Master_C:Set_Plant_To_Stage_Index",
            function(selfParam)
                local plant = selfParam:get()
                if plant and plant:IsValid() then applyNoCollisionToPlant(plant) end
            end)
    end)
    log("NoCropCollision event hooks registered.")
end

-- ============================================================================
-- FEATURE 3 STATE: MULTI-LOG VISUAL CARRY (UP TO 5 LOGS IN ARMS)
-- ============================================================================
local carryPrimary       = nil
local carryExtras        = {}
local carryExtraSet      = {}
local suppressDropUntil  = 0.0
local hudPromptActive    = false
local lastHudPrompt      = ""
local logHooksRegistered = false

local function setAimHudPrompt(charRef, text)
    if not charRef or not charRef:IsValid() then return end
    pcall(function()
        local hud = charRef.AimHudRef
        if not hud or not hud:IsValid() then return end
        local w = hud.MainHUD
        if not w or not w:IsValid() then return end
        local tree = w.WidgetTree
        if not tree or not tree:IsValid() then return end
        local all = tree.AllWidgets
        if not all then return end
        all:ForEach(function(_, elem)
            local obj = elem and elem:get() or nil
            if obj and obj:IsValid() then
                local n = obj:GetFName():ToString()
                if n == "TextBlock_Interact" or n == "InteractText" or n == "ActionText" then
                    if text and text ~= "" then
                        obj:SetText(FText(text))
                        obj:SetVisibility(0)
                    else
                        obj:SetText(FText(""))
                    end
                end
            end
        end)
    end)
end

local function showCarryHudPrompt(charRef, text)
    if not charRef or not charRef:IsValid() then return end
    if text == lastHudPrompt and hudPromptActive then return end
    lastHudPrompt = text
    hudPromptActive = true
    pcall(function()
        local hud = charRef.AimHudRef
        if hud and hud:IsValid() then
            local ok = pcall(function() hud:ShowInteractText(FText(text)) end)
            if not ok then setAimHudPrompt(charRef, text) end
        end
    end)
end

local function clearCarryHudPrompt(charRef)
    if not hudPromptActive then return end
    hudPromptActive = false
    lastHudPrompt = ""
    if not charRef or not charRef:IsValid() then return end
    pcall(function()
        local hud = charRef.AimHudRef
        if hud and hud:IsValid() then
            local ok = pcall(function() hud:HideInteractText() end)
            if not ok then setAimHudPrompt(charRef, "") end
        end
    end)
end

local function pruneInvalidExtras()
    local clean = {}
    carryExtraSet = {}
    for i = 1, #carryExtras do
        local a = carryExtras[i]
        if a and a:IsValid() then
            clean[#clean + 1] = a
            local addr = a:GetAddress()
            if addr then carryExtraSet[addr] = true end
        end
    end
    carryExtras = clean
end

local function disableAllLogCollisions(logActor)
    if not logActor or not logActor:IsValid() then return end
    pcall(function() logActor:SetActorEnableCollision(false) end)
    pcall(function() logActor:SetReplicateMovement(false) end)
    pcall(function()
        local em = logActor.mainmesh
        if em and em:IsValid() then
            em:SetSimulatePhysics(false)
            em:SetCollisionEnabled(0)
            em:SetCollisionResponseToAllChannels(0)
        end
    end)
    pcall(function()
        local box = logActor.OverlapCheckBox
        if box and box:IsValid() then
            box:SetCollisionEnabled(0)
            box:SetCollisionResponseToAllChannels(0)
        end
    end)
end

local function reattachBundleToPrimary(primaryLog)
    if not primaryLog or not primaryLog:IsValid() then return end
    pruneInvalidExtras()
    if #carryExtras == 0 then return end

    local okM, pMesh = pcall(function() return primaryLog.mainmesh end)
    if not okM or not pMesh or not pMesh:IsValid() then return end

    -- Prevent primary held log from colliding with player capsule (stops space-launches!)
    pcall(function() pMesh:SetCollisionResponseToChannel(ECC_WORLD_DYNAMIC, ECR_IGNORE) end)

    local pLoc   = primaryLog:K2_GetActorLocation()
    local pRot   = primaryLog:K2_GetActorRotation()
    local pRight = primaryLog:GetActorRightVector()
    local pUp    = primaryLog:GetActorUpVector()
    if not pLoc or not pRot or not pRight or not pUp then return end

    for i = 1, #carryExtras do
        local extra = carryExtras[i]
        local off = CARRY_OFFSETS[i] or CARRY_OFFSETS[#CARRY_OFFSETS]
        if extra and extra:IsValid() then
            pcall(function() extra:K2_DetachFromActor(1, 1, 1) end)
            disableAllLogCollisions(extra)
            local targetLoc = {
                X = pLoc.X + pRight.X * off.r + pUp.X * off.u,
                Y = pLoc.Y + pRight.Y * off.r + pUp.Y * off.u,
                Z = pLoc.Z + pRight.Z * off.r + pUp.Z * off.u,
            }
            pcall(function() extra:K2_SetActorLocationAndRotation(targetLoc, pRot, false, {}, true) end)
            pcall(function() extra:K2_AttachToComponent(pMesh, FName("None"), 1, 1, 1, false) end)
        end
    end
end

local function addLogToCarryBundle(primaryLog, groundLog)
    if not primaryLog or not primaryLog:IsValid() then return false end
    if not groundLog or not groundLog:IsValid() then return false end
    pruneInvalidExtras()
    local maxCarry = (config.MultiLogCarry and config.MultiLogCarry.MaxLogs) or 5
    if (1 + #carryExtras) >= maxCarry then return false end

    local gAddr = groundLog:GetAddress()
    if not gAddr or carryExtraSet[gAddr] then return false end
    if gAddr == primaryLog:GetAddress() then return false end

    carryPrimary = primaryLog
    carryExtras[#carryExtras + 1] = groundLog
    carryExtraSet[gAddr] = true
    reattachBundleToPrimary(primaryLog)
    log(string.format("MultiLogCarry: Carrying %d/%d logs visually!", 1 + #carryExtras, maxCarry))
    return true
end

local function dropAllExtraCarryLogs(refActor)
    pruneInvalidExtras()
    if #carryExtras == 0 then
        carryPrimary = nil
        return
    end

    local ch = getLocalChar()
    local charLoc = (ch and ch:IsValid()) and ch:K2_GetActorLocation() or nil
    local charFwd = (ch and ch:IsValid()) and ch:GetActorForwardVector() or { X = 1, Y = 0, Z = 0 }
    local charRgt = (ch and ch:IsValid()) and ch:GetActorRightVector()   or { X = 0, Y = 1, Z = 0 }

    local baseLoc = (refActor and refActor:IsValid()) and refActor:K2_GetActorLocation() or charLoc
    local baseRot = (refActor and refActor:IsValid()) and refActor:K2_GetActorRotation() or { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }
    local groundZ = (baseLoc and baseLoc.Z) or ((charLoc and charLoc.Z or 0.0) - 70.0)

    -- Always lay extra logs neatly side-by-side IN FRONT of the player (28cm apart, well clear of player capsule!)
    local anchorX = charLoc and (charLoc.X + charFwd.X * 125.0) or (baseLoc and baseLoc.X or 0.0)
    local anchorY = charLoc and (charLoc.Y + charFwd.Y * 125.0) or (baseLoc and baseLoc.Y or 0.0)
    -- Align dropped logs perpendicular to forward (parallel to charRgt) so they lie cleanly side-by-side with zero overlap!
    local logYaw = (ch and ch:IsValid() and ch:K2_GetActorRotation()) and ((ch:K2_GetActorRotation().Yaw or 0.0) + 90.0) or (baseRot.Yaw or 0.0)
    local cleanRot = { Pitch = 0.0, Yaw = logYaw, Roll = 0.0 }

    for i = 1, #carryExtras do
        local extra = carryExtras[i]
        if extra and extra:IsValid() then
            pcall(function() extra:K2_DetachFromActor(1, 1, 1) end)
            -- Space each log 28cm further forward so logs NEVER overlap each other or the player!
            local stepFwd = (i - 1) * 28.0
            local dropLoc = {
                X = anchorX + charFwd.X * stepFwd,
                Y = anchorY + charFwd.Y * stepFwd,
                Z = groundZ + 6.0,
            }
            pcall(function() extra:K2_SetActorLocationAndRotation(dropLoc, cleanRot, false, {}, true) end)
            pcall(function() extra:SetReplicateMovement(true) end)
            pcall(function() extra:SetActorEnableCollision(true) end)
            pcall(function()
                local box = extra.OverlapCheckBox
                if box and box:IsValid() then
                    box:SetCollisionEnabled(1) -- QueryOnly
                end
            end)
            pcall(function()
                local em = extra.mainmesh
                if em and em:IsValid() then
                    em:SetCollisionResponseToAllChannels(2) -- Block
                    -- Temporarily ignore player capsule (WorldDynamic=2) for 0.7s so dropping NEVER launches player!
                    em:SetCollisionResponseToChannel(ECC_WORLD_DYNAMIC, ECR_IGNORE)
                    em:SetCollisionEnabled(3)
                    em:SetSimulatePhysics(true)
                    em:SetPhysicsLinearVelocity({ X = 0.0, Y = 0.0, Z = 0.0 }, false, FName("None"))
                    em:SetPhysicsAngularVelocityInDegrees({ X = 0.0, Y = 0.0, Z = 0.0 }, false, FName("None"))
                end
            end)
            local logToRestore = extra
            ExecuteWithDelay(700, function()
                ExecuteInGameThread(function()
                    if logToRestore and logToRestore:IsValid() then
                        pcall(function()
                            local em = logToRestore.mainmesh
                            if em and em:IsValid() then
                                em:SetCollisionResponseToChannel(ECC_WORLD_DYNAMIC, 2) -- Block
                            end
                        end)
                    end
                end)
            end)
        end
    end

    carryExtras = {}
    carryExtraSet = {}
    carryPrimary = nil
end

local function popTopExtraCarryLog()
    pruneInvalidExtras()
    if #carryExtras == 0 then return nil end
    local extra = table.remove(carryExtras)
    local addr = extra and extra:GetAddress() or nil
    if addr then carryExtraSet[addr] = nil end
    pcall(function() extra:K2_DetachFromActor(1, 1, 1) end)
    return extra
end

local function promoteNextExtraToPrimary(charRef)
    pruneInvalidExtras()
    if #carryExtras == 0 then
        carryPrimary = nil
        return
    end
    local nextLog = table.remove(carryExtras, 1)
    local addr = nextLog and nextLog:GetAddress() or nil
    if addr then carryExtraSet[addr] = nil end
    if not nextLog or not nextLog:IsValid() or not charRef or not charRef:IsValid() then
        dropAllExtraCarryLogs(charRef)
        return
    end

    pcall(function() nextLog:K2_DetachFromActor(1, 1, 1) end)
    pcall(function() nextLog:SetActorEnableCollision(true) end)
    pcall(function()
        local em = nextLog.mainmesh
        if em and em:IsValid() then
            em:SetCollisionEnabled(3)
            em:SetSimulatePhysics(false)
        end
    end)

    pcall(function() nextLog:pickup(charRef, nextLog.mainmesh) end)
    carryPrimary = nextLog

    ExecuteWithDelay(110, function()
        ExecuteInGameThread(function()
            if carryPrimary and carryPrimary:IsValid() then
                reattachBundleToPrimary(carryPrimary)
            end
        end)
    end)
end

-- ============================================================================
-- FEATURE 2: SEPARATE 5-SLOT SAWMILL WITH INDEPENDENT SLOTS & GREEN ZONES
-- ============================================================================
local sawData = {}
local sawHooksRegistered = false

local function isSawActuallyPlaced(saw)
    if not saw or not saw:IsValid() or isCDO(saw) then return false end
    if not isRegisteredMultiSaw(saw) then return false end

    local okP, placed = pcall(function() return saw["bPlaced?"] end)
    if not okP or placed ~= true then return false end

    local okH, inHand = pcall(function() return saw["InHand?"] end)
    if okH and inHand == true then return false end

    local okD, dropped = pcall(function() return saw["Dropped?"] end)
    if okD and dropped == true then return false end

    local isBox = false
    pcall(function()
        local mm = saw.mainmesh
        if mm and mm:IsValid() then
            local sm = mm.StaticMesh
            if sm and sm:IsValid() then
                local fn = sm:GetFullName() or ""
                if string.find(fn, "Cardboard_Box", 1, true) then
                    isBox = true
                end
            end
        end
    end)
    if isBox then
        pcall(function()
            if saw.SM_Saw and saw.SM_Saw:IsValid() then
                saw.SM_Saw:SetVisibility(false, false)
            end
        end)
        return false
    end

    return true
end

local function sawLocalToWorld(saw, lx, ly, lz)
    local base = saw:K2_GetActorLocation()
    local fwd  = saw:GetActorForwardVector()
    local rgt  = saw:GetActorRightVector()
    local up   = saw:GetActorUpVector()
    if not base or not fwd or not rgt or not up then return nil end
    return {
        X = base.X + fwd.X * lx + rgt.X * ly + up.X * lz,
        Y = base.Y + fwd.Y * lx + rgt.Y * ly + up.Y * lz,
        Z = base.Z + fwd.Z * lx + rgt.Z * ly + up.Z * lz,
    }
end

local function spawnVisualMeshActor(world, mesh, loc, rot, matOverride)
    if not world or not world:IsValid() or not mesh or not mesh:IsValid() then return nil end
    local smaClass = StaticFindObject("/Script/Engine.StaticMeshActor")
    if not smaClass or not smaClass:IsValid() then return nil end

    local ok, actor = pcall(function()
        return world:SpawnActor(smaClass, loc, rot)
    end)
    if not ok or not actor or not actor:IsValid() then return nil end

    pcall(function() actor:SetActorEnableCollision(false) end)
    pcall(function() actor["RamaSave_ShouldSaveActor"] = false end)
    pcall(function()
        local smc = actor.StaticMeshComponent
        if smc and smc:IsValid() then
            smc:SetMobility(2)
            smc:SetStaticMesh(mesh)
            smc:SetCollisionEnabled(0)
            if matOverride and matOverride:IsValid() then
                smc:SetMaterial(0, matOverride)
            end
        end
    end)
    return actor
end

local function cleanupSawEntry(key)
    local d = sawData[key]
    if not d then return end
    if d.blades then
        for i = 1, #d.blades do
            local b = d.blades[i]
            if b and b:IsValid() then pcall(function() b:K2_DestroyActor() end) end
        end
    end
    if d.slots then
        for i = 1, #d.slots do
            local s = d.slots[i]
            if s.logActor and s.logActor:IsValid() then pcall(function() s.logActor:K2_DestroyActor() end) end
            if s.previewActor and s.previewActor:IsValid() then pcall(function() s.previewActor:K2_DestroyActor() end) end
        end
    end
    sawData[key] = nil
end

local function cleanupMultiSawVisuals(saw)
    if not saw or not saw:IsValid() then return end
    local key = saw:GetAddress()
    if key then cleanupSawEntry(key) end
end

local function getActiveSawCount(saw)
    if not saw or not saw:IsValid() then return 0 end
    local count = 0
    local okAnim, isAnim = pcall(function() return saw["AnimatedTrunk?"] end)
    local okRef, logRef  = pcall(function() return saw.WoodLogRef end)
    if (okAnim and isAnim == true) or (okRef and logRef and logRef:IsValid()) then
        count = count + 1
    end
    local key = saw:GetAddress()
    local d = key and sawData[key] or nil
    if d and d.slots then
        for i = 1, #d.slots do
            if d.slots[i].active then count = count + 1 end
        end
    end
    return count
end

local function getSawTrunkWorldRot(saw)
    local okT, trunk = pcall(function() return saw.Trunk end)
    if okT and trunk and trunk:IsValid() then
        local r = trunk:K2_GetComponentRotation()
        if r then return r end
    end
    local ar = saw:K2_GetActorRotation() or { Pitch = 0, Yaw = 0, Roll = 0 }
    return { Pitch = ar.Pitch or 0, Yaw = (ar.Yaw or 0) + 90.0, Roll = -180.0 }
end

local function applyMultiSawVisuals(saw)
    if not config.TableSaw5Logs or not config.TableSaw5Logs.Enabled then return end
    if not saw or not saw:IsValid() or isCDO(saw) then return end
    if not isRegisteredMultiSaw(saw) then return end

    local key = saw:GetAddress()
    if not key then return end

    if not isSawActuallyPlaced(saw) then
        cleanupSawEntry(key)
        return
    end

    ensureSawAssets()

    if config.TableSaw5Logs.CustomVisual and cachedMultiSawMesh and cachedMultiSawMesh:IsValid() then
        pcall(function()
            local mm = saw.mainmesh
            if mm and mm:IsValid() then
                local curSM = mm.StaticMesh
                if not curSM or not curSM:IsValid() or curSM:GetAddress() ~= cachedMultiSawMesh:GetAddress() then
                    mm:SetStaticMesh(cachedMultiSawMesh)
                end
                -- Keep placed heavy sawmill planted firmly on the ground (never jumps when bumped with logs!)
                mm:SetSimulatePhysics(false)
            end
        end)
    end

    local existing = sawData[key]
    if existing and existing.blades and #existing.blades == 4 and existing.blades[1]:IsValid()
        and existing.slots and #existing.slots == 4 and existing.slots[1].logActor:IsValid() then
        existing.saw = saw
        return
    end

    cleanupSawEntry(key)

    local world = saw:GetWorld()
    if not world or not world:IsValid() then return end

    local greenMat = nil
    pcall(function()
        local pt = saw.PreviewTrunk
        if pt and pt:IsValid() then
            greenMat = pt:GetMaterial(0)
        end
    end)

    local blades = {}
    local slots  = {}

    -- 1. Spawn 4 extra spinning circular blades on SawScene at EXACT local relative offset (Roll X-axis)
    local okSS, sawScene = pcall(function() return saw.SawScene end)
    if okSS and sawScene and sawScene:IsValid() and cachedBladeMesh then
        local ssLoc = sawScene:K2_GetComponentLocation()
        local ssRot = sawScene:K2_GetComponentRotation()
        if ssLoc and ssRot then
            pcall(function() sawScene:K2_SetRelativeRotation({ Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }, false, {}, true) end)
            for i = 1, #SAW_SLOT_DX do
                local dx = SAW_SLOT_DX[i]
                local bAct = spawnVisualMeshActor(world, cachedBladeMesh, ssLoc, ssRot, nil)
                if bAct then
                    pcall(function() bAct:K2_AttachToComponent(sawScene, FName("None"), 0, 0, 0, false) end)
                    pcall(function()
                        bAct:K2_SetActorRelativeLocation({ X = dx - 18.82088, Y = -5.3199215, Z = -96.27472 }, false, {}, true)
                    end)
                    pcall(function()
                        bAct:K2_SetActorRelativeRotation({ Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }, false, {}, true)
                    end)
                    blades[#blades + 1] = bAct
                end
            end
        end
    end

    -- 2. Spawn 4 INDEPENDENT log actors + 4 translucent GREEN preview log actors (Slots #2..#5)
    local logRot = getSawTrunkWorldRot(saw)
    if cachedLogMesh and cachedLogMesh:IsValid() then
        for i = 1, #SAW_SLOT_DX do
            local dx = SAW_SLOT_DX[i]
            local startLoc = sawLocalToWorld(saw, SLOT_X_BASE + dx, SLOT_Y_START, SLOT_Z_LOCAL)
            if startLoc then
                local logAct = spawnVisualMeshActor(world, cachedLogMesh, startLoc, logRot, nil)
                local preAct = spawnVisualMeshActor(world, cachedLogMesh, startLoc, logRot, greenMat)
                if logAct then pcall(function() logAct:SetActorHiddenInGame(true) end) end
                if preAct then pcall(function() preAct:SetActorHiddenInGame(true) end) end
                slots[i] = {
                    slotNumber   = i + 1,
                    dx           = dx,
                    active       = false,
                    progress     = 0.0,
                    logActor     = logAct,
                    previewActor = preAct,
                }
            end
        end
    end

    sawData[key] = {
        saw              = saw,
        blades           = blades,
        slots            = slots,
        lastAddTime      = 0,
        lastWidgetText   = "",
        lastWidgetUpdate = 0,
    }
    log(string.format("MultiSaw v2.3 initialized! (separate 5-slot sawmill: %d blades, %d independent slots)", #blades, #slots))
end

local function updateSaw3DWidgetText(saw, force)
    if not saw or not saw:IsValid() or not isRegisteredMultiSaw(saw) then return end
    local key = saw:GetAddress()
    if not key then return end
    local d = sawData[key]
    if not d then return end

    local now = os.clock()
    if not force and (now - (d.lastWidgetUpdate or 0)) < 0.4 then return end
    d.lastWidgetUpdate = now

    local maxLogs = (config.TableSaw5Logs and config.TableSaw5Logs.MaxLogs) or 5
    local curCount = getActiveSawCount(saw)

    pcall(function()
        local wComp = saw.Widget
        if not wComp or not wComp:IsValid() then return end
        local userWidget = wComp:GetUserWidgetObject()
        if not userWidget or not userWidget:IsValid() then return end
        local tree = userWidget.WidgetTree
        if not tree or not tree:IsValid() then return end
        local allWidgets = tree.AllWidgets
        if not allWidgets then return end

        local updated = false
        allWidgets:ForEach(function(_, elem)
            if updated then return end
            local w = elem and elem:get() or nil
            if w and w:IsValid() then
                local wCls = getClassFullName(w)
                if wCls and string.find(wCls, "TextBlock", 1, true) then
                    local curText = w:GetText()
                    local baseStr = (curText and curText:ToString()) or ""
                    local cleanBase = string.gsub(baseStr, "%s*|%s*Колод:%s*%d+/%d+", "")
                    local newStr = string.format("%s | Колод: %d/%d", cleanBase, curCount, maxLogs)
                    if force or d.lastWidgetText ~= newStr or baseStr ~= newStr then
                        d.lastWidgetText = newStr
                        w:SetText(FText(newStr))
                    end
                    updated = true
                end
            end
        end)
    end)
end

local function spawnPlanksForSlot(saw, dx)
    if not saw or not saw:IsValid() then return end
    if not saw:HasAuthority() then return end

    local planksPerLog = (config.TableSaw5Logs and config.TableSaw5Logs.PlanksPerLog) or 2
    local world = saw:GetWorld()
    if not world or not world:IsValid() then return end

    local plankClass = StaticFindObject("/Game/CoreFiles/Blueprints/Actors/BP_WoodPlank.BP_WoodPlank_C")
    if not plankClass or not plankClass:IsValid() then return end

    local baseRot = { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }
    pcall(function()
        local sc = saw.Scene
        if sc and sc:IsValid() then
            local sr = sc:K2_GetComponentRotation()
            if sr then baseRot = { Pitch = 0.0, Yaw = sr.Yaw or 0.0, Roll = 0.0 } end
        end
    end)

    for p = 1, planksPerLog do
        local loc = sawLocalToWorld(saw, SLOT_X_BASE + dx + (p == 1 and -4.0 or 4.0), SLOT_Y_END + 10.0, 118.0 + (p - 1) * 10.0)
        if loc then
            pcall(function() world:SpawnActor(plankClass, loc, baseRot) end)
        end
    end
end

local function insertLogIntoExtraSlot(saw, slotIdx, charRef, heldPrimaryLog)
    if not saw or not saw:IsValid() or not isSawActuallyPlaced(saw) then return false end
    local key = saw:GetAddress()
    if not key then return false end
    local d = sawData[key]
    if not d or not d.slots then return false end

    local slot = d.slots[slotIdx]
    if not slot or slot.active then return false end

    local now = os.clock()
    if (now - (d.lastAddTime or 0)) < 0.2 then return false end

    local consumed = false
    local extraFromBundle = popTopExtraCarryLog()
    if extraFromBundle and extraFromBundle:IsValid() then
        pcall(function() extraFromBundle:SetActorHiddenInGame(true) end)
        pcall(function() extraFromBundle:SetActorEnableCollision(false) end)
        local toDel = extraFromBundle
        ExecuteWithDelay(200, function()
            ExecuteInGameThread(function()
                if toDel and toDel:IsValid() then pcall(function() toDel:K2_DestroyActor() end) end
            end)
        end)
        consumed = true
    elseif heldPrimaryLog and heldPrimaryLog:IsValid() then
        suppressDropUntil = now + 0.5
        if charRef and charRef:IsValid() then
            pcall(function() charRef["Clear Held Object"](charRef, false) end)
            pcall(function() charRef:DropObjectInHand() end)
            pcall(function() charRef:DisconnectHeldActorFromChar() end)
        end
        pcall(function() heldPrimaryLog:ObjectDropped(false) end)
        pcall(function() heldPrimaryLog:SetActorHiddenInGame(true) end)
        pcall(function() heldPrimaryLog:SetActorEnableCollision(false) end)
        pcall(function()
            local hm = heldPrimaryLog.mainmesh
            if hm and hm:IsValid() then
                hm:SetSimulatePhysics(false)
                hm:SetCollisionEnabled(0)
            end
        end)
        local logToDestroy = heldPrimaryLog
        ExecuteWithDelay(300, function()
            ExecuteInGameThread(function()
                if logToDestroy and logToDestroy:IsValid() then
                    pcall(function() logToDestroy:K2_DestroyActor() end)
                end
            end)
        end)
        carryPrimary = nil
        consumed = true
    end
    if not consumed then return false end

    d.lastAddTime = now
    slot.active   = true
    slot.progress = 0.0

    local startLoc = sawLocalToWorld(saw, SLOT_X_BASE + slot.dx, SLOT_Y_START, SLOT_Z_LOCAL)
    local logRot   = getSawTrunkWorldRot(saw)
    if slot.logActor and slot.logActor:IsValid() then
        if startLoc then
            pcall(function() slot.logActor:K2_SetActorLocationAndRotation(startLoc, logRot, false, {}, true) end)
        end
        pcall(function() slot.logActor:SetActorHiddenInGame(false) end)
    end
    if slot.previewActor and slot.previewActor:IsValid() then
        pcall(function() slot.previewActor:SetActorHiddenInGame(true) end)
    end

    pcall(function()
        if saw.CircularSaw_Cut_Wood and saw.CircularSaw_Cut_Wood:IsValid() then
            if not saw.CircularSaw_Cut_Wood:IsPlaying() then
                saw.CircularSaw_Cut_Wood:Play(0.0)
            end
        end
    end)

    updateSaw3DWidgetText(saw, true)
    log(string.format("MultiSaw: Started independent cut in Slot #%d!", slot.slotNumber))
    return true
end

local function findSawByAddr(targetAddr)
    local saws = FindAllOf("BP_TableSawCheap_C")
    if not saws then return nil end
    for i = 1, #saws do
        local a = saws[i]
        if a and a:IsValid() and a:GetAddress() == targetAddr and not isCDO(a) then
            return a
        end
    end
    return nil
end

local function findPrimaryHeldLogForChar(charRef)
    local logs = FindAllOf("BP_Log_C")
    if not logs then return nil end
    local charLoc = (charRef and charRef:IsValid()) and charRef:K2_GetActorLocation() or nil
    local bestLog = nil
    local bestDist = 300.0
    for i = 1, #logs do
        local actor = logs[i]
        if actor and actor:IsValid() and not isCDO(actor) then
            local addr = actor:GetAddress()
            if not (addr and carryExtraSet[addr]) then
                local okH, inHand = pcall(function() return actor["InHand?"] end)
                if okH and inHand == true then
                    if charLoc then
                        local ll = actor:K2_GetActorLocation()
                        if ll then
                            local dx = ll.X - charLoc.X
                            local dy = ll.Y - charLoc.Y
                            local dz = ll.Z - charLoc.Z
                            local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
                            if dist < bestDist then
                                bestDist = dist
                                bestLog = actor
                            end
                        end
                    else
                        return actor
                    end
                end
            end
        end
    end
    return bestLog
end

local function scanAllExistingSawsOnce()
    local saws = FindAllOf("BP_TableSawCheap_C")
    if not saws then return end
    for i = 1, #saws do
        local saw = saws[i]
        if saw and saw:IsValid() and not isCDO(saw) and isRegisteredMultiSaw(saw) then
            pcall(applyMultiSawVisuals, saw)
        end
    end
end

local function tryRegisterTableSawHooks()
    if sawHooksRegistered then return end
    if not config.TableSaw5Logs or not config.TableSaw5Logs.Enabled then
        sawHooksRegistered = true
        return
    end

    local sawClass = StaticFindObject("/Game/CoreFiles/Blueprints/Actors/BP_TableSawCheap.BP_TableSawCheap_C")
    if not sawClass or not sawClass:IsValid() then return end
    sawHooksRegistered = true

    -- Hook GetMesh so EVEN the green placement hologram preview shows our 5-Slot Sawmill mesh!
    pcall(function()
        RegisterHook("/Game/CoreFiles/Blueprints/Actors/BP_TableSawCheap.BP_TableSawCheap_C:GetMesh",
            function(selfParam, smParam)
                local saw = selfParam:get()
                if not saw or not saw:IsValid() or isCDO(saw) then return end
                if not isRegisteredMultiSaw(saw) then return end
                ensureSawAssets()
                if cachedMultiSawMesh and cachedMultiSawMesh:IsValid() and smParam then
                    pcall(function() smParam:set(cachedMultiSawMesh) end)
                end
            end)
    end)

    -- Claim newly spawned BP_TableSawCheap_C if player just bought "5-Slot Sawmill" in Hardware Store!
    pcall(function()
        RegisterHook("/Game/CoreFiles/Blueprints/Actors/BP_TableSawCheap.BP_TableSawCheap_C:ReceiveBeginPlay",
            function(selfParam)
                local saw = selfParam:get()
                if not saw or not saw:IsValid() or isCDO(saw) then return end
                if pendingShopMultiSaws > 0 and os.clock() <= pendingShopExpireAt then
                    pendingShopMultiSaws = pendingShopMultiSaws - 1
                    markAsMultiSaw(saw)
                    log("Hardware Store: Tagged newly purchased separate 5-Slot Sawmill!")
                end
                local key = saw:GetAddress()
                ExecuteWithDelay(180, function()
                    ExecuteInGameThread(function()
                        local s = findSawByAddr(key)
                        if s and isRegisteredMultiSaw(s) then pcall(applyMultiSawVisuals, s) end
                    end)
                end)
            end)
    end)

    local function hookVisualApply(fnName)
        pcall(function()
            RegisterHook("/Game/CoreFiles/Blueprints/Actors/BP_TableSawCheap.BP_TableSawCheap_C:" .. fnName,
                function(selfParam)
                    local saw = selfParam:get()
                    if not saw or not saw:IsValid() or isCDO(saw) then return end
                    if not isRegisteredMultiSaw(saw) then return end
                    -- Apply IMMEDIATELY on the exact same frame so vanilla rusty saw NEVER flashes!
                    pcall(applyMultiSawVisuals, saw)
                    local key = saw:GetAddress()
                    ExecuteWithDelay(60, function()
                        ExecuteInGameThread(function()
                            local s = findSawByAddr(key)
                            if s and isRegisteredMultiSaw(s) then pcall(applyMultiSawVisuals, s) end
                        end)
                    end)
                end)
        end)
    end
    hookVisualApply("CustomLoad")
    hookVisualApply("ActorFullyLoaded")
    hookVisualApply("VirtualOnRepPlaced")

    local function hookVisualCleanup(fnName)
        pcall(function()
            RegisterHook("/Game/CoreFiles/Blueprints/Actors/BP_TableSawCheap.BP_TableSawCheap_C:" .. fnName,
                function(selfParam)
                    local saw = selfParam:get()
                    if saw and saw:IsValid() and not isCDO(saw) then
                        cleanupMultiSawVisuals(saw)
                    end
                end)
        end)
    end
    hookVisualCleanup("pickup")
    hookVisualCleanup("VirtualOnRepHand")
    hookVisualCleanup("VirtualOnRepInVehicle")
    hookVisualCleanup("VirtualOnRepDropped")
    hookVisualCleanup("ObjectDropped")

    pcall(function()
        RegisterHook("/Game/CoreFiles/Blueprints/Actors/BP_TableSawCheap.BP_TableSawCheap_C:RPC_S_Interact",
            function(selfParam, charRefParam)
                local saw = selfParam:get()
                if not saw or not saw:IsValid() or isCDO(saw) then return end
                if not saw:HasAuthority() then return end

                local charRef = charRefParam and charRefParam:get() or nil
                local heldLog = findPrimaryHeldLogForChar(charRef)
                if not heldLog then return end

                local okAnim, isAnim = pcall(function() return saw["AnimatedTrunk?"] end)
                if not (okAnim and isAnim == true) then
                    pruneInvalidExtras()
                    if #carryExtras > 0 and carryPrimary and carryPrimary:IsValid()
                        and carryPrimary:GetAddress() == heldLog:GetAddress() then
                        suppressDropUntil = os.clock() + 0.5
                        ExecuteWithDelay(80, function()
                            ExecuteInGameThread(function()
                                promoteNextExtraToPrimary(charRef)
                            end)
                        end)
                    end
                end
            end)
    end)

    pcall(function()
        RegisterHook("/Game/CoreFiles/Blueprints/Actors/BP_TableSawCheap.BP_TableSawCheap_C:UpdateWidgetValue",
            function(selfParam)
                local saw = selfParam:get()
                if saw and saw:IsValid() and not isCDO(saw) and isRegisteredMultiSaw(saw) then
                    updateSaw3DWidgetText(saw, false)
                end
            end)
    end)

    log("TableSaw5Logs v2.3 hooks registered (separate 5-slot sawmill only; vanilla Cheap Table Saw untouched).")
end

-- ============================================================================
-- INDEPENDENT 5-SLOT ANIMATION LOOP (33ms / 30 FPS — ONLY MOVES ACTIVE SLOTS!)
-- ============================================================================
local sawTickBusy = false
local lastSawTickClock = os.clock()
LoopAsync(33, function()
    if sawTickBusy then return false end
    local hasAnyActive = false
    for _, d in pairs(sawData) do
        if d.slots then
            for i = 1, #d.slots do
                if d.slots[i].active then hasAnyActive = true; break end
            end
        end
        if hasAnyActive then break end
    end
    if not hasAnyActive then
        lastSawTickClock = os.clock()
        return false
    end

    sawTickBusy = true
    ExecuteInGameThread(function()
        local now = os.clock()
        local dt = now - lastSawTickClock
        if dt <= 0 or dt > 0.25 then dt = 0.033 end
        lastSawTickClock = now

        for key, d in pairs(sawData) do
            local saw = d.saw
            if not saw or not saw:IsValid() or not isSawActuallyPlaced(saw) then
                cleanupSawEntry(key)
            else
                local anyExtraActive = false
                local logRot = getSawTrunkWorldRot(saw)
                for i = 1, #d.slots do
                    local s = d.slots[i]
                    if s.active then
                        s.progress = s.progress + (dt / CUT_DURATION)
                        if s.progress >= 1.0 then
                            s.active   = false
                            s.progress = 0.0
                            if s.logActor and s.logActor:IsValid() then
                                pcall(function() s.logActor:SetActorHiddenInGame(true) end)
                            end
                            pcall(spawnPlanksForSlot, saw, s.dx)
                            updateSaw3DWidgetText(saw, true)
                        else
                            anyExtraActive = true
                            local curY = SLOT_Y_START + (SLOT_Y_END - SLOT_Y_START) * s.progress
                            local pos = sawLocalToWorld(saw, SLOT_X_BASE + s.dx, curY, SLOT_Z_LOCAL)
                            if pos and s.logActor and s.logActor:IsValid() then
                                pcall(function() s.logActor:K2_SetActorLocationAndRotation(pos, logRot, false, {}, true) end)
                            end
                        end
                    end
                end

                if anyExtraActive then
                    local okAnim, isAnim = pcall(function() return saw["AnimatedTrunk?"] end)
                    if not (okAnim and isAnim == true) then
                        pcall(function()
                            local ss = saw.SawScene
                            if ss and ss:IsValid() then
                                ss:K2_AddLocalRotation({ Pitch = 0.0, Yaw = 0.0, Roll = 350.0 * dt }, false, {}, true)
                            end
                        end)
                    end
                else
                    local okAnim, isAnim = pcall(function() return saw["AnimatedTrunk?"] end)
                    if not (okAnim and isAnim == true) then
                        pcall(function()
                            if saw.CircularSaw_Cut_Wood and saw.CircularSaw_Cut_Wood:IsValid()
                                and saw.CircularSaw_Cut_Wood:IsPlaying() then
                                saw.CircularSaw_Cut_Wood:Stop()
                            end
                        end)
                    end
                end
            end
        end
        sawTickBusy = false
    end)
    return false
end)

-- ============================================================================
-- FEATURE 3: MULTI-LOG CARRY (CLEAN [E] STACKING — ZERO LMB DROP CONFLICTS!)
-- ============================================================================
local function tryRegisterLogHooks()
    if logHooksRegistered then return end
    if not config.MultiLogCarry or not config.MultiLogCarry.Enabled then
        logHooksRegistered = true
        return
    end
    local logClass = StaticFindObject("/Game/CoreFiles/Blueprints/Actors/BP_Log.BP_Log_C")
    if not logClass or not logClass:IsValid() then return end
    logHooksRegistered = true

    -- When player drops the primary held log (LMB), cleanly lay all extra logs neatly on the ground!
    pcall(function()
        RegisterHook("/Game/CoreFiles/Blueprints/Actors/BP_Log.BP_Log_C:ObjectDropped",
            function(selfParam)
                local logActor = selfParam:get()
                if not logActor or not logActor:IsValid() then return end
                if os.clock() < suppressDropUntil then return end
                if carryPrimary and carryPrimary:IsValid()
                    and logActor:GetAddress() == carryPrimary:GetAddress() then
                    dropAllExtraCarryLogs(logActor)
                end
            end)
    end)

    pcall(function()
        RegisterHook("/Game/CoreFiles/Blueprints/Actors/BP_Log.BP_Log_C:pickup",
            function(selfParam)
                local newLog = selfParam:get()
                if newLog and newLog:IsValid() and not isCDO(newLog) then
                    carryPrimary = newLog
                end
            end)
    end)

    log("MultiLogCarry v2.9 hooks registered (clean [E] stacking up to 5 logs, clean LMB drop).")
end

local function getCameraOriginAndForward(pc, charRef)
    local camLoc, camRot = nil, nil
    if pc and pc:IsValid() then
        local okCM, cm = pcall(function() return pc.PlayerCameraManager end)
        if okCM and cm and cm:IsValid() then
            pcall(function() camLoc = cm:GetCameraLocation() end)
            pcall(function() camRot = cm:GetCameraRotation() end)
        end
    end
    if not camLoc and charRef and charRef:IsValid() then
        camLoc = charRef:K2_GetActorLocation()
        if camLoc then camLoc = { X = camLoc.X, Y = camLoc.Y, Z = camLoc.Z + 65.0 } end
        camRot = charRef:K2_GetActorRotation()
    end
    if not camLoc or not camRot then return nil, nil end

    local pitch = math.rad(camRot.Pitch or 0.0)
    local yaw   = math.rad(camRot.Yaw or 0.0)
    local cp = math.cos(pitch)
    return camLoc, {
        X = cp * math.cos(yaw),
        Y = cp * math.sin(yaw),
        Z = math.sin(pitch),
    }
end

local function findAimedGreenSlot(charRef, pc)
    local camLoc, fwd = getCameraOriginAndForward(pc, charRef)
    if not camLoc or not fwd then return nil, nil end

    local bestSaw, bestIdx, bestScore = nil, nil, 0.84
    for _, d in pairs(sawData) do
        local saw = d.saw
        if saw and saw:IsValid() and isSawActuallyPlaced(saw) and d.slots then
            for i = 1, #d.slots do
                local s = d.slots[i]
                if not s.active and s.previewActor and s.previewActor:IsValid() then
                    local pl = s.previewActor:K2_GetActorLocation()
                    if pl then
                        local dx = pl.X - camLoc.X
                        local dy = pl.Y - camLoc.Y
                        local dz = pl.Z - camLoc.Z
                        local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
                        if dist > 15.0 and dist < 350.0 then
                            local dot = (dx * fwd.X + dy * fwd.Y + dz * fwd.Z) / dist
                            if dot > bestScore then
                                bestScore = dot
                                bestSaw   = saw
                                bestIdx   = i
                            end
                        end
                    end
                end
            end
        end
    end
    return bestSaw, bestIdx
end

-- FIXED: Check butt (0), center (+83cm), AND tip (+166cm) along each 166cm BP_Log_C!
local function findAimedGroundLog(charRef, pc, primaryLog)
    local camLoc, fwd = getCameraOriginAndForward(pc, charRef)
    if not camLoc or not fwd then return nil end

    local logs = FindAllOf("BP_Log_C")
    if not logs then return nil end

    local pAddr = primaryLog and primaryLog:GetAddress() or nil
    local best, bestScore = nil, 0.76

    for i = 1, #logs do
        local a = logs[i]
        if a and a:IsValid() and not isCDO(a) then
            local addr = a:GetAddress()
            if addr ~= pAddr and not (addr and carryExtraSet[addr]) then
                local okH, inHand = pcall(function() return a["InHand?"] end)
                if not (okH and inHand == true) then
                    local ll = a:K2_GetActorLocation()
                    local lf = a:GetActorForwardVector() or { X = 1, Y = 0, Z = 0 }
                    if ll then
                        -- Sample 3 points along the 166cm log so aiming at ANY part of the log works!
                        for _, off in ipairs({ 0.0, 83.0, 166.0 }) do
                            local px = ll.X + lf.X * off
                            local py = ll.Y + lf.Y * off
                            local pz = ll.Z + lf.Z * off + 10.0
                            local dx = px - camLoc.X
                            local dy = py - camLoc.Y
                            local dz = pz - camLoc.Z
                            local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
                            if dist > 15.0 and dist < 380.0 then
                                local dot = (dx * fwd.X + dy * fwd.Y + dz * fwd.Z) / dist
                                if dot > bestScore then
                                    bestScore = dot
                                    best = a
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return best
end

local function updateGreenPreviewZones(charRef, hasLogInHand)
    local charLoc = (charRef and charRef:IsValid()) and charRef:K2_GetActorLocation() or nil
    for key, d in pairs(sawData) do
        local saw = d.saw
        if not saw or not saw:IsValid() or not isSawActuallyPlaced(saw) then
            cleanupSawEntry(key)
        elseif d.slots then
            local nearSaw = false
            if hasLogInHand and charLoc then
                local sl = saw:K2_GetActorLocation()
                if sl then
                    local dx = sl.X - charLoc.X
                    local dy = sl.Y - charLoc.Y
                    local dz = sl.Z - charLoc.Z
                    nearSaw = (dx * dx + dy * dy + dz * dz) < (520.0 * 520.0)
                end
            end
            for i = 1, #d.slots do
                local s = d.slots[i]
                if s.previewActor and s.previewActor:IsValid() then
                    local showGreen = nearSaw and (not s.active)
                    pcall(function() s.previewActor:SetActorHiddenInGame(not showGreen) end)
                end
            end
        end
    end
end

RegisterKeyBind(Key.E, function()
    ExecuteInGameThread(function()
        local charRef, pc = getLocalChar()
        if not charRef then return end

        local primary = findPrimaryHeldLogForChar(charRef)
        if not primary then return end
        carryPrimary = primary

        -- Priority 1: Aiming at a GREEN preview slot (#2..#5) on a placed 5-Slot Sawmill
        -- Fill ALL free slots (Slots #2..#5 + center Slot #1!) in ONE clean press!
        local saw, slotIdx = findAimedGreenSlot(charRef, pc)
        if saw and slotIdx then
            local key = saw:GetAddress()
            local d = key and sawData[key] or nil
            if d and d.slots then
                local order = { slotIdx }
                for i = 1, #d.slots do
                    if i ~= slotIdx then order[#order + 1] = i end
                end
                local loaded = 0
                for _, idx in ipairs(order) do
                    local curPrimary = (carryPrimary and carryPrimary:IsValid()) and carryPrimary or nil
                    pruneInvalidExtras()
                    if #carryExtras == 0 and not curPrimary then break end
                    d.lastAddTime = 0
                    if insertLogIntoExtraSlot(saw, idx, charRef, curPrimary) then
                        loaded = loaded + 1
                    end
                end

                -- Also fill center Slot #1 (vanilla Trunk) if we STILL have 1 log left in hand and Slot #1 is free!
                local stillPrimary = (carryPrimary and carryPrimary:IsValid()) and carryPrimary or nil
                if stillPrimary then
                    local okAnim, isAnim = pcall(function() return saw["AnimatedTrunk?"] end)
                    if not (okAnim and isAnim == true) then
                        suppressDropUntil = os.clock() + 0.5
                        if charRef and charRef:IsValid() then
                            pcall(function() charRef["Clear Held Object"](charRef, false) end)
                            pcall(function() charRef:DropObjectInHand() end)
                            pcall(function() charRef:DisconnectHeldActorFromChar() end)
                        end
                        pcall(function() stillPrimary:ObjectDropped(false) end)
                        pcall(function() stillPrimary:SetActorHiddenInGame(true) end)
                        pcall(function() stillPrimary:SetActorEnableCollision(false) end)
                        pcall(function()
                            local hm = stillPrimary.mainmesh
                            if hm and hm:IsValid() then
                                hm:SetSimulatePhysics(false)
                                hm:SetCollisionEnabled(0)
                            end
                        end)
                        local logToDestroy = stillPrimary
                        ExecuteWithDelay(300, function()
                            ExecuteInGameThread(function()
                                if logToDestroy and logToDestroy:IsValid() then
                                    pcall(function() logToDestroy:K2_DestroyActor() end)
                                end
                            end)
                        end)
                        carryPrimary = nil
                        pcall(function() saw["AnimatedTrunk?"] = true end)
                        pcall(function() saw:StartAnimation() end)
                        loaded = loaded + 1
                    end
                end

                if loaded > 0 then
                    updateSaw3DWidgetText(saw, true)
                    log(string.format("MultiSaw: Batch-loaded %d log(s) into saw (including center Slot #1)!", loaded))
                    return
                end
            else
                insertLogIntoExtraSlot(saw, slotIdx, charRef, primary)
                return
            end
        end

        -- Priority 2: Pick up another ground log into visual 5-log arm bundle!
        if config.MultiLogCarry and config.MultiLogCarry.Enabled then
            local maxCarry = config.MultiLogCarry.MaxLogs or 5
            pruneInvalidExtras()
            if (1 + #carryExtras) < maxCarry then
                local groundLog = findAimedGroundLog(charRef, pc, primary)
                if groundLog and groundLog:IsValid() then
                    addLogToCarryBundle(primary, groundLog)
                end
            end
        end
    end)
end)

local monitorBusy = false
LoopAsync(150, function()
    if monitorBusy then return false end
    monitorBusy = true
    ExecuteInGameThread(function()
        local charRef, pc = getLocalChar()
        if not charRef then
            updateGreenPreviewZones(nil, false)
            monitorBusy = false
            return
        end

        local primary = findPrimaryHeldLogForChar(charRef)
        local hasLog = (primary ~= nil)

        updateGreenPreviewZones(charRef, hasLog)

        if not hasLog then
            if #carryExtras > 0 and os.clock() >= suppressDropUntil then
                dropAllExtraCarryLogs(charRef)
            end
            clearCarryHudPrompt(charRef)
            monitorBusy = false
            return
        end

        carryPrimary = primary
        pruneInvalidExtras()
        -- Continuously enforce zero collision/physics on carried extras so Co-op replication NEVER launches player into space!
        if #carryExtras > 0 then
            pcall(function()
                local pm = primary.mainmesh
                if pm and pm:IsValid() then
                    pm:SetCollisionResponseToChannel(ECC_WORLD_DYNAMIC, ECR_IGNORE)
                end
            end)
            for i = 1, #carryExtras do
                disableAllLogCollisions(carryExtras[i])
            end
        end
        local carryCount = 1 + #carryExtras
        local maxCarry   = (config.MultiLogCarry and config.MultiLogCarry.MaxLogs) or 5

        local saw, slotIdx = findAimedGreenSlot(charRef, pc)
        if saw and slotIdx then
            if carryCount > 1 then
                showCarryHudPrompt(charRef, string.format("[E] Завантажити колоди в пилку (%d шт.)", carryCount))
            else
                showCarryHudPrompt(charRef, string.format("[E] Покласти колоду в слот #%d", slotIdx + 1))
            end
        elseif carryCount < maxCarry then
            local gLog = findAimedGroundLog(charRef, pc, primary)
            if gLog then
                showCarryHudPrompt(charRef, string.format("[E] Взяти колоду (%d/%d)", carryCount + 1, maxCarry))
            else
                clearCarryHudPrompt(charRef)
            end
        else
            clearCarryHudPrompt(charRef)
        end

        monitorBusy = false
    end)
    return false
end)

-- ============================================================================
-- INIT MONITOR (REGISTERS ALL HOOKS + RUNS INITIAL SCANS, THEN STOPS!)
-- ============================================================================
local initInFlight = false
LoopAsync(2500, function()
    if initInFlight then return false end
    if sawHooksRegistered and plantHooksRegistered and logHooksRegistered and shopHooksRegistered
        and worldScannedForCrops and followUpScanDone then
        return true
    end
    initInFlight = true
    ExecuteInGameThread(function()
        pcall(tryRegisterPlantHooks)
        pcall(tryRegisterTableSawHooks)
        pcall(tryRegisterLogHooks)
        pcall(tryRegisterShopHooks)
        if sawHooksRegistered then
            pcall(scanAllExistingSawsOnce)
        end
        if plantHooksRegistered and not worldScannedForCrops then
            worldScannedForCrops = true
            pcall(scanAllExistingCropsOnce)
            ExecuteWithDelay(5000, function()
                ExecuteInGameThread(function()
                    pcall(scanAllExistingCropsOnce)
                    pcall(scanAllExistingSawsOnce)
                    followUpScanDone = true
                end)
            end)
        end
        initInFlight = false
    end)
    return false
end)

-- ============================================================================
-- DEBUG HOTKEY [F11]: SPAWN SEPARATE 5-SLOT SAWMILL (100% FUEL) + 5 TEST LOGS
-- ============================================================================
RegisterKeyBind(Key.F11, function()
    ExecuteInGameThread(function()
        local charRef, _ = getLocalChar()
        if not charRef or not charRef:IsValid() then return end

        local world = charRef:GetWorld()
        if not world or not world:IsValid() then return end

        local sawClass = StaticFindObject("/Game/CoreFiles/Blueprints/Actors/BP_TableSawCheap.BP_TableSawCheap_C")
        if not sawClass or not sawClass:IsValid() then return end

        local cLoc = charRef:K2_GetActorLocation()
        local cFwd = charRef:GetActorForwardVector()
        local cRgt = charRef:GetActorRightVector()
        local cRot = charRef:K2_GetActorRotation()
        if not cLoc or not cFwd or not cRgt then return end

        local spawnLoc = {
            X = cLoc.X + cFwd.X * 260.0,
            Y = cLoc.Y + cFwd.Y * 260.0,
            Z = cLoc.Z - 88.0,
        }
        local spawnRot = { Pitch = 0.0, Yaw = (cRot and cRot.Yaw or 0.0), Roll = 0.0 }

        local okS, saw = pcall(function() return world:SpawnActor(sawClass, spawnLoc, spawnRot) end)
        if not okS or not saw or not saw:IsValid() then return end

        markAsMultiSaw(saw)
        ensureSawAssets()
        pcall(function() saw["bPlaced?"] = true end)
        pcall(function() saw["InHand?"]  = false end)
        pcall(function() saw["Dropped?"] = false end)
        pcall(function() saw.ActorState  = 3 end)
        pcall(function() saw:VirtualOnRepPlaced() end)
        if cachedMultiSawMesh and cachedMultiSawMesh:IsValid() then
            pcall(function()
                if saw.mainmesh and saw.mainmesh:IsValid() then
                    saw.mainmesh:SetStaticMesh(cachedMultiSawMesh)
                end
            end)
        end
        pcall(function()
            if saw.SM_Saw and saw.SM_Saw:IsValid() then
                saw.SM_Saw:SetVisibility(true, false)
            end
        end)

        pcall(function()
            local fc = saw.FuelComponent
            if fc and fc:IsValid() then
                local maxF = fc.MaxFuel
                if not maxF or maxF <= 0 then maxF = 100.0 end
                fc.CurrentFuel = maxF
                pcall(function() fc:FillUpFuel(maxF) end)
                pcall(function() fc:RS_ReplicateFuel(maxF) end)
            end
        end)
        pcall(function() saw:UpdateWidgetValue() end)

        local key = saw:GetAddress()
        ExecuteWithDelay(200, function()
            ExecuteInGameThread(function()
                local s = findSawByAddr(key)
                if s then
                    markAsMultiSaw(s)
                    pcall(function()
                        local fc = s.FuelComponent
                        if fc and fc:IsValid() then
                            local maxF = fc.MaxFuel
                            if not maxF or maxF <= 0 then maxF = 100.0 end
                            fc.CurrentFuel = maxF
                            pcall(function() fc:RS_ReplicateFuel(maxF) end)
                        end
                    end)
                    pcall(applyMultiSawVisuals, s)
                    pcall(updateSaw3DWidgetText, s, true)
                end
            end)
        end)

        local logClass = StaticFindObject("/Game/CoreFiles/Blueprints/Actors/BP_Log.BP_Log_C")
        if logClass and logClass:IsValid() then
            for i = 1, 5 do
                local lLoc = {
                    X = spawnLoc.X + cRgt.X * (150.0 + i * 28.0),
                    Y = spawnLoc.Y + cRgt.Y * (150.0 + i * 28.0),
                    Z = spawnLoc.Z + 45.0,
                }
                pcall(function() world:SpawnActor(logClass, lLoc, spawnRot) end)
            end
        end

        log("DEBUG [F11]: Spawned separate 5-Slot Sawmill (100% fuel) + 5 test logs!")
    end)
end)

-- Periodic lightweight Co-op sync (every 2s): catches any 5-Slot Sawmill bought/placed by the OTHER player!
local coopSyncBusy = false
LoopAsync(2000, function()
    if coopSyncBusy or not sawHooksRegistered then return false end
    coopSyncBusy = true
    ExecuteInGameThread(function()
        local saws = FindAllOf("BP_TableSawCheap_C")
        if saws then
            for i = 1, #saws do
                local s = saws[i]
                if s and s:IsValid() and not isCDO(s) and isRegisteredMultiSaw(s) then
                    local key = s:GetAddress()
                    if key and not sawData[key] and isSawActuallyPlaced(s) then
                        pcall(applyMultiSawVisuals, s)
                    end
                end
            end
        end
        coopSyncBusy = false
    end)
    return false
end)

log("RanchQoL v3.0 Loaded! (Co-op Synced 5-Slot Sawmill $1500 + Anti-Space-Launch Log Carry + Clean [E] Stack)")
