-- RanchAutomation v0.3 — Data-Driven Validated Site Layouts, Exact Bounds & Landscape-Only Ground Snapping

local config = require("config")
local state = require("state")
local hud = require("hud")
local layouts = require("site_layouts")

local function getScriptDir()
    local info = debug.getinfo(1, "S")
    local src = info and info.source or ""
    if src:sub(1, 1) == "@" then src = src:sub(2) end
    return src:match("^(.*[/\\])") or ""
end
local RELOAD_FLAG_FILE = getScriptDir() .. "ranch_automation_reload.flag"
local SPAWN_FLAG_FILE  = getScriptDir() .. "ranch_automation_spawn.flag"
local devVeinSeq       = 0

local M = {}

local spawnedForWorldAddr = nil
local markersHooked = false
local worldLocationActors = {} -- locId -> AWorldLocation_C
local addedToMgr = {}          -- mgrAddr -> { [locId] = true }
local builtSites = {}          -- locId -> true
local veinActors = {}          -- nodeId -> { actor=..., resId=... }
local interactRegistry = {}    -- actorAddr -> descriptor table
local spawnedSiteActors = {}   -- list of spawned site actors ignored by Landscape trace
local siteActorsByLoc = {}     -- locId -> list of spawned site actors/lights for hot-reload
local veinIdsByLoc = {}        -- locId -> list of vein nodeIds for hot-reload
local activeBuildLocId = nil   -- current locId during buildSiteFromLayout / stepPendingBuild
local activeBuildJobs = {}     -- queue of chunked site build jobs
local assetCache = {}          -- assetPath -> UObject cache
local BUILD_TRACE_BATCH = 24
local BUILD_SPAWN_BATCH = 12
local loggedMissingAssets = {}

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

