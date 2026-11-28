-- RanchAutomation v0.1 — Stage 0-1 Main Loop (Southwest DLC Locations, Mining, Ore Crate, WorldMap)

local config = require("config")
local state = require("state")
local hud = require("hud")
local shop = require("shop")
local locations = require("locations")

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

local function isCDO(obj)
    if not obj or not obj:IsValid() then return true end
    local ok, fn = pcall(function() return obj:GetFullName() end)
    return (not ok or not fn or string.find(fn, "Default__", 1, true) ~= nil)
end

local function getPlayerContext()
    local pc = FindFirstOf("PlayerController")
    if not pc or not pc:IsValid() or isCDO(pc) then return nil, nil, nil end
    local okW, world = pcall(function() return pc:GetWorld() end)
    if not okW or not world or not world:IsValid() then return nil, nil, nil end
    local okP, pawn = pcall(function() return pc:K2_GetPawn() end)
    if not okP or not pawn or not pawn:IsValid() then pawn = nil end
    return pc, pawn, world
end

local cachedActorClass = nil
local function resolveHitActor(obj)
    if not obj or not obj:IsValid() then return nil end
    if not cachedActorClass or not cachedActorClass:IsValid() then
        cachedActorClass = StaticFindObject("/Script/Engine.Actor")
    end
    local actorCls = cachedActorClass
    if actorCls and actorCls:IsValid() then
        local okIsA, isA = pcall(function() return obj:IsA(actorCls) end)
        if okIsA and isA then return obj end
    end
    local okOwn, owner = pcall(function() return obj:GetOwner() end)
    if okOwn and owner and owner:IsValid() then return owner end
    local cur = obj
    for _ = 1, 5 do
        local okOut, outer = pcall(function() return cur:GetOuter() end)
        if not okOut or not outer or not outer:IsValid() then break end
        if actorCls and actorCls:IsValid() then
            local okIsA, isA = pcall(function() return outer:IsA(actorCls) end)
            if okIsA and isA then return outer end
        end
        cur = outer
    end
    return nil
end

