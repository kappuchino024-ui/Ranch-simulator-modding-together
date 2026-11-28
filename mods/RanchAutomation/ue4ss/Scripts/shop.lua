-- RanchAutomation v0.1 — Runtime Hardware Store Injection + Custom Ore Crate Visuals
-- Follows RanchQoL's non-destructive W_Shop_C hook pattern (zero DT_HardwareStore overwrite).

local config = require("config")
local state = require("state")
local hud = require("hud")

local M = {}

local function log(msg)
    print("[RanchAutomation] " .. tostring(msg) .. "\n")
end

local function delayOnGameThread(ms, fn)
    if ExecuteInGameThreadWithDelay then
        ExecuteInGameThreadWithDelay(ms, fn)
    elseif ExecuteWithDelay then
        ExecuteWithDelay(ms, function()
            ExecuteInGameThread(fn)
        end)
    else
        ExecuteInGameThread(fn)
    end
end

local hooksRegistered = false
local cachedCrateMesh = nil
local cachedCrateMat = nil
local appliedCrateGuids = {}

local function isCDO(obj)
    if not obj or not obj:IsValid() then return true end
    local ok, fn = pcall(function() return obj:GetFullName() end)
    return (not ok or not fn or string.find(fn, "Default__", 1, true) ~= nil)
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

local function ensureCrateAssets()
    if not (cachedCrateMesh and cachedCrateMesh:IsValid()) then
        cachedCrateMesh = loadAssetBlocking(config.ASSETS.SM_ORE_CRATE)
    end
    if not (cachedCrateMat and cachedCrateMat:IsValid()) then
        cachedCrateMat = loadAssetBlocking("/Game/Mods/RanchAutomation/MI_OreCrate.MI_OreCrate")
    end
end

function M.getActorGuidStr(actor)
    if not actor or not actor:IsValid() then return nil end
    local g = nil
    pcall(function() g = actor.ActorUniqueGuid end)
    if not g then return nil end
    local okS, str = pcall(function()
        local a = tonumber(g.A) or 0
        local b = tonumber(g.B) or 0
        local c = tonumber(g.C) or 0
        local d = tonumber(g.D) or 0
        if a == 0 and b == 0 and c == 0 and d == 0 then
            return nil
        end
        return string.format("%08X-%08X-%08X-%08X", a, b, c, d)
    end)
    if okS and str and str ~= "00000000-00000000-00000000-00000000" then
        return str
    end
    return nil
end

function M.isOreCrate(actor)
    if not actor or not actor:IsValid() or isCDO(actor) then return false end
    local okS, sc = pcall(function() return actor:GetActorScale3D() end)
    if okS and sc then
        if sc.Z >= 1.002 and sc.Z <= 1.004 then
            return true
        end
    end
    local g = M.getActorGuidStr(actor)
    if g and state.data.crates[g] ~= nil then
        return true
    end
    return false
end

local function applyOreCrateVisual(crate)
    if not crate or not crate:IsValid() then return end
    pcall(function() crate.ContainerTag = FName("ra_ore_crate_only") end)
    ensureCrateAssets()
    if not (cachedCrateMesh and cachedCrateMesh:IsValid()) then return end
    pcall(function()
        local meshComp = crate.mainmesh
        if meshComp and meshComp:IsValid() then
            meshComp:SetStaticMesh(cachedCrateMesh)
            if cachedCrateMat and cachedCrateMat:IsValid() then
                meshComp:SetMaterial(0, cachedCrateMat)
            end
        end
    end)
end

local function addShopEntry(shop, listItems, grid, templateObj, tag, displayName, price, texPath)
    local itemObjClass = templateObj:GetClass()
    if not itemObjClass or not itemObjClass:IsValid() then return end
    local newObj = StaticConstructObject(itemObjClass, shop)
    if not newObj or not newObj:IsValid() then return end

    local src = templateObj.ShopItem
    local dst = newObj.ShopItem
    dst.Name_2_6F690F4B49A6ACC8364A72BD676777BD           = FText(displayName)
    dst.NameEqual_38_57AABE70475C0E2C2D0008845C7B831E     = FName(tag)

    local iconTex = loadAssetBlocking(texPath)
    if iconTex and iconTex:IsValid() then
        dst.Image_5_4D6D6B2E46B1F6D667E283BBC74F8E45      = iconTex
    else
        dst.Image_5_4D6D6B2E46B1F6D667E283BBC74F8E45      = src.Image_5_4D6D6B2E46B1F6D667E283BBC74F8E45
    end

    dst.Price_8_8D1E308C48B2CD264D5506A2B4175887          = price
    dst.Class_11_4F67C12F49CBC809A95B90B31DB0ECB6         = src.Class_11_4F67C12F49CBC809A95B90B31DB0ECB6
    dst.Amount_44_C4E7AEEC4A7C1692352288A6CF0002CB        = src.Amount_44_C4E7AEEC4A7C1692352288A6CF0002CB
    dst.MaxAmount_45_76419A5145064527DB2437B723738A49     = src.MaxAmount_45_76419A5145064527DB2437B723738A49
    dst["Stacked?_19_EBFCDBED4FBE03526506C6A8E295BAE9"]   = false
    dst["Available?_28_AEA92C7B4FD44B6BC177B19F5AA5B139"] = true
    dst["Animal?_31_AFAA344C4A8C54900C5703A16C767860"]    = false
    dst["Sellable?_43_9B45FC974C68BB75AA9DB49BEB527A2C"]  = true
    pcall(function()
        dst.Category_46_9A42DB664B2F7DDD5DFACC95811EB5C3  = src.Category_46_9A42DB664B2F7DDD5DFACC95811EB5C3
    end)

    newObj.TileView = grid
    newObj.W_Shop = shop
    grid:AddItem(newObj)