local function trackSiteActor(actor)
    if activeBuildLocId and actor and actor:IsValid() then
        local bucket = siteActorsByLoc[activeBuildLocId]
        if not bucket then
            bucket = {}
            siteActorsByLoc[activeBuildLocId] = bucket
        end
        bucket[#bucket + 1] = actor
    end
end

local surfaceLocations = nil   -- { scrapyard=..., quarry=..., saltflat=..., mine=..., mineEntry=..., mineUnderground=... }

local NATIVE = {
    BARREL_OIL  = "/Game/PlayerBuildingSystemV2/islamMeshes/OilBarrel/SM_OilBarrel.SM_OilBarrel",
    AMMO_CRATE  = "/Game/Megascans/3D_Assets/Wooden_Ammo_Crate_udyrecgfa/S_Wooden_Ammo_Crate_udyrecgfa_lod3_Var1.S_Wooden_Ammo_Crate_udyrecgfa_lod3_Var1",
    WOOD_BOX_1  = "/Game/Barnyard_Vol3_Barn/Meshes/Props/SM_Wood_Box_1.SM_Wood_Box_1",
    WHEELBARROW = "/Game/Barnyard_Vol3_Barn/Meshes/Props/SM_WheelBarrow.SM_WheelBarrow",
    MINE_CART   = "/Game/PlayerBuildingSystemV2/islamMeshes/WildWestBuildings/SM_Cart_01a.SM_Cart_01a",
    SACK        = "/Game/PlayerBuildingSystemV2/islamMeshes/WildWestBuildings/SM_Sack.SM_Sack",
    SHOVEL      = "/Game/PlayerBuildingSystemV2/islamMeshes/Showel/SM_Shovel.SM_Shovel",
    WALL_LAMP   = "/Game/PlayerBuildingSystemV2/islamMeshes/Other/SM_WallLamp.SM_WallLamp",
    BARN_LAMP   = "/Game/Barnyard_Vol3_Barn/Meshes/FacadeProps/SM_Lamp_1.SM_Lamp_1",
}

local MAT_CAVE_ROCK = "/Game/Mods/RanchAutomation/MI_CaveHostRock.MI_CaveHostRock"
local CHUNK_BP_PATH = "/Game/CoreFiles/Blueprints/Actors/BP_ChickenMeat.BP_ChickenMeat_C"

local function isCDO(obj)
    if not obj or not obj:IsValid() then return true end
    local ok, fn = pcall(function() return obj:GetFullName() end)
    return (not ok or not fn or string.find(fn, "Default__", 1, true) ~= nil)
end

local function loadAssetBlocking(assetPath)
    if not assetPath then return nil end
    local cached = assetCache[assetPath]
    if cached and cached:IsValid() then return cached end
    local obj = StaticFindObject(assetPath)
    if obj and obj:IsValid() then
        assetCache[assetPath] = obj
        return obj
    end
    local ok, loaded = pcall(function()
        local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if not ksl or not ksl:IsValid() then return nil end
        local sp = ksl:MakeSoftObjectPath(assetPath)
        local sr = ksl:Conv_SoftObjPathToSoftObjRef(sp)
        return ksl:LoadAsset_Blocking(sr)
    end)
    if ok and loaded and loaded:IsValid() then
        assetCache[assetPath] = loaded
        return loaded
    end
    if not loggedMissingAssets[assetPath] then
        loggedMissingAssets[assetPath] = true
        print("[RanchAutomation] Asset not loaded (skipped): " .. tostring(assetPath) .. "\n")
    end
    return nil
end

local function loadClassBlocking(classPath)
    if not classPath then return nil end
    local cached = assetCache[classPath]
    if cached and cached:IsValid() then return cached end
    local cls = StaticFindObject(classPath)
    if cls and cls:IsValid() then
        assetCache[classPath] = cls
        return cls
    end
    local ok, loaded = pcall(function()
        local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if not ksl or not ksl:IsValid() then return nil end
        local sp = ksl:MakeSoftClassPath(classPath)
        local sr = ksl:Conv_SoftClassPathToSoftClassRef(sp)
        return ksl:LoadClassAsset_Blocking(sr)
    end)
    if ok and loaded and loaded:IsValid() then
        assetCache[classPath] = loaded
        return loaded
    end
    if not loggedMissingAssets[classPath] then
        loggedMissingAssets[classPath] = true
        print("[RanchAutomation] Class not loaded (skipped): " .. tostring(classPath) .. "\n")
    end
    return nil
end

local function getActorGuidStr(actor)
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

local function ensureUniqueActorGuid(actor)
    if not actor or not actor:IsValid() then return nil end
    local existing = getActorGuidStr(actor)
    if existing then return existing end
    pcall(function()
        actor.ActorUniqueGuid = {
            A = math.random(1, 0x7FFFFFFF),
            B = math.random(1, 0x7FFFFFFF),
            C = math.random(1, 0x7FFFFFFF),
            D = math.random(1, 0x7FFFFFFF),
        }
    end)
    return getActorGuidStr(actor)
end

M.getActorGuidStr = getActorGuidStr

local cachedActorClass = nil
local function resolveActorFromHit(h)
    if not h then return nil end
    local rawObj = nil
    pcall(function()
        if h.HitObjectHandle and h.HitObjectHandle.ReferenceObject then
            local o = h.HitObjectHandle.ReferenceObject:Get()
            if o and o:IsValid() then rawObj = o end
        end
    end)
    if not rawObj then
        pcall(function()
            if h.Component then
                local c = h.Component:Get()
                if c and c:IsValid() then rawObj = c end
            end
        end)
    end
    if not rawObj or not rawObj:IsValid() then return nil end
    if not cachedActorClass or not cachedActorClass:IsValid() then
        cachedActorClass = StaticFindObject("/Script/Engine.Actor")
    end
    if cachedActorClass and cachedActorClass:IsValid() then
        local okIs, isA = pcall(function() return rawObj:IsA(cachedActorClass) end)
        if okIs and isA then return rawObj end
    end
    local okOwn, owner = pcall(function() return rawObj:GetOwner() end)
    if okOwn and owner and owner:IsValid() then return owner end
    return nil
end

function M.isSouthwestDlc()
    local hw = FindFirstOf("BP_HardwareStore_DLC_C")
    if hw and hw:IsValid() and not isCDO(hw) then return true end
    local bz = FindFirstOf("BP_BuildZone_DLC_ID_1_C")
    if bz and bz:IsValid() and not isCDO(bz) then return true end
    return false
end

function M.lookupActor(actor)
    if not actor or not actor:IsValid() then return nil end
    local ok, addr = pcall(function() return actor:GetAddress() end)
    if ok and addr then
        return interactRegistry[addr]
    end
    return nil
end

function M.registerInteract(actor, desc)
    if not actor or not actor:IsValid() then return end
    local ok, addr = pcall(function() return actor:GetAddress() end)
    if ok and addr then
        interactRegistry[addr] = desc
    end
end

function M.unregisterInteract(actor)
    if not actor or not actor:IsValid() then return end
    local ok, addr = pcall(function() return actor:GetAddress() end)
    if ok and addr then
        interactRegistry[addr] = nil
    end
end

local function buildIgnoreActorsList()
    local list = {}
    for i = 1, #spawnedSiteActors do
        local a = spawnedSiteActors[i]
        if a and a:IsValid() then
            list[#list + 1] = a
        end
    end
    return list
end

local function traceGround(world, x, y, zTop, zBot, ignoreOverride)
    local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    if not ksl or not ksl:IsValid() or not world or not world:IsValid() then return nil end
    local ignoreList = ignoreOverride or buildIgnoreActorsList()
    local zeroCol = { R = 0, G = 0, B = 0, A = 0 }
    local topZ = zTop or 60000.0
    local botZ = zBot or -120000.0

    -- Prefer Landscape / LandscapeStreamingProxy so props always sit flush on real terrain
    local multiHits = {}
    local okM, hitM, retHits = pcall(function()
        return ksl:LineTraceMulti(
            world,
            { X = x, Y = y, Z = topZ },
            { X = x, Y = y, Z = botZ },
            0,      -- Visibility
            false,
            ignoreList,
            0,      -- None
            multiHits,
            true,
            zeroCol,
            zeroCol,
            0.0
        )
    end)
    local hitList = (#multiHits > 0 and multiHits) or (type(retHits) == "table" and retHits or nil)
    if okM and hitM and hitList then
        for i = 1, #hitList do
            local h = hitList[i]
            local a = resolveActorFromHit(h)
            local clsN = ""
            if a and a:IsValid() then
                pcall(function() clsN = string.lower(a:GetClass():GetFName():ToString()) end)
            end
            if string.find(clsN, "landscape", 1, true) then
                local impact = h.ImpactPoint or h.Location
                local normal = h.ImpactNormal or h.Normal or { X = 0, Y = 0, Z = 1 }
                if impact then
                    return { Z = impact.Z, normalZ = normal.Z or 1.0 }
                end
            end
        end
    end

    local hitRes = {}
    local ok, hit = pcall(function()
        return ksl:LineTraceSingle(
            world,
            { X = x, Y = y, Z = topZ },
            { X = x, Y = y, Z = botZ },
            0,      -- Visibility
            false,
            ignoreList,
            0,      -- None
            hitRes,
            true,
            zeroCol,
            zeroCol,
            0.0
        )
    end)
    if not ok or not hit then return nil end
    local impact = hitRes.ImpactPoint or hitRes.Location
    local normal = hitRes.ImpactNormal or hitRes.Normal or { X = 0, Y = 0, Z = 1 }
    if not impact then return nil end
    return { Z = impact.Z, normalZ = normal.Z or 1.0 }
end

M.traceGround = traceGround

local function getMeshBottomOffset(sm, scaleZ, precomputedMinZ)
    if precomputedMinZ ~= nil then
        return precomputedMinZ * (scaleZ or 1.0)
    end
    local minZ = 0.0
    pcall(function()
        if sm and sm:IsValid() and sm.ExtendedBounds then
            local b = sm.ExtendedBounds
            if b.Origin and b.BoxExtent then
                minZ = (b.Origin.Z or 0.0) - (b.BoxExtent.Z or 0.0)
            end
        end
    end)
    return minZ * (scaleZ or 1.0)
end

local function computeOrLoadLocations(world)
    local saved = state.data.locations
    local order = { "scrapyard", "quarry", "saltflat", "mine" }
    local allPresent = true
    for _, k in ipairs(order) do
        if not saved[k] then allPresent = false break end
    end
    if allPresent then
        return saved
    end

    for _, locId in ipairs(order) do
        if not saved[locId] then
            local site = layouts[locId]
            if site and site.center then
                local tx, ty, tz = site.center.X, site.center.Y, site.center.Z
                local gr = traceGround(world, tx, ty)
                if gr and math.abs(gr.Z) < 110000.0 then
                    saved[locId] = { X = math.floor(tx), Y = math.floor(ty), Z = math.floor(gr.Z), grounded = true }
                else
                    saved[locId] = { X = math.floor(tx), Y = math.floor(ty), Z = math.floor(tz), grounded = false }
                end
            end
        end
    end

    state.save()
    return saved
end

local function spawnStaticActor(world, x, y, z, yawDeg, meshPath, matPath, scaleVec, matSlot, pitchDeg, rollDeg)
    local smaCls = StaticFindObject("/Script/Engine.StaticMeshActor")
    local sm = loadAssetBlocking(meshPath)
    if not smaCls or not sm then return nil end

    local ok, actor = pcall(function()
        return world:SpawnActor(
            smaCls,
            { X = x, Y = y, Z = z },
            { Pitch = pitchDeg or 0, Yaw = yawDeg or 0, Roll = rollDeg or 0 }
        )
    end)
    if not ok or not actor or not actor:IsValid() then return nil end

    pcall(function()
        local comp = actor.StaticMeshComponent
        if comp and comp:IsValid() then
            comp:SetMobility(2) -- Movable
            comp:SetStaticMesh(sm)
            if matPath then
                local mi = loadAssetBlocking(matPath)
                if mi and mi:IsValid() then
                    comp:SetMaterial(matSlot or 0, mi)
                end
            end
            comp:SetCollisionProfileName(FName("BlockAll"), true)
            comp:SetMobility(1) -- Stationary
        end
        if scaleVec then
            actor:SetActorScale3D(scaleVec)
        end
    end)

    spawnedSiteActors[#spawnedSiteActors + 1] = actor
    trackSiteActor(actor)
    return actor
end

local function spawnPropSpec(world, baseX, baseY, fallbackZ, spec, preTracedGz)
    local meshInfo = layouts.MESH_PATHS[spec.key]
    if not meshInfo then return nil end

    local wx = baseX + spec.dx
    local wy = baseY + spec.dy
    local sc = spec.scale or 1.0
    local gz = preTracedGz
    if gz == nil then
        local gr = traceGround(world, wx, wy)
        gz = (gr and gr.Z or fallbackZ)
    end

    local sm = loadAssetBlocking(meshInfo.path)
    local smaCls = StaticFindObject("/Script/Engine.StaticMeshActor")
    if not smaCls or not sm then return nil end

    -- Snap exact mesh bottom (CUE4Parse minZ / ExtendedBounds fallback) flush onto Landscape
    local bottomOffset = getMeshBottomOffset(sm, sc, meshInfo.minZ)
    local spawnZ = (gz + (spec.dz or 0.0) - (spec.sink or 6.0)) - bottomOffset

    local ok, actor = pcall(function()
        return world:SpawnActor(
            smaCls,
            { X = wx, Y = wy, Z = spawnZ },
            { Pitch = spec.pitch or 0.0, Yaw = spec.yaw or 0.0, Roll = spec.roll or 0.0 }
        )
    end)
    if not ok or not actor or not actor:IsValid() then return nil end

    pcall(function()
        local comp = actor.StaticMeshComponent
        if comp and comp:IsValid() then
            comp:SetMobility(2)
            comp:SetStaticMesh(sm)
            if spec.mat then
                local mi = loadAssetBlocking(spec.mat)
                if mi and mi:IsValid() then
                    local numMats = 1
                    pcall(function() numMats = comp:GetNumMaterials() end)
                    for mIdx = 0, math.max(0, (numMats or 1) - 1) do
                        comp:SetMaterial(mIdx, mi)
                    end
                end
            end
            if math.abs(sc - 1.0) > 0.005 then
                actor:SetActorScale3D({ X = sc, Y = sc, Z = sc })
            end
            if spec.noColl then
                comp:SetCollisionProfileName(FName("NoCollision"), false)
            else
                comp:SetCollisionProfileName(FName("BlockAll"), true)
            end
            comp:SetMobility(1)
        end
    end)

    spawnedSiteActors[#spawnedSiteActors + 1] = actor
    trackSiteActor(actor)
    return actor
end

local function configureOreChunkActor(actor, resId, applyImpulse, isNewSpawn)
    if not actor or not actor:IsValid() or not resId then return false end
    local resCfg = config.RESOURCES[resId]
    if not resCfg then return false end

    local sm = loadAssetBlocking(resCfg.chunkMesh or config.ASSETS.SM_ORE_CHUNK)
    local mi = loadAssetBlocking(resCfg.chunkMat)
    local matSlot = resCfg.chunkMatSlot or 0

    pcall(function()
        local comp = actor.mainmesh
        if not (comp and comp:IsValid()) then
            comp = actor.StaticMeshComponent
        end
        if comp and comp:IsValid() then
            local alreadyMesh = false
            if sm and sm:IsValid() then
                pcall(function()
                    local curSm = comp.StaticMesh
                    if curSm and curSm:IsValid() and curSm:GetAddress() == sm:GetAddress() then
                        alreadyMesh = true
                    end
                end)
            end

            if not alreadyMesh and sm and sm:IsValid() then
                local inHand, inVeh, bPlaced = false, false, false
                pcall(function()
                    inHand = (actor["InHand?"] == true)
                    inVeh = (actor["InVehicle?"] == true)
                    bPlaced = (actor["bPlaced?"] == true)
                end)
                comp:SetMobility(2)
                comp:SetSimulatePhysics(false)
                comp:SetStaticMesh(sm)
                if mi and mi:IsValid() then
                    comp:SetMaterial(matSlot, mi)
                end
                if not inHand and not inVeh and not bPlaced then
                    pcall(function() comp:SetCollisionEnabled(3) end)
                    pcall(function() comp:SetEnableGravity(true) end)
                    pcall(function() comp:SetSimulatePhysics(true) end)
                    pcall(function() comp:WakeAllRigidBodies() end)
                    if applyImpulse then
                        pcall(function()
                            comp:AddImpulse({ X = math.random(-70, 70), Y = math.random(-70, 70), Z = 65.0 }, FName("None"), true)
                        end)
                    end
                end
            elseif mi and mi:IsValid() then
                comp:SetMaterial(matSlot, mi)
            end
        end
    end)

    pcall(function()
        local ic = actor.ItemComp
        if ic and ic:IsValid() then
            local itemStr = ic.ItemSTR
            if itemStr then
                itemStr.Name_2_6F690F4B49A6ACC8364A72BD676777BD = FText(resCfg.name)
                itemStr.NameEqual_38_57AABE70475C0E2C2D0008845C7B831E = FName("ra_" .. resId)
                itemStr.Price_8_8D1E308C48B2CD264D5506A2B4175887 = 0.0
                itemStr["Sellable?_43_9B45FC974C68BB75AA9DB49BEB527A2C"] = false
            end
        end
    end)

    M.registerInteract(actor, { kind = "chunk", resId = resId })
    local guid = isNewSpawn and ensureUniqueActorGuid(actor) or getActorGuidStr(actor)
    if guid then
        state.setWorldChunk(guid, resId)
    end
    return true
end

function M.refreshAllChunkActors()
    if not state.data.worldChunks or next(state.data.worldChunks) == nil then return end
    local list = FindAllOf("BP_ChickenMeat_C")
    if not list then return end
    for i = 1, #list do
        local a = list[i]
        if a and a:IsValid() and not isCDO(a) then
            local resId = nil
            local desc = M.lookupActor(a)
            if desc and desc.kind == "chunk" and desc.resId then
                resId = desc.resId
            end
            if not resId then
                local g = getActorGuidStr(a)
                if g then resId = state.getWorldChunk(g) end
            end
            if resId and config.RESOURCES[resId] then
                configureOreChunkActor(a, resId, false)
            end
        end
    end
end

function M.spawnOreChunkActor(world, x, y, z, resId, isUnderground, skipImpulse)
    local resCfg = config.RESOURCES[resId]
    if not resCfg then return nil end
    local chunkCls = loadClassBlocking(CHUNK_BP_PATH)
    local useFallback = false
    if not chunkCls or not chunkCls:IsValid() then
        chunkCls = StaticFindObject("/Script/Engine.StaticMeshActor")
        useFallback = true
    end
    local sm = loadAssetBlocking(resCfg.chunkMesh or config.ASSETS.SM_ORE_CHUNK)
    if not chunkCls or not sm then return nil end

    local spawnZ = z + 20.0
    if not isUnderground then
        local gr = traceGround(world, x, y, z + 150.0, z - 2500.0)
        if gr and gr.Z then
            spawnZ = gr.Z + 18.0
        else
            spawnZ = z + 18.0
        end
    else
        local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        local hitRes = {}
        local okH, hit = false, false
        if ksl and ksl:IsValid() then
            local ignoreList = buildIgnoreActorsList()
            local zeroCol = { R = 0, G = 0, B = 0, A = 0 }
            okH, hit = pcall(function()
                return ksl:LineTraceSingle(
                    world,
                    { X = x, Y = y, Z = z + 120.0 },
                    { X = x, Y = y, Z = z - 900.0 },
                    0,
                    false,
                    ignoreList,
                    0,
                    hitRes,
                    true,
                    zeroCol,
                    zeroCol,
                    0.0
                )
            end)
        end
        local impact = (okH and hit) and (hitRes.ImpactPoint or hitRes.Location) or nil
        if impact and impact.Z then
            spawnZ = impact.Z + 18.0
        else
            spawnZ = z + 18.0
        end
    end

    local yaw = math.random(0, 359)
    local ok, actor = pcall(function()
        return world:SpawnActor(chunkCls, { X = x, Y = y, Z = spawnZ }, { Pitch = 0, Yaw = yaw, Roll = 0 })
    end)
    if not ok or not actor or not actor:IsValid() then return nil end

    if useFallback then
        pcall(function()
            local comp = actor.StaticMeshComponent
            if comp and comp:IsValid() then
                comp:SetMobility(2)
                comp:SetSimulatePhysics(false)
                comp:SetStaticMesh(sm)
                local mi = loadAssetBlocking(resCfg.chunkMat)
                if mi and mi:IsValid() then comp:SetMaterial(resCfg.chunkMatSlot or 0, mi) end
                comp:SetCollisionProfileName(FName("PhysicsActor"), true)
                pcall(function() comp:SetCollisionEnabled(3) end)
                pcall(function() comp:SetEnableGravity(true) end)
                comp:SetSimulatePhysics(true)
                pcall(function() comp:WakeAllRigidBodies() end)
                if not skipImpulse then
                    pcall(function()
                        comp:AddImpulse({ X = math.random(-70, 70), Y = math.random(-70, 70), Z = 65.0 }, FName("None"), true)
                    end)
                end
            end
        end)
        M.registerInteract(actor, { kind = "chunk", resId = resId })
    else
        configureOreChunkActor(actor, resId, not skipImpulse, true)
        delayOnGameThread(150, function()
            if actor and actor:IsValid() then
                configureOreChunkActor(actor, resId, false, true)
            end
        end)
    end
    return actor
end

local function setVeinDepleted(veinActor, depleted)
    if not veinActor or not veinActor:IsValid() then return end
    pcall(function()
        veinActor:SetActorHiddenInGame(depleted)
        veinActor:SetActorEnableCollision(not depleted)
    end)
end

function M.depleteVein(nodeId)
    state.data.depletedNodes[nodeId] = true
    state.save()
    local info = veinActors[nodeId]
    if info and info.actor then
        setVeinDepleted(info.actor, true)
    end
end

local function spawnVein(world, nodeId, resId, x, y, z, yawDeg, snapToGround, scaleVec, hostMatOverride)
    local resCfg = config.RESOURCES[resId]
    if not resCfg then return nil end
    local gz = z
    if snapToGround then
        local gr = traceGround(world, x, y)
        if gr then gz = gr.Z - 12.0 end
    end
    local pitch = math.random(-3, 3)
    local roll = math.random(-3, 3)
    local actor = spawnStaticActor(
        world, x, y, gz, yawDeg,
        resCfg.mesh, resCfg.mat, scaleVec, resCfg.matSlot or 1, pitch, roll
    )
    if not actor then return nil end

    if hostMatOverride and (resCfg.matSlot or 1) ~= 0 then
        pcall(function()
            local comp = actor.StaticMeshComponent
            local hostMi = loadAssetBlocking(hostMatOverride)
            if comp and comp:IsValid() and hostMi and hostMi:IsValid() then
                comp:SetMaterial(0, hostMi)
            end
        end)
    end

    local isDep = (state.data.depletedNodes[nodeId] == true)
    veinActors[nodeId] = { actor = actor, resId = resId }
    if activeBuildLocId then
        local vBucket = veinIdsByLoc[activeBuildLocId]
        if not vBucket then
            vBucket = {}
            veinIdsByLoc[activeBuildLocId] = vBucket
        end
        vBucket[#vBucket + 1] = nodeId
    end
    M.registerInteract(actor, { kind = "vein", nodeId = nodeId, resId = resId })
    if isDep then
        setVeinDepleted(actor, true)
    end
    return actor
end

local function spawnPointLight(world, x, y, z, intensity, radius, r, g, b)
    local plCls = StaticFindObject("/Script/Engine.PointLight")
    if not plCls or not plCls:IsValid() then return nil end
    local ok, lt = pcall(function()
        return world:SpawnActor(plCls, { X = x, Y = y, Z = z }, { Pitch = 0, Yaw = 0, Roll = 0 })
    end)
    if not ok or not lt or not lt:IsValid() then return nil end
    pcall(function()
        local comp = lt.PointLightComponent
        if comp and comp:IsValid() then
            comp:SetMobility(2)
            comp:SetIntensity(intensity or 2000.0)
            comp:SetAttenuationRadius(radius or 1000.0)
            comp:SetLightColor({ R = r or 1.0, G = g or 0.62, B = b or 0.26, A = 1.0 }, true)
        end
    end)
    trackSiteActor(lt)
    return lt
end

local function finishSiteLightsAndMine(world, locId, cx, cy, cz, site, preIgnore)
    -- Spawn warm site lights above poles/camps
    for _, lt in ipairs(site.lights or {}) do
        local gr = traceGround(world, cx + lt.dx, cy + lt.dy, nil, nil, preIgnore)
        local lz = (gr and gr.Z or cz) + (lt.dz or 720.0)
        spawnPointLight(world, cx + lt.dx, cy + lt.dy, lz, lt.intensity or 2400.0, lt.radius or 1600.0, 1.0, 0.72, 0.38)
    end

    -- Mine portal + underground 2-tier cavern
    if locId == "mine" and site.portal then
        local pt = site.portal
        local px, py, pYaw = pt.X, pt.Y, pt.yaw
        local grP = traceGround(world, px + (pt.entryOffsetX or 0) * 0.45, py + (pt.entryOffsetY or 0) * 0.45, nil, nil, preIgnore)
        local pz = (grP and grP.Z or pt.z) - 10.0

        local portal = spawnStaticActor(world, px, py, pz, pYaw, config.ASSETS.SM_MINE_PORTAL, nil, nil)
        if portal then
            M.registerInteract(portal, { kind = "portalIn" })
        end

        -- Warm entrance lantern mounted at front lintel
        local rad = math.rad(pYaw)
        local fx, fy = math.cos(rad), math.sin(rad)
        spawnStaticActor(world, px + fx * 140.0, py + fy * 140.0, pz + 305.0, pYaw, NATIVE.BARN_LAMP, nil, nil)
        spawnPointLight(world, px + fx * 175.0, py + fy * 175.0, pz + 280.0, 2200.0, 950.0, 1.0, 0.65, 0.28)

        -- Data-driven 2-level branching underground cavern (pz - 25000)
        local mx, my, mz = px, py, pz - 25000.0
        local ug = site.underground
        if ug then
            for _, seg in ipairs(ug.modules or {}) do
                local assetPath = config.ASSETS[seg.asset]
                if assetPath then
                    local actor = spawnStaticActor(
                        world,
                        mx + seg.dx,
                        my + seg.dy,
                        mz + (seg.dz or 0.0),
                        seg.yaw or 0.0,
                        assetPath,
                        nil,
                        nil
                    )
                    if actor and seg.interact then
                        M.registerInteract(actor, { kind = seg.interact })
                    end
                end
            end

            for _, p in ipairs(ug.props or {}) do
                local meshInfo = layouts.MESH_PATHS[p.key]
                local meshPath = (meshInfo and meshInfo.path) or NATIVE[p.key]
                if meshPath then
                    local actor = spawnStaticActor(
                        world,
                        mx + p.dx,
                        my + p.dy,
                        mz + (p.dz or 0.0),
                        p.yaw or 0.0,
                        meshPath,
                        nil,
                        nil
                    )
                    if actor and p.noColl then
                        pcall(function()
                            local comp = actor.StaticMeshComponent
                            if comp and comp:IsValid() then
                                comp:SetCollisionProfileName(FName("NoCollision"), false)
                            end
                        end)
                    end
                end
            end

            for _, n in ipairs(ug.veins or {}) do
                local sc = n.scale or 0.90
                spawnVein(
                    world,
                    n.id,
                    n.res,
                    mx + n.dx,
                    my + n.dy,
                    mz + (n.dz or 0.0) - 6.0,
                    n.yaw or 0.0,
                    false,
                    { X = sc, Y = sc, Z = sc },
                    MAT_CAVE_ROCK
                )
            end

            for _, lt in ipairs(ug.lights or {}) do
                spawnPointLight(
                    world,
                    mx + lt.dx,
                    my + lt.dy,
                    mz + (lt.dz or 215.0),
                    lt.intensity or 1600.0,
                    lt.radius or 1000.0,
                    lt.r or 1.0,
                    lt.g or 0.58,
                    lt.b or 0.24
                )
            end

            local sp = ug.spawn or { dx = -120.0, dy = 0.0, dz = 115.0 }
            surfaceLocations.mineEntry = { X = px + (pt.entryOffsetX or 360.0), Y = py + (pt.entryOffsetY or 0.0), Z = pz + 130.0 }
            surfaceLocations.mineUnderground = { X = mx + (sp.dx or -120.0), Y = my + (sp.dy or 0.0), Z = mz + (sp.dz or 115.0) }
        end
    end
end

local function enqueueSiteBuild(world, locId, pos, extraIgnore, isHotReload, destroyedCount)
    local site = layouts[locId]
    if not site then return end

    for i = #activeBuildJobs, 1, -1 do
        if activeBuildJobs[i].locId == locId then
            table.remove(activeBuildJobs, i)
        end
    end

    builtSites[locId] = "building"
    siteActorsByLoc[locId] = siteActorsByLoc[locId] or {}
    veinIdsByLoc[locId] = veinIdsByLoc[locId] or {}

    local preIgnore = buildIgnoreActorsList()
    if extraIgnore then
        for i = 1, #extraIgnore do
            local a = extraIgnore[i]
            if a and a:IsValid() then preIgnore[#preIgnore + 1] = a end
        end
    end

    activeBuildJobs[#activeBuildJobs + 1] = {
        locId = locId,
        pos = pos,
        site = site,
        cx = pos.X or site.center.X,
        cy = pos.Y or site.center.Y,
        cz = pos.Z or site.center.Z,
        preIgnore = preIgnore,
        propsList = site.props or {},
        veinsList = site.veins or {},
        propGz = {},
        veinGz = {},
        phase = "trace_props",
        idx = 1,
        isHotReload = isHotReload == true,
        destroyedCount = destroyedCount or 0,
    }
end

function M.stepPendingBuild(world)
    if #activeBuildJobs == 0 or not world or not world:IsValid() then return end
    local job = activeBuildJobs[1]
    local prevBuildLocId = activeBuildLocId
    activeBuildLocId = job.locId

    local okStep, errStep = pcall(function()
        if job.phase == "trace_props" then
            local props = job.propsList
            local last = math.min(#props, job.idx + BUILD_TRACE_BATCH - 1)
            for i = job.idx, last do
                local spec = props[i]
                local gr = traceGround(world, job.cx + spec.dx, job.cy + spec.dy, nil, nil, job.preIgnore)
                job.propGz[i] = (gr and gr.Z or job.cz)
            end
            job.idx = last + 1
            if job.idx > #props then
                job.phase = "trace_veins"
                job.idx = 1
            end
        elseif job.phase == "trace_veins" then
            local veins = job.veinsList
            local last = math.min(#veins, job.idx + BUILD_TRACE_BATCH - 1)
            for i = job.idx, last do
                local v = veins[i]
                local gr = traceGround(world, job.cx + v.dx, job.cy + v.dy, nil, nil, job.preIgnore)
                job.veinGz[i] = gr and gr.Z or nil
            end
            job.idx = last + 1
            if job.idx > #veins then
                job.phase = "spawn_props"
                job.idx = 1
            end
        elseif job.phase == "spawn_props" then
            local props = job.propsList
            local last = math.min(#props, job.idx + BUILD_SPAWN_BATCH - 1)
            for i = job.idx, last do
                spawnPropSpec(world, job.cx, job.cy, job.cz, props[i], job.propGz[i])
            end
            job.idx = last + 1
            if job.idx > #props then
                job.phase = "spawn_veins"
                job.idx = 1
            end
        elseif job.phase == "spawn_veins" then
            local veins = job.veinsList
            local last = math.min(#veins, job.idx + BUILD_SPAWN_BATCH - 1)
            for i = job.idx, last do
                local v = veins[i]
                local sc = v.scale or 1.1
                local gz = job.veinGz[i]
                local vZ = gz and (gz - 12.0) or job.cz
                spawnVein(world, v.id, v.res, job.cx + v.dx, job.cy + v.dy, vZ, v.yaw, (gz == nil), { X = sc, Y = sc, Z = sc }, v.hostMat)
            end
            job.idx = last + 1
            if job.idx > #veins then
                job.phase = "finish"
            end
        elseif job.phase == "finish" then
            finishSiteLightsAndMine(world, job.locId, job.cx, job.cy, job.cz, job.site, job.preIgnore)
            builtSites[job.locId] = true
            table.remove(activeBuildJobs, 1)

            local pCnt = #job.propsList
            local vCnt = #job.veinsList
            local meta = config.LOCATIONS_META[job.locId]
            local title = meta and meta.title or job.locId
            if job.isHotReload then
                hud.toast(string.format("Hot-Reload: %s (%d пропов, %d жил)", title, pCnt, vCnt), 3.5)
                print(string.format("[RanchAutomation] Hot-Reloaded '%s' (destroyed=%d, props=%d, veins=%d) @ Z=%.0f\n",
                    job.locId, job.destroyedCount, pCnt, vCnt, job.pos.Z or job.cz))
            else
                hud.toast(string.format("Локация построена: %s (Z=%.0f)", title, job.pos.Z or job.cz), 3.0)
                print(string.format("[RanchAutomation] Streamed & built '%s' (%d props, %d veins) on terrain Z=%.0f\n",
                    job.locId, pCnt, vCnt, job.pos.Z or job.cz))
            end
        end
    end)

    activeBuildLocId = prevBuildLocId
    if not okStep then
        builtSites[job.locId] = nil
        table.remove(activeBuildJobs, 1)
        print("[RanchAutomation] stepPendingBuild error (" .. tostring(job.locId) .. "): " .. tostring(errStep) .. "\n")
    end
end

local function tryRegisterWorldMapHooks(mgr)
    if markersHooked or not mgr or not mgr:IsValid() then return end
    local fullCls = ""
    pcall(function() fullCls = mgr:GetClass():GetFullName() or "" end)
    local clsPath = fullCls:match("^%S+%s+(.+)$")
    if not clsPath or clsPath == "" then return end

    markersHooked = true
    pcall(function()
        RegisterHook(clsPath .. ":AddMarkers", function()
            delayOnGameThread(60, function() M.syncWorldMapMarkers() end)
        end)
    end)
    pcall(function()
        RegisterHook(clsPath .. ":ToggleOn", function()
            delayOnGameThread(60, function() M.syncWorldMapMarkers() end)
        end)
    end)
    print("[RanchAutomation] Hooked WorldMap Manager (" .. clsPath .. ")\n")
end

function M.syncWorldMapMarkers()
    if not next(worldLocationActors) then return end
    local mgrs = FindAllOf("C_Manager-WorldMap_C")
    if not mgrs then return end
    for i = 1, #mgrs do
        local mgr = mgrs[i]
        if mgr and mgr:IsValid() and not isCDO(mgr) then
            tryRegisterWorldMapHooks(mgr)
            local mAddr = mgr:GetAddress()
            if not addedToMgr[mAddr] then addedToMgr[mAddr] = {} end
            local addedAny = false
            for locId, wl in pairs(worldLocationActors) do
                if wl and wl:IsValid() and not addedToMgr[mAddr][locId] then
                    local ok1 = pcall(function() mgr["Add Location"](mgr, wl) end)
                    local ok2 = pcall(function() mgr:AddLocationMarker(wl, true) end)
                    if ok1 or ok2 then
                        addedToMgr[mAddr][locId] = true
                        addedAny = true
                    end
                end
            end
            if addedAny then
                pcall(function() mgr:UpdateMarkers() end)
                print("[RanchAutomation] Synced 4 custom markers onto WorldMap.\n")
            end
        end
    end
end

local function createWorldMapLocations(world, locs)
    worldLocationActors = {}
    local wlCls = nil
    local existingWL = FindFirstOf("WorldLocation_C")
    if existingWL and existingWL:IsValid() then
        pcall(function() wlCls = existingWL:GetClass() end)
    end
    if not wlCls then
        wlCls = StaticFindObject("/Game/Maps/WorldMap/WorldLocation.WorldLocation_C")
    end
    if not wlCls or not wlCls:IsValid() then
        print("[RanchAutomation] WARNING: WorldLocation_C class not found yet.\n")
        return false
    end

    for _, locId in ipairs({ "scrapyard", "quarry", "saltflat", "mine" }) do
        local pos = locs[locId]
        local meta = config.LOCATIONS_META[locId]
        if pos and meta then
            local ok, wl = pcall(function()
                return world:SpawnActor(wlCls, { X = pos.X, Y = pos.Y, Z = pos.Z + 180.0 }, { Pitch = 0, Yaw = 0, Roll = 0 })
            end)
            if ok and wl and wl:IsValid() then
                pcall(function()
                    wl.Display = true
                    wl.LocationText = FText(meta.title)
                    wl["Ranch?"] = false
                    wl.Tint = { SpecifiedColor = { R = 1.0, G = 1.0, B = 1.0, A = 1.0 }, ColorUseRule = 0 }
                    local iconTex = loadAssetBlocking(meta.iconPath)
                    if iconTex and iconTex:IsValid() then
                        wl.LocationIcon = iconTex
                    end
                    wl:UpdateText(FText(meta.title))
                end)
                worldLocationActors[locId] = wl
            end
        end
    end

    M.syncWorldMapMarkers()
    return true
end

function M.ensureWorldSpawned(world)
    if not world or not world:IsValid() then return false end
    local wAddr = world:GetAddress()
    if spawnedForWorldAddr == wAddr then return true end
    if not M.isSouthwestDlc() then return false end

    local locs = computeOrLoadLocations(world)
    if not (locs.scrapyard and locs.quarry and locs.saltflat and locs.mine) then
        return false
    end

    spawnedForWorldAddr = wAddr
    builtSites = {}
    veinActors = {}
    interactRegistry = {}
    spawnedSiteActors = {}
    siteActorsByLoc = {}
    veinIdsByLoc = {}
    activeBuildLocId = nil
    activeBuildJobs = {}
    assetCache = {}
    addedToMgr = {}

    surfaceLocations = {
        scrapyard = locs.scrapyard,
        quarry    = locs.quarry,
        saltflat  = locs.saltflat,
        mine      = locs.mine,
    }

    createWorldMapLocations(world, locs)

    for _, locId in ipairs({ "scrapyard", "quarry", "saltflat", "mine" }) do
        local p = locs[locId]
        if p then
            print(string.format("[RanchAutomation] Location '%s' @ X=%.0f Y=%.0f Z=%.0f (grounded=%s)\n",
                locId, p.X, p.Y, p.Z, tostring(p.grounded)))
        end
    end
    return true
end

function M.rebuildSite(world, locId)
    if not world or not world:IsValid() or not locId then return false end

    local destroyedCount = 0
    local bucket = siteActorsByLoc[locId]
    local removedSet = {}
    if bucket then
        for i = 1, #bucket do
            local a = bucket[i]
            if a and a:IsValid() then
                local okA, addr = pcall(function() return a:GetAddress() end)
                if okA and addr then removedSet[addr] = true end
                M.unregisterInteract(a)
                pcall(function() a:K2_DestroyActor() end)
                destroyedCount = destroyedCount + 1
            end
        end
    end
    if next(removedSet) then
        local kept = {}
        for i = 1, #spawnedSiteActors do
            local a = spawnedSiteActors[i]
            if a and a:IsValid() then
                local okA, addr = pcall(function() return a:GetAddress() end)
                if not (okA and addr and removedSet[addr]) then
                    kept[#kept + 1] = a
                end
            end
        end
        spawnedSiteActors = kept
    end

    local vIds = veinIdsByLoc[locId]
    if vIds then
        for i = 1, #vIds do
            veinActors[vIds[i]] = nil
        end
    end
    siteActorsByLoc[locId] = nil
    veinIdsByLoc[locId] = nil
    builtSites[locId] = nil

    -- Reload site_layouts.lua directly from disk via dofile (bypasses any UE4SS require cache)
    local layoutFile = getScriptDir() .. "site_layouts.lua"
    local okL, newL = pcall(dofile, layoutFile)
    if not (okL and type(newL) == "table") then
        print("[RanchAutomation] Hot-Reload dofile failed (" .. tostring(newL) .. "), trying require...\n")
        package.loaded["site_layouts"] = nil
        okL, newL = pcall(require, "site_layouts")
    end
    if okL and type(newL) == "table" then
        layouts = newL
    else
        print("[RanchAutomation] Hot-Reload ERROR loading site_layouts.lua: " .. tostring(newL) .. "\n")
    end

    local pos = state.data.locations and state.data.locations[locId]
    if not pos then return false end
    local gr = traceGround(world, pos.X, pos.Y, nil, nil, bucket)
    if gr and math.abs(gr.Z) < 110000.0 then
        pos.Z = math.floor(gr.Z)
        pos.grounded = true
        state.save()
    end

    local wl = worldLocationActors[locId]
    if wl and wl:IsValid() then
        pcall(function() wl:K2_SetActorLocation({ X = pos.X, Y = pos.Y, Z = pos.Z + 180.0 }, false, {}, true) end)
    end

    enqueueSiteBuild(world, locId, pos, bucket, true, destroyedCount)
    return true
end

function M.ensureNearbySitesBuilt(world, pawn)
    if not world or not world:IsValid() or not spawnedForWorldAddr then return end
    M.syncWorldMapMarkers()
    if not pawn or not pawn:IsValid() then return end

    local okP, pLoc = pcall(function() return pawn:K2_GetActorLocation() end)
    if not okP or not pLoc then return end

    local rf = io.open(RELOAD_FLAG_FILE, "r")
    if rf then
        local raw = rf:read("*a") or ""
        rf:close()
        pcall(os.remove, RELOAD_FLAG_FILE)
        local cmd = raw:match("^%s*(.-)%s*$") or ""
        if cmd == "all" then
            for _, locId in ipairs({ "scrapyard", "quarry", "saltflat", "mine" }) do
                if builtSites[locId] then
                    M.rebuildSite(world, locId)
                end
            end
        elseif cmd == "scrapyard" or cmd == "quarry" or cmd == "saltflat" or cmd == "mine" then
            M.rebuildSite(world, cmd)
        else
            local bestLocId, bestDistSq = nil, math.huge
            for _, locId in ipairs({ "scrapyard", "quarry", "saltflat", "mine" }) do
                local pos = state.data.locations and state.data.locations[locId]
                if pos then
                    local dx, dy = pLoc.X - pos.X, pLoc.Y - pos.Y
                    local d2 = dx * dx + dy * dy
                    if d2 < bestDistSq then
                        bestDistSq = d2
                        bestLocId = locId
                    end
                end
            end
            if bestLocId then
                M.rebuildSite(world, bestLocId)
            end
        end
    end

    local locs = state.data.locations
    for _, locId in ipairs({ "scrapyard", "quarry", "saltflat", "mine" }) do
        local pos = locs[locId]
        if pos and not builtSites[locId] then
            local dx, dy = pLoc.X - pos.X, pLoc.Y - pos.Y
            local distSq = dx * dx + dy * dy
            if distSq <= (85000.0 * 85000.0) then
                local gr = traceGround(world, pos.X, pos.Y)
                if gr then
                    pos.Z = math.floor(gr.Z)
                    pos.grounded = true
                    state.save()

                    local wl = worldLocationActors[locId]
                    if wl and wl:IsValid() then
                        pcall(function() wl:K2_SetActorLocation({ X = pos.X, Y = pos.Y, Z = pos.Z + 180.0 }, false, {}, true) end)
                    end

                    enqueueSiteBuild(world, locId, pos, nil, false, 0)
                end
            end
        end
    end
end

function M.resetWorld()
    spawnedForWorldAddr = nil
    builtSites = {}
    veinActors = {}
    interactRegistry = {}
    spawnedSiteActors = {}
    siteActorsByLoc = {}
    veinIdsByLoc = {}
    activeBuildLocId = nil
    activeBuildJobs = {}
    assetCache = {}
    worldLocationActors = {}
    addedToMgr = {}
    surfaceLocations = nil
end

function M.getMineTeleports()
    if not surfaceLocations then return nil, nil end
    return surfaceLocations.mineEntry, surfaceLocations.mineUnderground
end

function M.checkDailyRespawn()
    local gs = FindFirstOf("GameGS_C")
    if not gs or not gs:IsValid() or isCDO(gs) then return end
    local okD, day = pcall(function() return gs.DayInGame end)
    if not okD or type(day) ~= "number" then return end

    if state.data.lastRespawnDay < 0 then
        state.data.lastRespawnDay = day
        state.save()
        return
    end
    if day <= state.data.lastRespawnDay then return end

    state.data.lastRespawnDay = day
    local recovered = 0
    local keys = {}
    for nodeId, dep in pairs(state.data.depletedNodes) do
        if dep then keys[#keys + 1] = nodeId end
    end
    for _, nodeId in ipairs(keys) do
        if math.random() <= config.GAMEPLAY.DAILY_RESPAWN_CHANCE then
            state.data.depletedNodes[nodeId] = nil
            local info = veinActors[nodeId]
            if info and info.actor then
                setVeinDepleted(info.actor, false)
            end
            recovered = recovered + 1
        end
    end
    state.save()
    if recovered > 0 then
        hud.toast(string.format("Новый день (%d): восстановилось жил ресурсов — %d", day, recovered), 4.5)
    end
end

function M.spawnCustomVeinAt(world, resId, x, y, z, yaw)
    if not world or not world:IsValid() then return nil end
    local resCfg = config.RESOURCES[resId]
    if not resCfg then return nil end
    devVeinSeq = devVeinSeq + 1
    local nodeId = string.format("dev_%s_%d", resId, devVeinSeq)
    return spawnVein(world, nodeId, resId, x, y, z, yaw or 0.0, true, nil, nil)
end

function M.spawnOreCrateAt(world, x, y, z, yaw)
    if not world or not world:IsValid() then return nil end
    local coolerCls = loadClassBlocking("/Game/CoreFiles/Blueprints/Actors/BP_Cooler.BP_Cooler_C")
    if not coolerCls or not coolerCls:IsValid() then return nil end
    local gr = traceGround(world, x, y, z + 200.0, z - 2500.0)
    local spawnZ = (gr and gr.Z or z) + 25.0
    local ok, actor = pcall(function()
        return world:SpawnActor(coolerCls, { X = x, Y = y, Z = spawnZ }, { Pitch = 0, Yaw = (yaw or 0) + 180.0, Roll = 0 })
    end)
    if not ok or not actor or not actor:IsValid() then return nil end
    local s = config.SHOP.CRATE_SCALE or 1.003
    pcall(function() actor:SetActorScale3D({ X = s, Y = s, Z = s }) end)
    pcall(function() actor.ContainerTag = FName("ra_ore_crate_only") end)
    local guid = ensureUniqueActorGuid(actor)
    if guid then state.ensureCrate(guid) end
    local sm = loadAssetBlocking(config.ASSETS.SM_ORE_CRATE)
    local mi = loadAssetBlocking("/Game/Mods/RanchAutomation/MI_OreCrate.MI_OreCrate")
    pcall(function()
        local meshComp = actor.mainmesh
        if meshComp and meshComp:IsValid() then
            if sm and sm:IsValid() then meshComp:SetStaticMesh(sm) end
            if mi and mi:IsValid() then meshComp:SetMaterial(0, mi) end
        end
    end)
    return actor
end

function M.processDevSpawnFlag(world, pawn)
    if not world or not world:IsValid() then return end
    local f = io.open(SPAWN_FLAG_FILE, "r")
    if not f then return end
    local raw = f:read("*a") or ""
    f:close()
    pcall(os.remove, SPAWN_FLAG_FILE)

    for line in string.gmatch(raw, "[^\r\n]+") do
        local kind, id, qtyStr, xStr, yStr, zStr, yawStr = string.match(line, "^([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)$")
        if kind and id then
            local qty = math.max(1, tonumber(qtyStr) or 1)
            local x = tonumber(xStr) or 0.0
            local y = tonumber(yStr) or 0.0
            local z = tonumber(zStr) or 0.0
            local yaw = tonumber(yawStr) or 0.0
            if pawn and pawn:IsValid() and x == 0.0 and y == 0.0 then
                pcall(function()
                    local pl = pawn:K2_GetActorLocation()
                    if pl then x, y, z = pl.X, pl.Y, pl.Z end
                end)
            end

            if kind == "chunk" then
                local rc = config.RESOURCES[id]
                local okCnt = 0
                for i = 1, qty do
                    local ang = math.rad((i - 1) * (360.0 / math.max(1, qty)))
                    local radCm = (qty > 1) and math.min(95.0, 35.0 + qty * 5.0) or 0.0
                    local a = M.spawnOreChunkActor(world, x + math.cos(ang) * radCm, y + math.sin(ang) * radCm, z, id, false, false)
                    if a then okCnt = okCnt + 1 end
                end
                hud.toast(string.format("Заспавнено: %s ×%d", rc and rc.name or id, okCnt), 3.0)
            elseif kind == "vein" then
                local rc = config.RESOURCES[id]
                local a = M.spawnCustomVeinAt(world, id, x, y, z, yaw)
                if a then
                    hud.toast("Заспавнена жила: " .. (rc and rc.name or id), 3.0)
                else
                    hud.toast("Не удалось заспавнить жилу: " .. tostring(id), 3.0)
                end
            elseif kind == "crate" then
                local a = M.spawnOreCrateAt(world, x, y, z, yaw)
                if a then
                    hud.toast(string.format("Заспавнен Ящик для руды [0/%d]", config.GAMEPLAY.CRATE_CAPACITY), 3.0)
                else
                    hud.toast("Не удалось заспавнить Ящик для руды.", 3.0)
                end
            elseif kind == "tier" then
                local tier = math.max(0, math.min(3, math.floor(tonumber(id) or 1)))
                state.data.toolTier = tier
                state.save()
                hud.toast("Инструмент добычи: " .. (config.TOOL_TIERS[tier] or ("Тир " .. tier)), 3.0)
            end
        end
    end
end

return M