local function traceTarget(pc, pawn, world, customMaxDist, traceComplex)
    if not pc or not world then return nil end
    local camMgr = pc.PlayerCameraManager
    if not camMgr or not camMgr:IsValid() then return nil end
    local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local kml = StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
    if not ksl or not ksl:IsValid() or not kml or not kml:IsValid() then return nil end

    local startLoc = camMgr:GetCameraLocation()
    local camRot = camMgr:GetCameraRotation()
    local fwd = kml:GetForwardVector(camRot)
    local maxD = customMaxDist or config.GAMEPLAY.INTERACT_DIST_CM
    local endLoc = {
        X = startLoc.X + fwd.X * maxD,
        Y = startLoc.Y + fwd.Y * maxD,
        Z = startLoc.Z + fwd.Z * maxD,
    }
    local ignore = {}
    if pawn and pawn:IsValid() then
        ignore[#ignore + 1] = pawn
        for _, propName in ipairs({ "AttachedActor", "LocalAttachedActor" }) do
            pcall(function()
                local att = pawn[propName]
                if att and att:IsValid() and not isCDO(att) then
                    ignore[#ignore + 1] = att
                end
            end)
        end
    end

    local hitRes = {}
    local zeroCol = { R = 0, G = 0, B = 0, A = 0 }
    local okT, hit = pcall(function()
        return ksl:LineTraceSingle(world, startLoc, endLoc, 0, traceComplex == true, ignore, 0, hitRes, true, zeroCol, zeroCol, 0.0)
    end)
    if not okT or not hit then return nil end

    local rawObj = nil
    local rawComp = nil
    pcall(function()
        if hitRes.Component then
            local c = hitRes.Component:Get()
            if c and c:IsValid() then
                rawComp = c
                rawObj = c
            end
        end
    end)
    pcall(function()
        if hitRes.HitObjectHandle and hitRes.HitObjectHandle.ReferenceObject then
            local o = hitRes.HitObjectHandle.ReferenceObject:Get()
            if o and o:IsValid() then rawObj = o end
        end
    end)

    local actor = resolveHitActor(rawObj)
    if (not actor or not actor:IsValid()) and rawComp and rawComp:IsValid() then
        actor = resolveHitActor(rawComp)
    end

    local impact = hitRes.ImpactPoint or hitRes.Location or endLoc
    local normal = hitRes.ImpactNormal or hitRes.Normal or { X = 0, Y = 0, Z = 1 }
    local hitItem = -1
    pcall(function()
        if type(hitRes.Item) == "number" then hitItem = hitRes.Item end
    end)
    return { actor = actor, impact = impact, comp = rawComp, item = hitItem, normal = normal }
end

local LOG_BP_PATH = "/Game/CoreFiles/Blueprints/Actors/BP_Log.BP_Log_C"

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

local function hasFreeHands(pawn)
    if not pawn or not pawn:IsValid() then return false end
    local busy = false
    pcall(function()
        local rs = pawn.CharRadialActionState
        if type(rs) == "number" and rs ~= 0 then busy = true end
        local att = pawn.AttachedActor
        if att and att:IsValid() and not isCDO(att) then busy = true end
        local latt = pawn.LocalAttachedActor
        if latt and latt:IsValid() and not isCDO(latt) then busy = true end
        local mnt = pawn.MountedActor
        if mnt and mnt:IsValid() and not isCDO(mnt) then busy = true end
        local car = pawn.CarRef
        if car and car:IsValid() and not isCDO(car) then busy = true end
    end)
    return not busy
end

local loggedAxeState = {}
local function hasAxe(pawn)
    if not pawn or not pawn:IsValid() then return false end
    local found = false
    pcall(function()
        local ts = pawn.ToolsStruct
        if ts then
            if ts["HasAxe?_3_336B14DE4A3DF2BFE56F9F9C2236CB34"] == true or ts["HasAxe?"] == true then
                found = true
            end
        end
    end)
    if found then return true end
    -- Fallback via GetCharTool and RadialMenuGTA (where tool ownership booleans live)
    pcall(function()
        local outTools = {}
        pawn:GetCharTool(outTools)
        if outTools["HasAxe?_3_336B14DE4A3DF2BFE56F9F9C2236CB34"] == true or outTools["HasAxe?"] == true then
            found = true
        end
    end)
    if found then return true end
    pcall(function()
        local wc = pawn.WidgetComponent
        if wc and wc:IsValid() then
            local hudRef = wc.AimHudRef
            if hudRef and hudRef:IsValid() then
                local radial = hudRef.RadialMenuGTA
                if radial and radial:IsValid() then
                    if radial["HasAxe?"] == true or radial["HasAxe?_3_336B14DE4A3DF2BFE56F9F9C2236CB34"] == true then
                        found = true
                    end
                end
            end
        end
    end)
    return found
end

local currentWoodTarget = nil
local wasVanillaWoodSuppressed = false

local function suppressVanillaWoodUI(pawn, suppress)
    if not suppress and not wasVanillaWoodSuppressed then return end
    if not pawn or not pawn:IsValid() then
        if not suppress then wasVanillaWoodSuppressed = false end
        return
    end
    pcall(function()
        local wc = pawn.WidgetComponent
        if not wc or not wc:IsValid() then return end
        local aimHud = wc.AimHudRef
        if not aimHud or not aimHud:IsValid() then return end
        local charUI = aimHud.CharUI
        if not charUI or not charUI:IsValid() then return end

        local hw = charUI.HoldWidget
        if hw and hw:IsValid() then
            hw:SetVisibility(suppress and 1 or 0)
        end
        local ca = charUI.CircleAction
        if ca and ca:IsValid() then
            ca:SetVisibility(suppress and 1 or 3)
        end
        wasVanillaWoodSuppressed = suppress
    end)
end

local loggedWoodClasses = {}
local function isWoodMeshName(nameLow)
    if not nameLow or nameLow == "" then return false end
    for _, bad in ipairs({ "shrub", "bush", "grass", "stump", "clover", "flower", "fern" }) do
        if string.find(nameLow, bad, 1, true) then return false end
    end
    for _, kw in ipairs({ "tree", "fir", "pine", "aspen", "birch", "oak", "spruce", "cedar", "palm", "juniper", "cottonwood", "mesquite", "cactus", "maple", "olive", "acacia", "willow", "poplar", "cypress" }) do
        if string.find(nameLow, kw, 1, true) then return true end
    end
    return false
end

local function classifyWoodTarget(pawn, hit, pc, world)
    if not pawn or not pawn:IsValid() or not hasFreeHands(pawn) then return nil end

    -- Collect character's native TickHitActor/TickHitComponent FIRST, then our LineTrace hit
    local candidates = {}
    local sawFoliageWithoutItem = false
    pcall(function()
        local ta = pawn.TickHitActor
        local tc = pawn.TickHitComponent
        local ti = pawn.HitItemIndex
        local tip = pawn.ImpactPoint
        if (ta and ta:IsValid()) or (tc and tc:IsValid()) then
            candidates[#candidates + 1] = {
                src = "tick",
                actor = ta, comp = tc, item = (type(ti) == "number") and ti or -1,
                impact = tip or (hit and hit.impact),
            }
        end
    end)
    if hit then
        candidates[#candidates + 1] = {
            src = "trace",
            actor = hit.actor, comp = hit.comp, item = hit.item or -1, impact = hit.impact,
        }
        if (hit.item or -1) < 0 then
            local aCls, cCls = "", ""
            if hit.actor and hit.actor:IsValid() then pcall(function() aCls = string.lower(hit.actor:GetClass():GetFName():ToString()) end) end
            if hit.comp and hit.comp:IsValid() then pcall(function() cCls = string.lower(hit.comp:GetClass():GetFName():ToString()) end) end
            if string.find(cCls, "foliage", 1, true) or string.find(aCls, "foliage", 1, true) or string.find(cCls, "instanced", 1, true) then
                sawFoliageWithoutItem = true
            end
        end
    end

    if sawFoliageWithoutItem and pc and world then
        local cHit = traceTarget(pc, pawn, world, 550.0, true)
        if cHit then
            candidates[#candidates + 1] = {
                src = "traceComplex",
                actor = cHit.actor, comp = cHit.comp, item = cHit.item or -1, impact = cHit.impact,
            }
        end
    end

    for _, cand in ipairs(candidates) do
        local a = cand.actor
        local c = cand.comp
        local aCls, cCls = "", ""
        if a and a:IsValid() then pcall(function() aCls = a:GetClass():GetFName():ToString() end) end
        if c and c:IsValid() then pcall(function() cCls = c:GetClass():GetFName():ToString() end) end

        local aLow = string.lower(aCls)
        local cLow = string.lower(cCls)
        local itemIdx = cand.item or -1

        local smName = ""
        if c and c:IsValid() then
            pcall(function()
                local smObj = c.StaticMesh or (c.GetStaticMesh and c:GetStaticMesh())
                if smObj and smObj:IsValid() then
                    smName = string.lower(smObj:GetFName():ToString())
                end
            end)
        end

        if (string.find(cLow, "foliage", 1, true) or string.find(aLow, "foliage", 1, true) or string.find(cLow, "instanced", 1, true) or string.find(aLow, "cuttable", 1, true) or string.find(aLow, "treeseed", 1, true)) then
            local diagKey = string.format("%s|%s|%s|%d", cand.src or "?", aLow, cLow, itemIdx >= 0 and 1 or -1)
            if not loggedWoodClasses[diagKey] then
                loggedWoodClasses[diagKey] = true
                log(string.format("Foliage/Wood candidate [%s]: actor='%s' comp='%s' sm='%s' item=%s",
                    tostring(cand.src), aCls, cCls, smName, tostring(itemIdx)))
            end
        end

        if a and a:IsValid() and string.find(aLow, "bp_cuttabletreetrunk", 1, true) then
            local okD, dest = pcall(function() return a:IsActorBeingDestroyed() end)
            if not (okD and dest) then
                return {
                    kind = "wood_trunk",
                    nodeId = "trunk_" .. tostring(a:GetAddress()),
                    title = "Ствол дерева  (Тир 1)",
                    actionSub = "[Удерживай E / ЛКМ] Распилить на брёвна",
                    duration = 2.1,
                    actor = a,
                    impact = cand.impact,
                }
            end
        end

        if a and a:IsValid() and string.find(aLow, "cuttabletree", 1, true) then
            local okD, dest = pcall(function() return a:IsActorBeingDestroyed() end)
            if not (okD and dest) then
                return {
                    kind = "wood_stump",
                    nodeId = "stump_" .. tostring(a:GetAddress()),
                    title = "Пень  (Тир 1)",
                    actionSub = "[Удерживай E / ЛКМ] Выкорчевать пень",
                    duration = 2.1,
                    actor = a,
                    impact = cand.impact,
                }
            end
        end

        if c and c:IsValid() and itemIdx >= 0 then
            local isTree = string.find(cLow, "forestfoliage", 1, true) ~= nil
                        or (string.find(cLow, "foliageinstanced", 1, true) ~= nil and isWoodMeshName(smName))
                        or (string.find(cLow, "instancedstaticmesh", 1, true) ~= nil and isWoodMeshName(smName))
                        or (string.find(aLow, "instancedfoliage", 1, true) ~= nil and isWoodMeshName(smName))
                        or (string.find(aLow, "bp_treeseed_manager", 1, true) ~= nil)

            if isTree then
                if not loggedWoodClasses["HIT_" .. cLow .. "|" .. smName] then
                    loggedWoodClasses["HIT_" .. cLow .. "|" .. smName] = true
                    log(string.format("Wood target matched [%s]: actor='%s' comp='%s' sm='%s' item=%s",
                        tostring(cand.src), aCls, cCls, smName, tostring(itemIdx)))
                end
                return {
                    kind = "wood_tree",
                    nodeId = string.format("tree_%s_%d", tostring(c:GetAddress()), itemIdx),
                    title = "Дерево  (Тир 1)",
                    actionSub = "[Удерживай E / ЛКМ] Срубить дерево",
                    duration = 3.3,
                    actor = a,
                    comp = c,
                    item = itemIdx,
                    impact = cand.impact,
                }
            end
        end
    end

    return nil
end

local function spawnVanillaLogsOnGround(world, centerPos, count)
    local logCls = loadClassBlocking(LOG_BP_PATH)
    if not logCls or not logCls:IsValid() then return end
    for i = 1, count do
        local ang = math.rad(i * (360.0 / math.max(1, count)) + math.random(-20, 20))
        local dist = 55.0 + i * 35.0
        local lx = centerPos.X + math.cos(ang) * dist
        local ly = centerPos.Y + math.sin(ang) * dist
        local gr = locations.traceGround(world, lx, ly, centerPos.Z + 300.0, centerPos.Z - 1500.0)
        local lz = (gr and gr.Z or centerPos.Z) + 32.0
        pcall(function()
            world:SpawnActor(logCls, { X = lx, Y = ly, Z = lz }, { Pitch = 0, Yaw = math.random(0, 359), Roll = 0 })
        end)
    end
end

local function getInstanceTransformAndScale(comp, itemIdx)
    local tx = nil
    pcall(function()
        local xf = {}
        local okX, retXf = comp:GetInstanceTransform(itemIdx, xf, true)
        if xf and xf.Translation then
            tx = xf
        elseif retXf ~= nil and retXf.Translation then
            tx = retXf
        end
    end)
    local maxScale = 1.0
    pcall(function()
        if tx and tx.Scale3D then
            local s = tx.Scale3D
            maxScale = math.max(math.abs(s.X or 0), math.abs(s.Y or 0), math.abs(s.Z or 0))
        end
    end)
    return tx, maxScale
end

local function finishWoodHarvest(pawn, world, woodTarget)
    if woodTarget.kind == "wood_tree" then
        local comp = woodTarget.comp
        local itemIdx = woodTarget.item
        local beforeCount = 0
        pcall(function() beforeCount = comp:GetInstanceCount() end)

        local beforeTx, beforeScale = getInstanceTransformAndScale(comp, itemIdx)
        local treePos = woodTarget.impact
        pcall(function()
            if beforeTx and beforeTx.Translation then
                treePos = { X = beforeTx.Translation.X, Y = beforeTx.Translation.Y, Z = beforeTx.Translation.Z }
            end
        end)

        -- Trigger native TreeChopped() first with TickHit* populated
        pcall(function()
            pawn.TickHitActor = woodTarget.actor
            pawn.TickHitComponent = comp
            pawn.HitItemIndex = itemIdx
            pawn.LastHitItemInteract = itemIdx
            pawn.ImpactPoint = woodTarget.impact
            pawn:TreeChopped()
        end)

        local afterCount = beforeCount
        pcall(function() afterCount = comp:GetInstanceCount() end)
        local _, afterScale = getInstanceTransformAndScale(comp, itemIdx)

        if afterCount >= beforeCount and afterScale > 0.05 then
            -- Fallback: hide tree by scaling instance to 0 (matching BP_FoliageSaveActor without shifting indices)
            pcall(function()
                local rot = { X = 0.0, Y = 0.0, Z = 0.0, W = 1.0 }
                if beforeTx and beforeTx.Rotation then
                    rot = {
                        X = beforeTx.Rotation.X or 0.0,
                        Y = beforeTx.Rotation.Y or 0.0,
                        Z = beforeTx.Rotation.Z or 0.0,
                        W = beforeTx.Rotation.W or 1.0,
                    }
                end
                local zeroTx = {
                    Rotation = rot,
                    Translation = treePos or { X = 0.0, Y = 0.0, Z = 0.0 },
                    Scale3D = { X = 0.0, Y = 0.0, Z = 0.0 },
                }
                comp:UpdateInstanceTransform(itemIdx, zeroTx, true, true, true)
            end)
            spawnVanillaLogsOnGround(world, treePos, 3)
            log(string.format("finishWoodHarvest: Fallback scale-0 + 3 BP_Log (item=%d, beforeScale=%.2f, afterScale=%.2f)", itemIdx, beforeScale, afterScale))
        else
            log(string.format("finishWoodHarvest: TreeChopped succeeded (item=%d, beforeCount=%d, afterCount=%d, beforeScale=%.2f, afterScale=%.2f)", itemIdx, beforeCount, afterCount, beforeScale, afterScale))
        end
        hud.toast("Дерево срублено!", 3.0)
    elseif woodTarget.kind == "wood_trunk" or woodTarget.kind == "wood_stump" then
        local targetActor = woodTarget.actor
        if not targetActor or not targetActor:IsValid() then return end
        local okPreD, preDest = pcall(function() return targetActor:IsActorBeingDestroyed() end)
        if okPreD and preDest then return end

        local aLoc = {
            X = woodTarget.impact and woodTarget.impact.X or 0.0,
            Y = woodTarget.impact and woodTarget.impact.Y or 0.0,
            Z = woodTarget.impact and woodTarget.impact.Z or 0.0,
        }
        pcall(function()
            local l = targetActor:K2_GetActorLocation()
            if l then aLoc = { X = l.X, Y = l.Y, Z = l.Z } end
        end)

        local okFire = pcall(function() targetActor:FireActionAfterCircle(pawn, 0) end)
        local logCount = (woodTarget.kind == "wood_trunk") and 3 or 1
        local toastMsg = (woodTarget.kind == "wood_trunk") and "Ствол распилен на брёвна!" or "Пень выкорчеван!"

        if not okFire and targetActor:IsValid() then
            local okD, dest = pcall(function() return targetActor:IsActorBeingDestroyed() end)
            if not (okD and dest) then
                spawnVanillaLogsOnGround(world, aLoc, logCount)
                pcall(function() targetActor:K2_DestroyActor() end)
            end
        end
        log(string.format("finishWoodHarvest (%s): FireActionAfterCircle ok=%s", woodTarget.kind, tostring(okFire)))
        hud.toast(toastMsg, 3.0)
    end
end

local function formatBagSummary(tbl)
    if not tbl then return "пусто" end
    local parts = {}
    for resId, amt in pairs(tbl) do
        if (amt or 0) > 0 then
            local rc = config.RESOURCES[resId]
            parts[#parts + 1] = string.format("%s ×%d", rc and rc.name or resId, amt)
        end
    end
    if #parts == 0 then return "пусто" end
    table.sort(parts)
    return table.concat(parts, ", ")
end

local function getImpactDistanceCm(pc, impact)
    if not pc or not impact then return math.huge end
    local camMgr = pc.PlayerCameraManager
    if not camMgr or not camMgr:IsValid() then return math.huge end
    local okC, camLoc = pcall(function() return camMgr:GetCameraLocation() end)
    if not okC or not camLoc then return math.huge end
    local dx = (impact.X or 0) - (camLoc.X or 0)
    local dy = (impact.Y or 0) - (camLoc.Y or 0)
    local dz = (impact.Z or 0) - (camLoc.Z or 0)
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local cachedRanchActorClass = nil
local VANILLA_CLASS_NAMES = {
    bp_log_c                 = "Бревно",
    bp_woodplank_c           = "Доска",
    bp_woodplankfullpack_c   = "Пачка досок",
    bp_cooler_c              = "Холодильник",
    bp_eggbasket_c           = "Корзина для яиц",
    bp_meat_c                = "Мясо",
    bp_chickenmeat_c         = "Курятина",
    bp_roostermeat_c         = "Мясо петуха",
    bp_sausage_c             = "Колбаса",
    bp_egg_c                 = "Яйцо",
    bp_basefish_c            = "Рыба",
    bp_fish_perch_c          = "Окунь",
    bp_fish_trout_c          = "Форель",
    bp_jerrycan_c            = "Канистра с топливом",
    bp_oilbarrel_c           = "Бочка топлива",
    bp_watertank_c           = "Бак для воды",
    bp_bidet_c               = "Бидон молока",
    bp_smallbucket_c         = "Малое ведро",
    bp_steelbucket_c         = "Стальное ведро",
    bp_oldbucket_c           = "Деревянное ведро",
    bp_foodsack_c            = "Мешок зерна",
    bp_dogfoodsack_c         = "Корм для собак",
    bp_glass_c               = "Стекло",
    bp_metalrod_20_c         = "Метал. пластины ×10",
    bp_metalrod_50_c         = "Метал. пластины ×50",
    bp_buildingmaterial5kg_c  = "Цемент (5 кг)",
    bp_buildingmaterial50kg_c = "Цемент (50 кг)",
    bp_animalbowl_c          = "Миска",
    bp_pan_c                 = "Сковорода",
    bp_honeybarrel_c         = "Бочка мёда",
    bp_honeydesk_c           = "Рамка улья",
    bp_beesmoker_c           = "Дымарь",
    bp_fertilizerbottle_c    = "Удобрение",
    bp_farmingmedicine_c     = "Лекарство для растений",
    bp_paintcan_c            = "Банка краски",
    bp_laddercompact_c       = "Складная лестница",
    bp_handgrinder_c         = "Ручная мясорубка",
    bp_electricgrinder_c     = "Электро-мясорубка",
    bp_handstuffer_c         = "Шприц для колбасы",
    bp_electricstuffer_c     = "Электро-шприц для колбасы",
    bp_tablesawcheap_c       = "Простая пилорама",
    bp_tablesawcompact_c     = "Люкс-пилорама",
    bp_cookercompact_c       = "Компактная плита",
    bp_composter_c           = "Компостер",
    bp_milkingmachinemain_c  = "Доильный аппарат",
    bp_eggovoscope_c         = "Овоскоп",
    bp_treeseed_c            = "Саженец дерева",
    bp_halloweenpumpkin_c    = "Хэллоуин-тыква",
    bp_stunnerbaloon_c       = "Баллон оглушения",
    bp_castrateinjectorbox_c = "Стерилизатор",
    bp_collarpackage_c       = "Ошейники",
    bp_eartagpackage_c       = "Бирки для скота",
    bp_moldblue_c            = "Голубая плесень",
    bp_moldwhite_c           = "Белая плесень",
    bp_moldgoat_c            = "Козья плесень",
    bp_moldsheep_c           = "Овечья плесень",
    bp_newyearboxtoys_c      = "Коробка игрушек",
}

local MEAT_TYPE_NAMES = {
    meatpig     = "Свинина",
    meatcow     = "Говядина",
    meatgoat    = "Козлятина",
    meatsheep   = "Баранина",
    meatgame    = "Дичь",
    chickenmeat = "Курятина",
}

local function getVanillaItemDisplayName(actor)
    if not actor or not actor:IsValid() or isCDO(actor) then return nil end
    if not cachedRanchActorClass or not cachedRanchActorClass:IsValid() then
        cachedRanchActorClass = StaticFindObject("/Game/CoreFiles/Blueprints/BP_RanchActor.BP_RanchActor_C")
    end
    if not cachedRanchActorClass or not cachedRanchActorClass:IsValid() then return nil end
    local okIs, isRanchActor = pcall(function() return actor:IsA(cachedRanchActorClass) end)
    if not okIs or not isRanchActor then return nil end

    local inHand = false
    pcall(function() inHand = (actor["InHand?"] == true) end)
    if inHand then return nil end

    local clsName = ""
    pcall(function() clsName = actor:GetClass():GetFName():ToString() end)
    local clsLow = string.lower(clsName)

    local name = nil

    -- 1. Dynamic product specializations (meat cuts, eggs, fish)
    if clsLow == "bp_meat_c" then
        pcall(function()
            local upn = actor.UniqueProductName
            if upn then
                local k = string.lower(upn:ToString())
                if MEAT_TYPE_NAMES[k] then name = MEAT_TYPE_NAMES[k] end
            end
        end)
    elseif clsLow == "bp_egg_c" then
        pcall(function()
            if actor["Fertilized?"] == true then
                name = "Оплодотворённое яйцо"
            end
        end)
    elseif string.find(clsLow, "fish", 1, true) then
        pcall(function()
            local ft = actor.CurrentTextName
            if ft then
                local s = ft:ToString()
                if s and s ~= "" and s ~= "None" then name = s end
            end
        end)
    end

    -- 2. Russian dictionary for all standard carryable BP_RanchActor classes
    if not name and VANILLA_CLASS_NAMES[clsLow] then
        name = VANILLA_CLASS_NAMES[clsLow]
    end

    -- 3. ItemComp.ItemSTR display name fallback
    if not name then
        pcall(function()
            local ic = actor.ItemComp
            if ic and ic:IsValid() and ic.ItemSTR then
                local t = ic.ItemSTR.Name_2_6F690F4B49A6ACC8364A72BD676777BD
                if t then
                    local s = t:ToString()
                    if s and s ~= "" and s ~= "None" and s ~= "Name" then
                        name = s
                    end
                end
            end
        end)
    end

    -- 4. I_GetFriendlyNameToDisplay or clean class name fallback
    if not name then
        pcall(function()
            local outT = {}
            actor:I_GetFriendlyNameToDisplay(outT)
            if outT and outT.Name then
                local s = outT.Name:ToString()
                if s and s ~= "" and s ~= "None" then name = s end
            end
        end)
    end
    if not name then
        local clean = clsName:gsub("^[Bb][Pp]_", ""):gsub("_[Cc]$", ""):gsub("_", " ")
        if clean ~= "" then name = clean else name = "Предмет" end
    end

    -- Append stack/count if > 1 and not already present in the name
    local extraAmt = nil
    pcall(function()
        if type(actor.Capacity) == "number" and actor.Capacity > 1 then
            extraAmt = math.floor(actor.Capacity)
        elseif type(actor.CurrentAmount) == "number" and actor.CurrentAmount > 1 then
            extraAmt = math.floor(actor.CurrentAmount)
        end
    end)
    if extraAmt and not string.find(name, "×", 1, true) and not string.find(name, "кг", 1, true) then
        name = string.format("%s ×%d", name, extraAmt)
    end

    return name
end

local function getHeldOreChunk(pawn)
    if not pawn or not pawn:IsValid() then return nil, nil end
    local primaryAtt = nil
    pcall(function() primaryAtt = pawn.AttachedActor end)
    local candidates = {}
    if primaryAtt and primaryAtt:IsValid() and not isCDO(primaryAtt) then
        candidates[#candidates + 1] = primaryAtt
    end
    pcall(function()
        local latt = pawn.LocalAttachedActor
        if latt and latt:IsValid() and not isCDO(latt) and (not primaryAtt or latt:GetAddress() ~= primaryAtt:GetAddress()) then
            if latt["InHand?"] == true then
                candidates[#candidates + 1] = latt
            end
        end
    end)

    for i = 1, #candidates do
        local att = candidates[i]
        local d = locations.lookupActor(att)
        if d and d.kind == "chunk" and d.resId then
            return att, d.resId
        end
        local guid = locations.getActorGuidStr(att)
        local savedRes = guid and state.getWorldChunk(guid) or nil
        if savedRes and config.RESOURCES[savedRes] then
            locations.registerInteract(att, { kind = "chunk", resId = savedRes })
            return att, savedRes
        end
    end
    return nil, nil
end

local function depositHeldChunkIntoCrate(pawn, heldActor, heldResId, crateActor)
    if not heldActor or not heldActor:IsValid() or not heldResId or not crateActor or not crateActor:IsValid() then return end
    local crateGuid = shop.getActorGuidStr(crateActor)
    if not crateGuid then return end

    local rc = config.RESOURCES[heldResId]
    local added = state.addCrate(crateGuid, heldResId, 1, config.GAMEPLAY.CRATE_CAPACITY)
    if added > 0 then
        local chunkGuid = shop.getActorGuidStr(heldActor)
        pcall(function() pawn:DropObjectInHand() end)
        pcall(function()
            local still = pawn.AttachedActor
            if still and still:IsValid() and still:GetAddress() == heldActor:GetAddress() then
                pawn["Clear Held Object"](pawn, false)
            end
        end)
        pcall(function() heldActor:SetActorHiddenInGame(true) end)
        pcall(function() heldActor:SetActorEnableCollision(false) end)
        locations.unregisterInteract(heldActor)
        if chunkGuid then
            state.removeWorldChunk(chunkGuid)
        end
        delayOnGameThread(60, function()
            if heldActor and heldActor:IsValid() then
                pcall(function() heldActor:K2_DestroyActor() end)
            end
        end)
        hud.toast(string.format("+1 %s -> Ящик [%d/%d]",
            rc and rc.name or heldResId, state.getCrateTotal(crateGuid), config.GAMEPLAY.CRATE_CAPACITY), 2.5)
    else
        hud.toast(string.format("Ящик для руды заполнен [%d/%d]!",
            state.getCrateTotal(crateGuid), config.GAMEPLAY.CRATE_CAPACITY), 3.0)
    end
end

-- Game-thread key polling state for E, G & Left Mouse Button (avoids cross-thread Lua races)
local prevEDown = false
local prevLmbDown = false
local prevGDown = false
local mineProgress = { nodeId = nil, elapsed = 0.0, duration = 2.0 }

local KEY_E   = nil
local KEY_LMB = nil
local KEY_G   = nil
local function ensureInputKeys()
    if not KEY_E then KEY_E = { KeyName = FName("E") } end
    if not KEY_LMB then KEY_LMB = { KeyName = FName("LeftMouseButton") } end
    if not KEY_G then KEY_G = { KeyName = FName("G") } end
end

local function isHoldingInteractKey(pc)
    ensureInputKeys()
    local down = false
    pcall(function()
        if pc:IsInputKeyDown(KEY_E) then down = true end
        if pc:IsInputKeyDown(KEY_LMB) then down = true end
    end)
    return down
end

local function finishMiningVein(world, targetActor, desc)
    local resCfg = config.RESOURCES[desc.resId]
    if not resCfg then return end

    local loc = { X = 0, Y = 0, Z = 0 }
    pcall(function() loc = targetActor:K2_GetActorLocation() end)
    local isUnderground = (loc.Z < -45000.0) or (string.sub(desc.nodeId, 1, 5) == "mine_")
    locations.depleteVein(desc.nodeId)

    local qty = math.random(resCfg.dropMin or 2, resCfg.dropMax or 3)
    for i = 1, qty do
        local ang = math.rad(math.random(0, 359))
        local dist = math.random(45, 95)
        locations.spawnOreChunkActor(world, loc.X + math.cos(ang) * dist, loc.Y + math.sin(ang) * dist, loc.Z, resCfg.id, isUnderground)
    end

    local bonusMsg = ""
    if resCfg.rareId and math.random() <= (resCfg.rareChance or 0.25) then
        local rareCfg = config.RESOURCES[resCfg.rareId]
        if rareCfg then
            locations.spawnOreChunkActor(world, loc.X + 35.0, loc.Y - 35.0, loc.Z, rareCfg.id, isUnderground)
            bonusMsg = " + редкое: " .. rareCfg.name
        end
    end

    hud.toast(string.format("Добыто: %s ×%d%s", resCfg.name, qty, bonusMsg), 3.5)
end

local function handleInteractAction(pc, pawn, world, targetActor, desc, crateActor)
    if not desc and crateActor then
        local guid = shop.getActorGuidStr(crateActor)
        if not guid then return end
        local tot = state.getCrateTotal(guid)
        hud.toast(string.format("Ящик для руды [%d/%d]: %s",
            tot, config.GAMEPLAY.CRATE_CAPACITY, formatBagSummary(state.data.crates[guid])), 3.5)
        return
    end

    if not desc then return end

    if desc.kind == "portalIn" then
        local _, ugLoc = locations.getMineTeleports()
        if ugLoc and pawn then
            pcall(function()
                pawn:K2_SetActorLocation(ugLoc, false, {}, true)
                pc:SetControlRotation({ Pitch = -4.0, Yaw = 0.0, Roll = 0.0 })
            end)
            hud.toast("Спуск в Заброшенную шахту (Ярус 1 — Тир 2)", 3.5)
        end
    elseif desc.kind == "portalOut" then
        local extLoc, _ = locations.getMineTeleports()
        if extLoc and pawn then
            pcall(function()
                pawn:K2_SetActorLocation(extLoc, false, {}, true)
                pc:SetControlRotation({ Pitch = 0.0, Yaw = 0.0, Roll = 0.0 })
            end)
            hud.toast("Выход из Заброшенной шахты на поверхность", 3.0)
        end
    elseif desc.kind == "rubble" then
        hud.toast("Завал на Ярус 2 шахты: расчистка откроется в Тире 2-3!", 3.5)
    end
end

local lastTickTime = os.clock()
local lastCrateScan = -10.0
local lastSpawnPoll = 0.0
local lastDayCheck = 0.0
local lastSiteScan = 0.0
local lastWorldAddr = nil
local inGameTick = false
local lastTickErrAt = 0.0

log("v0.1 loaded (Southwest DLC Stage 0-1: 4 Locations, Mining, Pickaxe, Ore Crate, WorldMap Markers).")

local function runGameTick()
    if inGameTick then return end
    inGameTick = true
    local okTick, errTick = pcall(function()
        local now = os.clock()
        local dt = math.min(0.15, math.max(0.01, now - lastTickTime))
        lastTickTime = now

        shop.tryRegisterHooks()

        local pc, pawn, world = getPlayerContext()
        if not pc or not world then
            prevEDown = false
            prevLmbDown = false
            prevGDown = false
            currentWoodTarget = nil
            suppressVanillaWoodUI(nil, false)
            return
        end

        local wAddr = world:GetAddress()
        if lastWorldAddr ~= wAddr then
            lastWorldAddr = wAddr
            lastCrateScan = -10.0
            currentWoodTarget = nil
            suppressVanillaWoodUI(nil, false)
            locations.resetWorld()
            hud.destroy()
        end

        if not locations.isSouthwestDlc() then
            if (now - lastSpawnPoll) >= 0.15 then
                lastSpawnPoll = now
                hud.ensure(pc, world)
                locations.processDevSpawnFlag(world, pawn)
            end
            prevEDown = false
            prevLmbDown = false
            prevGDown = false
            currentWoodTarget = nil
            suppressVanillaWoodUI(pawn, false)
            return
        end

        hud.ensure(pc, world)
        locations.ensureWorldSpawned(world)
        locations.stepPendingBuild(world)

        if (now - lastSpawnPoll) >= 0.15 then
            lastSpawnPoll = now
            locations.processDevSpawnFlag(world, pawn)
        end

        if (now - lastSiteScan) >= 0.5 then
            lastSiteScan = now
            locations.ensureNearbySitesBuilt(world, pawn)
        end
        if (now - lastCrateScan) >= 2.0 then
            lastCrateScan = now
            shop.refreshAllCrateVisuals()
            locations.refreshAllChunkActors()
        end
        if (now - lastDayCheck) >= 3.0 then
            lastDayCheck = now
            locations.checkDailyRespawn()
        end

        -- Game-thread edge detection for E, LMB and G
        ensureInputKeys()
        local eDown, lmbDown, gDown = false, false, false
        pcall(function()
            eDown = (pc:IsInputKeyDown(KEY_E) == true)
            lmbDown = (pc:IsInputKeyDown(KEY_LMB) == true)
            gDown = (pc:IsInputKeyDown(KEY_G) == true)
        end)
        local interactJustPressed = eDown and not prevEDown
        local lmbJustPressed = lmbDown and not prevLmbDown
        local gPressedNow = gDown and not prevGDown
        prevEDown = eDown
        prevLmbDown = lmbDown
        prevGDown = gDown

        -- Skip world interaction if cursor is open in pause/shop/menu
        local cursorOpen = false
        pcall(function() cursorOpen = (pc.bShowMouseCursor == true) end)
        if cursorOpen then
            currentWoodTarget = nil
            suppressVanillaWoodUI(pawn, false)
            mineProgress.nodeId = nil
            mineProgress.elapsed = 0.0
            hud.update(nil, nil, false, 0.0)
            return
        end

        local hit = pawn and traceTarget(pc, pawn, world, 550.0) or nil
        local hitDist = (hit and hit.impact) and getImpactDistanceCm(pc, hit.impact) or math.huge
        local inInteractRange = (hitDist <= config.GAMEPLAY.INTERACT_DIST_CM)
        local desc = (hit and hit.actor) and locations.lookupActor(hit.actor) or nil
        local crateActor = (inInteractRange and hit and hit.actor and not desc and shop.isOreCrate(hit.actor)) and hit.actor or nil
        local heldActor, heldResId = getHeldOreChunk(pawn)

        local promptTitle, promptSub, isErr, progFrac = nil, nil, false, 0.0

        if heldActor and crateActor then
            currentWoodTarget = nil
            suppressVanillaWoodUI(pawn, false)
            mineProgress.nodeId = nil
            mineProgress.elapsed = 0.0

            local rc = config.RESOURCES[heldResId]
            local heldName = rc and rc.name or heldResId
            local guid = shop.getActorGuidStr(crateActor)
            local tot = guid and state.getCrateTotal(guid) or 0
            local cap = config.GAMEPLAY.CRATE_CAPACITY
            promptTitle = string.format("Ящик для руды  [%d / %d]", tot, cap)
            if tot >= cap then
                promptSub = "Ящик заполнен!"
                isErr = true
            else
                promptSub = string.format("[E] Положить %s в ящик", heldName)
                if interactJustPressed or lmbJustPressed then
                    depositHeldChunkIntoCrate(pawn, heldActor, heldResId, crateActor)
                end
            end

            hud.update(promptTitle, promptSub, isErr, progFrac)
            return
        end

        local handsFree = hasFreeHands(pawn)
        local woodTarget = (handsFree and not desc and not crateActor) and classifyWoodTarget(pawn, hit, pc, world) or nil
        currentWoodTarget = woodTarget

        local holdDown = isHoldingInteractKey(pc)

        if woodTarget then
            suppressVanillaWoodUI(pawn, true)
            pcall(function()
                local wc = pawn.WidgetComponent
                if wc and wc:IsValid() and (pawn["CircleAction?"] == true or holdDown) then
                    wc:StopCircleAction()
                end
            end)
        else
            suppressVanillaWoodUI(pawn, false)
        end

        if handsFree and desc and desc.kind == "vein" then
            local resCfg = config.RESOURCES[desc.resId]
            if resCfg then
                local myTier = state.data.toolTier or 0
                promptTitle = string.format("%s  (Тир %d)", resCfg.name, resCfg.minTier)
                if myTier < resCfg.minTier then
                    isErr = true
                    promptSub = "Требуется: " .. (config.TOOL_TIERS[resCfg.minTier] or ("Тир " .. resCfg.minTier))
                    mineProgress.nodeId = nil
                    mineProgress.elapsed = 0.0
                else
                    local dur = (myTier >= 1) and config.GAMEPLAY.MINE_HOLD_SEC_T1 or config.GAMEPLAY.MINE_HOLD_SEC_T0
                    if holdDown then
                        if mineProgress.nodeId ~= desc.nodeId then
                            mineProgress.nodeId = desc.nodeId
                            mineProgress.elapsed = 0.0
                            mineProgress.duration = dur
                        end
                        mineProgress.elapsed = mineProgress.elapsed + dt
                        progFrac = mineProgress.elapsed / mineProgress.duration
                        promptSub = string.format("Добыча... %.0f%%", math.min(100, progFrac * 100))
                        if mineProgress.elapsed >= mineProgress.duration then
                            mineProgress.nodeId = nil
                            mineProgress.elapsed = 0.0
                            progFrac = 0.0
                            finishMiningVein(world, hit.actor, desc)
                        end
                    else
                        mineProgress.nodeId = nil
                        mineProgress.elapsed = 0.0
                        promptSub = "[Удерживай E / ЛКМ] Добыть"
                    end
                end
            end
        elseif woodTarget then
            promptTitle = woodTarget.title
            local axeOk = hasAxe(pawn)
            local axeLogKey = tostring(axeOk)
            if not loggedAxeState[axeLogKey] then
                loggedAxeState[axeLogKey] = true
                log("hasAxe check on wood target: " .. axeLogKey)
            end
            local dur = woodTarget.duration * (axeOk and 0.72 or 1.0)
            if holdDown then
                if mineProgress.nodeId ~= woodTarget.nodeId then
                    mineProgress.nodeId = woodTarget.nodeId
                    mineProgress.elapsed = 0.0
                    mineProgress.duration = dur
                end
                mineProgress.elapsed = mineProgress.elapsed + dt
                progFrac = mineProgress.elapsed / mineProgress.duration
                promptSub = string.format("Рубка... %.0f%%", math.min(100, progFrac * 100))
                if mineProgress.elapsed >= mineProgress.duration then
                    mineProgress.nodeId = nil
                    mineProgress.elapsed = 0.0
                    progFrac = 0.0
                    finishWoodHarvest(pawn, world, woodTarget)
                    currentWoodTarget = nil
                    suppressVanillaWoodUI(pawn, false)
                end
            else
                mineProgress.nodeId = nil
                mineProgress.elapsed = 0.0
                promptSub = woodTarget.actionSub
            end
        else
            mineProgress.nodeId = nil
            mineProgress.elapsed = 0.0

            if desc and desc.kind == "chunk" and inInteractRange then
                local rc = config.RESOURCES[desc.resId]
                promptTitle = rc and rc.name or desc.resId
                if handsFree then
                    promptSub = "[E] Взять в руки"
                else
                    promptSub = nil
                end
            elseif desc and desc.kind == "portalIn" and inInteractRange then
                promptTitle = "Заброшенная шахта"
                promptSub = "[E] Спуститься в штольню (Ярус 1 — Тир 2)"
            elseif desc and desc.kind == "portalOut" and inInteractRange then
                promptTitle = "Выход из шахты"
                promptSub = "[E] Вернуться на поверхность"
            elseif desc and desc.kind == "rubble" and inInteractRange then
                promptTitle = "Завал Яруса 2 (Кварц / Литий)"
                promptSub = "Требуется оборудование Тира 2-3 для расчистки"
                isErr = true
            elseif crateActor then
                local guid = shop.getActorGuidStr(crateActor)
                local tot = guid and state.getCrateTotal(guid) or 0
                promptTitle = string.format("Ящик для руды  [%d / %d]", tot, config.GAMEPLAY.CRATE_CAPACITY)
                if tot > 0 then
                    promptSub = formatBagSummary(state.data.crates[guid]) .. "  |  [G] Взять 1 шт."
                else
                    promptSub = "Пусто — принеси ресурс в руках и нажми [E]"
                end
            elseif inInteractRange and hit and hit.actor then
                local vanillaName = getVanillaItemDisplayName(hit.actor)
                if vanillaName then
                    promptTitle = vanillaName
                    promptSub = handsFree and "[E] Взять в руки" or nil
                end
            end

            if crateActor and gPressedNow then
                local guid = shop.getActorGuidStr(crateActor)
                local tot = guid and state.getCrateTotal(guid) or 0
                if tot > 0 then
                    if hasFreeHands(pawn) then
                        local resId = state.removeOneFromCrate(guid)
                        if resId then
                            local cLoc = nil
                            pcall(function() cLoc = crateActor:K2_GetActorLocation() end)
                            local pLoc = pawn:K2_GetActorLocation()
                            local ref = cLoc or pLoc
                            if ref then
                                local newActor = locations.spawnOreChunkActor(world, ref.X, ref.Y, ref.Z + 35.0, resId, true, true)
                                if newActor then
                                    pcall(function() newActor:pickup(pawn, newActor.mainmesh) end)
                                end
                            end
                        end
                    else
                        hud.toast("Освободи руки, чтобы взять из ящика.", 2.5)
                    end
                end
            elseif interactJustPressed and (inInteractRange or not hit) then
                handleInteractAction(pc, pawn, world, inInteractRange and hit and hit.actor or nil, inInteractRange and desc or nil, crateActor)
            end
        end

        hud.update(promptTitle, promptSub, isErr, progFrac)
    end)
    if not okTick then
        local now = os.clock()
        if (now - lastTickErrAt) >= 5.0 then
            lastTickErrAt = now
            log("GameThread tick error: " .. tostring(errTick))
        end
    end
    inGameTick = false
end

if LoopInGameThreadWithDelay then
    LoopInGameThreadWithDelay(40, function()
        runGameTick()
        return false
    end)
else
    local function scheduleNextTick()
        ExecuteWithDelay(40, function()
            ExecuteInGameThread(function()
                runGameTick()
                scheduleNextTick()
            end)
        end)
    end
    scheduleNextTick()
end