end

local function injectShopItems(shop)
    if not shop or not shop:IsValid() then return end
    pcall(function()
        local listItems = shop.ListItems
        local grid = shop.ItemsGrid
        if not listItems or not grid or not grid:IsValid() then return end

        local axeTemplate = nil
        local coolerTemplate = nil
        local hasPick = false
        local hasCrate = false

        local function scanElem(elem)
            local obj = elem and elem:get() or nil
            if obj and obj:IsValid() then
                local okN, ne = pcall(function() return obj.ShopItem.NameEqual_38_57AABE70475C0E2C2D0008845C7B831E end)
                if okN and ne then
                    local ns = ne:ToString()
                    if ns == config.SHOP.TAG_PICKAXE then hasPick = true
                    elseif ns == config.SHOP.TAG_CRATE then hasCrate = true
                    elseif ns == "Axe" or ns == "axe" then axeTemplate = obj
                    elseif ns == "cooler" or ns == "Cooler" then coolerTemplate = obj end
                end
            end
        end

        listItems:ForEach(function(_, elem) scanElem(elem) end)
        pcall(function()
            local gridItems = grid:GetListItems()
            if gridItems then gridItems:ForEach(function(_, elem) scanElem(elem) end) end
        end)

        if not hasPick and axeTemplate then
            addShopEntry(shop, listItems, grid, axeTemplate, config.SHOP.TAG_PICKAXE,
                "Steel Pickaxe (Tier 1)", config.SHOP.PRICE_PICKAXE, config.ASSETS.TEX_SHOP_PICK)
        end
        if not hasCrate and coolerTemplate then
            addShopEntry(shop, listItems, grid, coolerTemplate, config.SHOP.TAG_CRATE,
                "Ore Crate (30 cap.)", config.SHOP.PRICE_CRATE, config.ASSETS.TEX_SHOP_CRATE)
        end
    end)
end

local function getShopRefLoc(shop)
    local refLoc = nil
    pcall(function()
        if shop and shop:IsValid() and shop.ShopSellAreaRef and shop.ShopSellAreaRef:IsValid() then
            refLoc = shop.ShopSellAreaRef:K2_GetActorLocation()
        end
    end)
    return refLoc
end

local function claimBoughtPickaxeCarrier(shop, needed)
    if needed <= 0 then return 0 end
    local refLoc = getShopRefLoc(shop)
    local axes = FindAllOf("BP_AxeItem_C")
    if not axes or not refLoc then return 0 end
    local removed = 0
    for i = 1, #axes do
        if removed >= needed then break end
        local a = axes[i]
        if a and a:IsValid() and not isCDO(a) then
            local okL, al = pcall(function() return a:K2_GetActorLocation() end)
            if okL and al then
                local dx, dy, dz = al.X - refLoc.X, al.Y - refLoc.Y, al.Z - refLoc.Z
                if math.sqrt(dx * dx + dy * dy + dz * dz) < 2200.0 then
                    pcall(function() a:K2_DestroyActor() end)
                    removed = removed + 1
                end
            end
        end
    end
    return removed
end

local function claimBoughtOreCrates(shop, needed)
    if needed <= 0 then return 0 end
    local refLoc = getShopRefLoc(shop)
    local coolers = FindAllOf("BP_Cooler_C")
    if not coolers then return 0 end

    local candidates = {}
    for i = 1, #coolers do
        local c = coolers[i]
        if c and c:IsValid() and not isCDO(c) and not M.isOreCrate(c) then
            local okV, inVeh = pcall(function() return c["InVehicle?"] end)
            local okH, inHand = pcall(function() return c["InHand?"] end)
            if not (okV and inVeh) and not (okH and inHand) then
                local dist = 0.0
                if refLoc then
                    local okL, cl = pcall(function() return c:K2_GetActorLocation() end)
                    if okL and cl then
                        local dx, dy, dz = cl.X - refLoc.X, cl.Y - refLoc.Y, cl.Z - refLoc.Z
                        dist = math.sqrt(dx * dx + dy * dy + dz * dz)
                    end
                end
                if dist < 2400.0 then
                    candidates[#candidates + 1] = { actor = c, dist = dist }
                end
            end
        end
    end

    table.sort(candidates, function(x, y) return x.dist < y.dist end)
    local claimed = 0
    for i = 1, math.min(needed, #candidates) do
        local c = candidates[i].actor
        local s = config.SHOP.CRATE_SCALE
        pcall(function() c:SetActorScale3D({ X = s, Y = s, Z = s }) end)
        local guidStr = M.getActorGuidStr(c)
        if guidStr then
            state.ensureCrate(guidStr)
            appliedCrateGuids[guidStr] = true
        end
        applyOreCrateVisual(c)
        claimed = claimed + 1
    end
    return claimed
end

function M.refreshAllCrateVisuals()
    local coolers = FindAllOf("BP_Cooler_C")
    if not coolers then return end
    for i = 1, #coolers do
        local c = coolers[i]
        if c and c:IsValid() and not isCDO(c) and M.isOreCrate(c) then
            local g = M.getActorGuidStr(c)
            if g then state.ensureCrate(g) end
            applyOreCrateVisual(c)
        end
    end
end

function M.tryRegisterHooks()
    if hooksRegistered then return end
    local shopClass = StaticFindObject("/Game/CoreFiles/Widgets/ShopWidget/W_Shop.W_Shop_C")
    if not shopClass or not shopClass:IsValid() then return end
    hooksRegistered = true

    pcall(function()
        RegisterHook("/Game/CoreFiles/Widgets/ShopWidget/W_Shop.W_Shop_C:ConstuctWidgetItemsInMainScreen",
            function(selfParam)
                local shop = selfParam:get()
                if not shop or not shop:IsValid() then return end
                delayOnGameThread(60, function() injectShopItems(shop) end)
            end)
    end)

    pcall(function()
        RegisterHook("/Game/CoreFiles/Widgets/ShopWidget/W_Shop.W_Shop_C:ChangeCategory",
            function(selfParam)
                local shop = selfParam:get()
                if not shop or not shop:IsValid() then return end
                delayOnGameThread(40, function() injectShopItems(shop) end)
            end)
    end)

    pcall(function()
        RegisterHook("/Game/CoreFiles/Widgets/ShopWidget/W_Shop.W_Shop_C:SpawnItems",
            function(selfParam)
                local shop = selfParam:get()
                if not shop or not shop:IsValid() then return end
                local pickCount = 0
                local crateCount = 0
                pcall(function()
                    local cart = shop.ItemsInCart
                    if not cart then return end
                    cart:ForEach(function(_, elem)
                        local item = elem and elem:get() or nil
                        if item then
                            local okN, ne = pcall(function() return item.NameEqual_38_57AABE70475C0E2C2D0008845C7B831E end)
                            if okN and ne then
                                local tag = ne:ToString()
                                local amt = math.max(1, math.floor((item.Amount_44_C4E7AEEC4A7C1692352288A6CF0002CB or 1) + 0.5))
                                if tag == config.SHOP.TAG_PICKAXE then
                                    pickCount = pickCount + amt
                                elseif tag == config.SHOP.TAG_CRATE then
                                    crateCount = crateCount + amt
                                end
                            end
                        end
                    end)
                end)

                if pickCount > 0 then
                    local unlocked = state.unlockToolTier(1)
                    if unlocked then
                        hud.toast("Куплена Стальная кирка (Тир 1)! Доступна добыча в Карьере и на Отмели.", 4.5)
                    else
                        hud.toast("Стальная кирка уже разблокирована (Тир " .. tostring(state.data.toolTier) .. ").", 3.5)
                    end
                    local remPick = pickCount
                    for _, dMs in ipairs({ 150, 500, 1200 }) do
                        delayOnGameThread(dMs, function()
                            if remPick > 0 then
                                remPick = remPick - claimBoughtPickaxeCarrier(shop, remPick)
                            end
                        end)
                    end
                end

                if crateCount > 0 then
                    hud.toast(string.format("Приобретён Ящик для руды x%d! Ищи на площадке выдачи.", crateCount), 4.0)
                    local remCrate = crateCount
                    for _, dMs in ipairs({ 150, 550, 1300, 2400 }) do
                        delayOnGameThread(dMs, function()
                            if remCrate > 0 then
                                remCrate = remCrate - claimBoughtOreCrates(shop, remCrate)
                            end
                        end)
                    end
                end
            end)
    end)
end

return M
