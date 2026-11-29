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
local SPAWNED_IDS_FILE = getScriptDir() .. "ranch_automation_spawned_ids.json"
local EVAL_LUA_FILE    = getScriptDir() .. "ranch_automation_eval.lua"
local EVAL_OUT_FILE    = getScriptDir() .. "ranch_automation_eval_out.txt"
local devVeinSeq       = 0

local M = {}

local spawnedForWorldAddr = nil
local markersHooked = false
local markersSyncedOnce = false
local worldLocationActors = {} -- locId -> AWorldLocation_C
local addedToMgr = {}          -- mgrAddr -> { [locId] = true }
local builtSites = {}          -- locId -> true
local veinActors = {}          -- nodeId -> { actor=..., resId=... }
local interactRegistry = {}    -- actorAddr -> descriptor table
local spawnedSiteActors = {}   -- list of spawned site actors ignored by Landscape trace
local spawnedSiteActorSet = {} -- actorAddr -> true (excluded from foliage clear)
local siteActorsByLoc = {}     -- locId -> list of spawned site actors/lights for hot-reload
local veinIdsByLoc = {}        -- locId -> list of vein nodeIds for hot-reload
local spawnedIdRegistry = {}   -- actorFName -> { id, key, site, dx_m, dy_m }
local activeBuildLocId = nil   -- current locId during buildSiteFromLayout / stepPendingBuild
local activeBuildJobs = {}     -- queue of chunked site build jobs
local assetCache = {}          -- assetPath -> UObject cache
local lockedVehicleAddrs = {}  -- actorAddr -> true (static non-drivable vehicles)
local vehicleLockHooksRegistered = false
local BUILD_TRACE_BATCH = 24
local BUILD_SPAWN_BATCH = 12
local loggedMissingAssets = {}
local clearedFoliageComps = {} -- compAddr -> true
local lastFoliageClearAt = 0.0
local grassMidCache = {}       -- origMatFullName -> MID
local grassMidAddrSet = {}     -- MID GetAddress -> true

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
    if actor and actor:IsValid() then
        local okA, addr = pcall(function() return actor:GetAddress() end)
        if okA and addr then
            spawnedSiteActorSet[addr] = true
        end
    end
    if activeBuildLocId and actor and actor:IsValid() then
        local bucket = siteActorsByLoc[activeBuildLocId]
        if not bucket then
            bucket = {}
            siteActorsByLoc[activeBuildLocId] = bucket
        end
        bucket[#bucket + 1] = actor
    end
end

local function jsonEscape(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\r", "\\r"):gsub("\n", "\\n"):gsub("\t", "\\t")
    return '"' .. s .. '"'
end

local function registerSpawnedId(actor, info)
    if not actor or not actor:IsValid() or not info then return end
    local okFn, fn = pcall(function() return actor:GetFName():ToString() end)
    if not okFn or not fn or fn == "" then return end
    spawnedIdRegistry[fn] = {
        id   = tostring(info.id or fn),
        key  = tostring(info.key or "unknown"),
        site = tostring(info.site or activeBuildLocId or "unknown"),
        dx_m = tonumber(info.dx_m) or 0.0,
        dy_m = tonumber(info.dy_m) or 0.0,
    }
end

local function writeSpawnedIdsFile()
    local f, err = io.open(SPAWNED_IDS_FILE, "w")
    if not f then
        print("[RanchAutomation] Failed to write spawned_ids.json: " .. tostring(err) .. "\n")
        return false
    end
    local lines = { "{" }
    lines[#lines + 1] = '  "centers": {'
    local cKeys = { "scrapyard", "quarry", "saltflat", "mine" }
    local cOut = {}
    for _, locId in ipairs(cKeys) do
        local pos = (surfaceLocations and surfaceLocations[locId]) or (layouts[locId] and layouts[locId].center)
        if pos and pos.X and pos.Y and pos.Z then
            cOut[#cOut + 1] = string.format(
                '    %s: { "X": %.2f, "Y": %.2f, "Z": %.2f }',
                jsonEscape(locId), pos.X, pos.Y, pos.Z
            )
        end
    end
    if #cOut > 0 then
        lines[#lines + 1] = table.concat(cOut, ",\n")
    end
    lines[#lines + 1] = "  },"
    lines[#lines + 1] = '  "actors": {'
    local aNames = {}
    for fn in pairs(spawnedIdRegistry) do
        aNames[#aNames + 1] = fn
    end
    table.sort(aNames)
    local aOut = {}
    for i = 1, #aNames do
        local fn = aNames[i]
        local e = spawnedIdRegistry[fn]
        aOut[#aOut + 1] = string.format(
            '    %s: { "id": %s, "key": %s, "site": %s, "dx_m": %.2f, "dy_m": %.2f }',
            jsonEscape(fn), jsonEscape(e.id), jsonEscape(e.key), jsonEscape(e.site), e.dx_m or 0.0, e.dy_m or 0.0
        )
    end
    if #aOut > 0 then
        lines[#lines + 1] = table.concat(aOut, ",\n")
    end
    lines[#lines + 1] = "  }"
    lines[#lines + 1] = "}"
    f:write(table.concat(lines, "\n") .. "\n")
    f:close()
    return true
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

local checkedMeshCollision = {}

local function countAggElems(agg)
    if not agg then return 0 end
    local total = 0
    for _, field in ipairs({ "SphereElems", "BoxElems", "SphylElems", "ConvexElems" }) do
        local ok, arr = pcall(function() return agg[field] end)
        if ok and arr then
            local okN, n = pcall(function()
                if arr.GetArrayNum then return arr:GetArrayNum() end
                return #arr
            end)
            if okN and type(n) == "number" then
                total = total + n
            end
        end
    end
    return total
end

local function ensureMeshCollision(sm, meshPath)
    if not sm or not sm:IsValid() then return end
    local key = tostring(meshPath or sm:GetAddress())
    if checkedMeshCollision[key] then return end
    checkedMeshCollision[key] = true

    local ok, bs = pcall(function() return sm.BodySetup end)
    if not ok or not bs or not bs:IsValid() then return end

    local totalSimple = 0
    pcall(function() totalSimple = countAggElems(bs.AggGeom) end)
    local forceCliff = string.find(key, "Desert_Western_Cliff_Sheer", 1, true) ~= nil
    if totalSimple == 0 or forceCliff then
        local prevCTF = 0
        pcall(function() prevCTF = bs.CollisionTraceFlag end)
        if prevCTF ~= 3 then
            local okSet = pcall(function() bs.CollisionTraceFlag = 3 end) -- CTF_UseComplexAsSimple
            if okSet then
                local shortName = string.match(key, "([^/%.]+)$") or key
                print(string.format("[RanchAutomation] Enabled CTF_UseComplexAsSimple collision on %s (simpleElems=%d, prevCTF=%s)\n",
                    shortName, totalSimple, tostring(prevCTF)))
            end
        end
    end
end

local function spawnStaticActor(world, x, y, z, yawDeg, meshPath, matPath, scaleVec, matSlot, pitchDeg, rollDeg)
    local smaCls = StaticFindObject("/Script/Engine.StaticMeshActor")
    local sm = loadAssetBlocking(meshPath)
    if not smaCls or not sm then return nil end

    ensureMeshCollision(sm, meshPath)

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
            comp:SetCollisionEnabled(3) -- QueryAndPhysics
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

local function ensureVehicleLockHooks()
    if vehicleLockHooksRegistered then return end
    vehicleLockHooksRegistered = true

    pcall(function()
        RegisterHook("/Game/AdvancedCars/PlayableVehicles/BP_AV_CarBase.BP_AV_CarBase_C:HiglightAndTextWithReturn", function() end, function(selfRef, charRef, compRef, retRef)
            local a = selfRef and selfRef:get()
            if not a or not a:IsValid() then return end
            if lockedVehicleAddrs[a:GetAddress()] then
                pcall(function() retRef:set(false) end)
                pcall(function() a:EndOutline() end)
            end
        end)
    end)

    pcall(function()
        RegisterHook("/Game/AdvancedCars/PlayableVehicles/BP_AV_CarBase.BP_AV_CarBase_C:VirtualInteractSequence", function(selfRef, hitCompRef, charRef, evIdxRef)
            local a = selfRef and selfRef:get()
            if not a or not a:IsValid() then return end
            if lockedVehicleAddrs[a:GetAddress()] then
                pcall(function() evIdxRef:set(255) end)
            end
        end)
    end)

    pcall(function()
        RegisterHook("/Game/AdvancedCars/PlayableVehicles/BP_AV_CarBase.BP_AV_CarBase_C:Virtual_RPC_Interact", function(selfRef, charRef, idRef)
            local a = selfRef and selfRef:get()
            if not a or not a:IsValid() then return end
            if lockedVehicleAddrs[a:GetAddress()] then
                pcall(function() idRef:set(255) end)
            end
        end)
    end)
end

local function spawnPropSpec(world, baseX, baseY, fallbackZ, spec, preTracedGz, override)
    local wx = (override and override.x) or (baseX + spec.dx)
    local wy = (override and override.y) or (baseY + spec.dy)
    local sc = spec.scale or 1.0
    local scX = (override and override.scaleX) or sc
    local yaw = (override and override.yaw) or (spec.yaw or 0.0)
    local pitch = (override and override.pitch) or (spec.pitch or 0.0)
    local roll = (override and override.roll) or (spec.roll or 0.0)

    if spec.bpClass then
        local bpCls = loadClassBlocking(spec.bpClass)
        if not bpCls then return nil end

        local gz = preTracedGz
        if gz == nil then
            local gr = traceGround(world, wx, wy)
            gz = (gr and gr.Z or fallbackZ)
        end
        local spawnZ = (override and override.z) or (gz + (spec.dz or 0.0) + (spec.bpLiftZ or 12.0))
        local spawnLoc = { X = wx, Y = wy, Z = spawnZ }
        local spawnRot = { Pitch = pitch, Yaw = yaw, Roll = roll }

        local actor = nil
        pcall(function()
            local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
            local kml = StaticFindObject("/Script/Engine.KismetMathLibrary") or StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
            if gs and gs:IsValid() and kml and kml:IsValid() then
                local xform = kml:MakeTransform(spawnLoc, spawnRot, { X = scX, Y = sc, Z = sc })
                local def = gs:BeginDeferredActorSpawnFromClass(world, bpCls, xform, 1, CreateInvalidObject(), 0)
                if def and def:IsValid() then
                    pcall(function() def["Preview?"] = false end)
                    pcall(function()
                        if def.RamaSave and def.RamaSave:IsValid() then
                            def.RamaSave.RamaSave_ShouldSaveActor = false
                        end
                    end)
                    actor = gs:FinishSpawningActor(def, xform, 0) or def
                end
            end
        end)
        if not actor or not actor:IsValid() then
            local ok, a = pcall(function() return world:SpawnActor(bpCls, spawnLoc, spawnRot) end)
            if ok and a and a:IsValid() then actor = a end
        end
        if not actor or not actor:IsValid() then return nil end

        pcall(function()
            if actor.RamaSave and actor.RamaSave:IsValid() then
                actor.RamaSave.RamaSave_ShouldSaveActor = false
            end
        end)

        if spec.staticLocked then
            local addr = actor:GetAddress()
            if addr then lockedVehicleAddrs[addr] = true end
            ensureVehicleLockHooks()
            pcall(function() actor:SetHandbrakeInput(true) end)
            pcall(function() actor.PassengerFR = actor end)
            delayOnGameThread(850, function()
                if not actor or not actor:IsValid() then return end
                local isDead = false
                pcall(function() isDead = actor:IsActorBeingDestroyed() end)
                if isDead then return end
                pcall(function() actor:SetHandbrakeInput(true) end)
                pcall(function() actor:SetPhysics(false) end)
                pcall(function()
                    local vm = actor.VehicleMesh
                    if vm and vm:IsValid() then
                        vm:SetSimulatePhysics(false)
                    end
                end)
                pcall(function() actor:SetActorTickEnabled(false) end)
            end)
        end

        spawnedSiteActors[#spawnedSiteActors + 1] = actor
        trackSiteActor(actor)
        registerSpawnedId(actor, {
            id   = spec.id or string.format("%s_%s_%.0f_%.0f", tostring(activeBuildLocId or "site"), tostring(spec.key or "bp"), (spec.dx or 0.0) / 100.0, (spec.dy or 0.0) / 100.0),
            key  = spec.key,
            site = activeBuildLocId,
            dx_m = (spec.dx or 0.0) / 100.0,
            dy_m = (spec.dy or 0.0) / 100.0,
        })
        return actor
    end

    local meshInfo = layouts.MESH_PATHS[spec.key]
    if not meshInfo then return nil end

    local sm = loadAssetBlocking(meshInfo.path)
    local smaCls = StaticFindObject("/Script/Engine.StaticMeshActor")
    if not smaCls or not sm then return nil end

    local spawnZ
    if override and override.z then
        spawnZ = override.z
    else
        local gz = preTracedGz
        if gz == nil then
            local gr = traceGround(world, wx, wy)
            gz = (gr and gr.Z or fallbackZ)
        end
        -- Snap exact mesh bottom (CUE4Parse minZ / ExtendedBounds fallback) flush onto Landscape
        local bottomOffset = getMeshBottomOffset(sm, sc, meshInfo.minZ)
        spawnZ = (gz + (spec.dz or 0.0) - (spec.sink or 6.0)) - bottomOffset
    end

    local ok, actor = pcall(function()
        return world:SpawnActor(
            smaCls,
            { X = wx, Y = wy, Z = spawnZ },
            { Pitch = pitch, Yaw = yaw, Roll = roll }
        )
    end)
    if not ok or not actor or not actor:IsValid() then return nil end

    if not spec.noColl then
        ensureMeshCollision(sm, meshInfo.path)
    end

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
            if math.abs(scX - 1.0) > 0.001 or math.abs(sc - 1.0) > 0.005 then
                actor:SetActorScale3D({ X = scX, Y = sc, Z = sc })
            end
            if spec.noColl then
                comp:SetCollisionProfileName(FName("NoCollision"), false)
            else
                comp:SetCollisionEnabled(3) -- QueryAndPhysics
                comp:SetCollisionProfileName(FName("BlockAll"), true)
            end
            comp:SetMobility(1)
        end
    end)

    spawnedSiteActors[#spawnedSiteActors + 1] = actor
    trackSiteActor(actor)
    registerSpawnedId(actor, {
        id   = spec.id or string.format("%s_%s_%.0f_%.0f", tostring(activeBuildLocId or "site"), tostring(spec.key or "prop"), (spec.dx or 0.0) / 100.0, (spec.dy or 0.0) / 100.0),
        key  = spec.key,
        site = activeBuildLocId,
        dx_m = (spec.dx or 0.0) / 100.0,
        dy_m = (spec.dy or 0.0) / 100.0,
    })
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
    local c = activeBuildLocId and surfaceLocations and surfaceLocations[activeBuildLocId]
    registerSpawnedId(actor, {
        id   = nodeId,
        key  = "VEIN_" .. tostring(resId),
        site = activeBuildLocId or "world",
        dx_m = c and ((x - c.X) / 100.0) or 0.0,
        dy_m = c and ((y - c.Y) / 100.0) or 0.0,
    })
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
        propOverride = {},
        veinGz = {},
        phase = "trace_props",
        idx = 1,
        isHotReload = isHotReload == true,
        destroyedCount = destroyedCount or 0,
    }
end

local function atan2Safe(y, x)
    if x > 0 then
        return math.atan(y / x)
    elseif x < 0 and y >= 0 then
        return math.atan(y / x) + math.pi
    elseif x < 0 and y < 0 then
        return math.atan(y / x) - math.pi
    elseif x == 0 and y > 0 then
        return math.pi * 0.5
    elseif x == 0 and y < 0 then
        return -math.pi * 0.5
    end
    return 0.0
end

local function solveGuardrailChains(world, job)
    local chains = {}
    local chainOrder = {}
    local props = job.propsList or {}
    for i = 1, #props do
        local spec = props[i]
        if spec.chain and spec.j0x and spec.j0y and spec.j1x and spec.j1y then
            if not chains[spec.chain] then
                chains[spec.chain] = {}
                chainOrder[#chainOrder + 1] = spec.chain
            end
            local list = chains[spec.chain]
            list[#list + 1] = { idx = i, spec = spec }
        end
    end
    if #chainOrder == 0 then return end

    local H_RAIL_CM = 52.0
    local BEAM_LEN_CM = 408.0
    local degScale = 180.0 / math.pi

    for _, cName in ipairs(chainOrder) do
        local list = chains[cName]
        local nBeams = #list
        if nBeams >= 1 then
            local nJ = nBeams + 1
            local jx, jy = {}, {}
            for k = 1, nBeams do
                jx[k] = job.cx + list[k].spec.j0x
                jy[k] = job.cy + list[k].spec.j0y
            end
            jx[nJ] = job.cx + list[nBeams].spec.j1x
            jy[nJ] = job.cy + list[nBeams].spec.j1y

            -- Trace real UE5 Landscape height at every joint (+-15cm shoulder lower envelope)
            local gzMin = {}
            for k = 1, nJ do
                local km = math.max(1, k - 1)
                local kp = math.min(nJ, k + 1)
                local tx, ty = jx[kp] - jx[km], jy[kp] - jy[km]
                local tlen = math.max(1.0, math.sqrt(tx * tx + ty * ty))
                local nx, ny = -ty / tlen, tx / tlen

                local bestZ = nil
                for _, lat in ipairs({ 0.0, 15.0, -15.0 }) do
                    local gr = traceGround(world, jx[k] + nx * lat, jy[k] + ny * lat, nil, nil, job.preIgnore)
                    if gr and type(gr.Z) == "number" then
                        if bestZ == nil or gr.Z < bestZ then
                            bestZ = gr.Z
                        end
                    end
                end
                gzMin[k] = bestZ or job.cz
            end

            -- 35 passes lower-envelope smoothing clamped to [gz - 36cm, gz - 12cm]
            local zSmooth = {}
            for k = 1, nJ do zSmooth[k] = gzMin[k] - 16.0 end
            for _ = 1, 35 do
                local nxt = {}
                nxt[1] = math.max(gzMin[1] - 36.0, math.min(gzMin[1] - 12.0, zSmooth[1]))
                for k = 2, nJ - 1 do
                    local sm = 0.25 * zSmooth[k - 1] + 0.50 * zSmooth[k] + 0.25 * zSmooth[k + 1]
                    nxt[k] = math.max(gzMin[k] - 36.0, math.min(gzMin[k] - 12.0, sm))
                end
                nxt[nJ] = math.max(gzMin[nJ] - 36.0, math.min(gzMin[nJ] - 12.0, zSmooth[nJ]))
                zSmooth = nxt
            end

            -- Exact W-beam bolt curve B_k = (jx, jy, zSmooth + 52cm)
            local bz = {}
            for k = 1, nJ do bz[k] = zSmooth[k] + H_RAIL_CM end

            for k = 1, nBeams do
                local dx = jx[k + 1] - jx[k]
                local dy = jy[k + 1] - jy[k]
                local dz = bz[k + 1] - bz[k]
                local L_xy = math.sqrt(dx * dx + dy * dy)
                local L_3d = math.sqrt(dx * dx + dy * dy + dz * dz)
                local yawRad = atan2Safe(dy, dx)
                local pitchRad = atan2Safe(dz, math.max(1.0, L_xy))

                local px = jx[k] + H_RAIL_CM * math.sin(pitchRad) * math.cos(yawRad)
                local py = jy[k] + H_RAIL_CM * math.sin(pitchRad) * math.sin(yawRad)
                local pz = bz[k] - H_RAIL_CM * math.cos(pitchRad)
                local scaleX = math.max(0.92, math.min(1.12, L_3d / BEAM_LEN_CM))

                job.propOverride[list[k].idx] = {
                    x = px,
                    y = py,
                    z = pz,
                    yaw = yawRad * degScale,
                    pitch = pitchRad * degScale,
                    roll = 0.0,
                    scaleX = scaleX,
                }
            end
        end
    end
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
                if not spec.chain then
                    local gr = traceGround(world, job.cx + spec.dx, job.cy + spec.dy, nil, nil, job.preIgnore)
                    job.propGz[i] = (gr and gr.Z or job.cz)
                end
            end
            job.idx = last + 1
            if job.idx > #props then
                solveGuardrailChains(world, job)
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
                spawnPropSpec(world, job.cx, job.cy, job.cz, props[i], job.propGz[i], job.propOverride and job.propOverride[i])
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
            writeSpawnedIdsFile()
            table.remove(activeBuildJobs, 1)

            if job.locId == "quarry" then
                clearedFoliageComps = {}
                lastFoliageClearAt = 0.0
                grassMidCache = {}
                grassMidAddrSet = {}
            end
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
            delayOnGameThread(60, function() M.syncWorldMapMarkers(true) end)
        end)
    end)
    pcall(function()
        RegisterHook(clsPath .. ":ToggleOn", function()
            delayOnGameThread(60, function() M.syncWorldMapMarkers(true) end)
        end)
    end)
    print("[RanchAutomation] Hooked WorldMap Manager (" .. clsPath .. ")\n")
end

function M.syncWorldMapMarkers(force)
    if not next(worldLocationActors) then return end
    if markersHooked and markersSyncedOnce and not force then return end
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
                markersSyncedOnce = true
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
    spawnedSiteActorSet = {}
    siteActorsByLoc = {}
    veinIdsByLoc = {}
    spawnedIdRegistry = {}
    activeBuildLocId = nil
    activeBuildJobs = {}
    assetCache = {}
    addedToMgr = {}
    markersSyncedOnce = false
    clearedFoliageComps = {}
    lastFoliageClearAt = 0.0
    grassMidCache = {}
    grassMidAddrSet = {}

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
        for addr in pairs(removedSet) do
            spawnedSiteActorSet[addr] = nil
        end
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
    if locId == "quarry" then
        clearedFoliageComps = {}
        lastFoliageClearAt = 0.0
        grassMidCache = {}
        grassMidAddrSet = {}
    end
    for fn, entry in pairs(spawnedIdRegistry) do
        if entry.site == locId then
            spawnedIdRegistry[fn] = nil
        end
    end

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

local function safeNum(v)
    if type(v) == "number" then return v end
    if v == nil then return nil end
    local ok, n = pcall(tonumber, v)
    if ok and type(n) == "number" then return n end
    return nil
end

local function safeVec3(v)
    if not v then return nil, nil, nil end
    local ok, x, y, z = pcall(function()
        return safeNum(v.X), safeNum(v.Y), safeNum(v.Z)
    end)
    if not ok then return nil, nil, nil end
    return x, y, z
end

local function forEachArray(arr, fn)
    if not arr then return end
    local ok = pcall(function()
        arr:ForEach(function(_, elem)
            local obj = nil
            local okG, v = pcall(function() return elem:get() end)
            if okG then obj = v else obj = elem end
            if obj ~= nil then fn(obj) end
        end)
    end)
    if not ok then
        pcall(function()
            for i = 1, #arr do
                if arr[i] ~= nil then fn(arr[i]) end
            end
        end)
    end
end

local QUARRY_VEG_MESH_TOKENS = {
    "dryground", "grassground", "shrub", "grass_set",
    "scatter", "flatleaf", "clovers", "grounddebris"
}

local function isQuarryVegMesh(smName)
    local low = string.lower(smName or "")
    for _, tok in ipairs(QUARRY_VEG_MESH_TOKENS) do
        if string.find(low, tok, 1, true) then
            return true
        end
    end
    return false
end

local function getOrCreateMaskedGrassMid(world, origMat, maskMat, maskTex, cx, cy)
    if not (origMat and origMat:IsValid() and maskMat and maskTex) then return nil end
    local origFull = ""
    pcall(function() origFull = origMat:GetFullName() end)
    if origFull == "" then return nil end

    local cached = grassMidCache[origFull]
    if cached and cached:IsValid() then return cached end

    local kml = StaticFindObject("/Script/Engine.Default__KismetMaterialLibrary")
    if not kml then return nil end

    local okM, mid = pcall(function()
        return kml:CreateDynamicMaterialInstance(world, maskMat, FName("None"), 0)
    end)
    if not okM or not mid or not mid:IsValid() then
        okM, mid = pcall(function()
            return kml:CreateDynamicMaterialInstance(world, maskMat, FName("None"))
        end)
    end
    if not okM or not mid or not mid:IsValid() then return nil end

    -- Copy primary diffuse + alpha cutout texture from vanilla vegetation MI
    local diffTex = nil
    pcall(function()
        forEachArray(origMat.TextureParameterValues, function(tp)
            local pn = ""
            pcall(function() pn = string.lower((tp.ParameterInfo.Name:ToString() or "")):gsub("^%s*(.-)%s*$", "%1") end)
            if pn == "bco" or pn == "albedo" or pn == "basecolor" or pn == "basecolortex" then
                pcall(function()
                    if tp.ParameterValue and tp.ParameterValue:IsValid() then
                        diffTex = tp.ParameterValue
                    end
                end)
            end
        end)
    end)
    if diffTex and diffTex:IsValid() then
        pcall(function() mid:SetTextureParameterValue(FName("BaseColorTex"), diffTex) end)
    end
    pcall(function() mid:SetTextureParameterValue(FName("RoadMaskTex"), maskTex) end)

    -- Copy tint & brightness safely (skip M_Foliage's dark BaseColorTint)
    local tintR, tintG, tintB = 1.0, 1.0, 1.0
    pcall(function()
        forEachArray(origMat.VectorParameterValues, function(vp)
            local pn = ""
            pcall(function() pn = string.lower((vp.ParameterInfo.Name:ToString() or "")):gsub("^%s*(.-)%s*$", "%1") end)
            if pn == "colortint" or pn == "albedo color tint (base)" then
                pcall(function()
                    local c = vp.ParameterValue
                    tintR = safeNum(c.R) or 1.0
                    tintG = safeNum(c.G) or 1.0
                    tintB = safeNum(c.B) or 1.0
                end)
            end
        end)
    end)
    pcall(function()
        mid:SetVectorParameterValue(FName("TintColor"), { R = tintR, G = tintG, B = tintB, A = 1.0 })
    end)

    local bright = 1.0
    pcall(function()
        forEachArray(origMat.ScalarParameterValues, function(sp)
            local pn = ""
            pcall(function() pn = string.lower((sp.ParameterInfo.Name:ToString() or "")):gsub("^%s*(.-)%s*$", "%1") end)
            if pn == "colorbrightness" then
                bright = safeNum(sp.ParameterValue) or 1.0
            end
        end)
    end)
    pcall(function() mid:SetScalarParameterValue(FName("Brightness"), bright) end)

    -- World-XY cutout window: [-100m..+200m] x [-90m..+370m] relative to Quarry center
    pcall(function()
        mid:SetVectorParameterValue(FName("QuarryOriginXY"), { R = cx - 10000.0, G = cy - 9000.0, B = 0.0, A = 0.0 })
        mid:SetVectorParameterValue(FName("QuarrySizeXY"), { R = 30000.0, G = 46000.0, B = 1.0, A = 1.0 })
    end)

    grassMidCache[origFull] = mid
    pcall(function()
        local addr = mid:GetAddress()
        if addr then grassMidAddrSet[addr] = true end
    end)
    return mid
end

local function maskQuarryRoadGrass(world, pLoc)
    if builtSites.quarry ~= true then return end
    local qSite = layouts and layouts.quarry
    local qPos = state.data.locations and state.data.locations.quarry
    local cx = safeNum(qPos and qPos.X) or safeNum(qSite and qSite.center and qSite.center.X)
    local cy = safeNum(qPos and qPos.Y) or safeNum(qSite and qSite.center and qSite.center.Y)
    local px, py = safeVec3(pLoc)
    if not (cx and cy and px and py) then return end

    local dxP, dyP = px - cx, py - cy
    if (dxP * dxP + dyP * dyP) > (52000.0 * 52000.0) then return end

    local now = os.clock()
    if (now - lastFoliageClearAt) < 2.0 then return end
    lastFoliageClearAt = now

    local maskMat = loadAssetBlocking("/Game/Mods/RanchAutomation/M_QuarryGrassMasked.M_QuarryGrassMasked")
    local maskTex = loadAssetBlocking("/Game/Mods/RanchAutomation/T_QuarryRoadMask.T_QuarryRoadMask")
    if not (maskMat and maskMat:IsValid() and maskTex and maskTex:IsValid()) then return end

    local t0 = os.clock()
    local proxies = FindAllOf("LandscapeProxy")
    if not proxies then return end

    local totalComps = 0
    local maskedComps = 0
    for pi = 1, #proxies do
        local pxActor = proxies[pi]
        if pxActor and pxActor:IsValid() and not isCDO(pxActor) then
            pcall(function()
                forEachArray(pxActor.FoliageComponents, function(fc)
                    if fc and fc:IsValid() then
                        totalComps = totalComps + 1
                        local skipFast = false
                        pcall(function()
                            local m0 = fc:GetMaterial(0)
                            if m0 and m0:IsValid() then
                                local m0A = m0:GetAddress()
                                if m0A and grassMidAddrSet[m0A] then
                                    skipFast = true
                                end
                            end
                        end)
                        if not skipFast then
                            local smN = ""
                            pcall(function()
                                local sm = fc.StaticMesh
                                if sm and sm:IsValid() then smN = sm:GetFName():ToString() end
                            end)
                            if isQuarryVegMesh(smN) then
                                local numM = 1
                                pcall(function() numM = fc:GetNumMaterials() or 1 end)
                                local didSwap = false
                                for mi = 0, math.max(0, numM - 1) do
                                    local origMat = nil
                                    pcall(function() origMat = fc:GetMaterial(mi) end)
                                    if origMat and origMat:IsValid() then
                                        local mA = nil
                                        pcall(function() mA = origMat:GetAddress() end)
                                        if not (mA and grassMidAddrSet[mA]) then
                                            local mid = getOrCreateMaskedGrassMid(world, origMat, maskMat, maskTex, cx, cy)
                                            if mid then
                                                pcall(function() fc:SetMaterial(mi, mid) end)
                                                didSwap = true
                                            end
                                        end
                                    end
                                end
                                if didSwap then
                                    maskedComps = maskedComps + 1
                                end
                            end
                        end
                    end
                end)
            end)
        end
    end

    if maskedComps > 0 then
        local dtMs = (os.clock() - t0) * 1000.0
        print(string.format("[RanchAutomation] Masked %d/%d Landscape grass components (0-lag GPU mask, %.2fms)\n",
            maskedComps, totalComps, dtMs))
    end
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

    local ef = io.open(EVAL_LUA_FILE, "r")
    if ef then
        ef:close()
        local outLines = {}
        _G.RA_DEV = {
            world = world,
            pawn = pawn,
            layouts = layouts,
            state = state,
            locations = M,
            log = function(s) outLines[#outLines + 1] = tostring(s) end,
        }
        local okE, resE = pcall(dofile, EVAL_LUA_FILE)
        _G.RA_DEV = nil
        pcall(os.remove, EVAL_LUA_FILE)
        if not okE then
            outLines[#outLines + 1] = "ERROR: " .. tostring(resE)
        elseif resE ~= nil then
            outLines[#outLines + 1] = "RETURN: " .. tostring(resE)
        end
        local of = io.open(EVAL_OUT_FILE, "w")
        if of then
            of:write(table.concat(outLines, "\n") .. "\n")
            of:close()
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

    maskQuarryRoadGrass(world, pLoc)
end

function M.resetWorld()
    spawnedForWorldAddr = nil
    markersSyncedOnce = false
    builtSites = {}
    veinActors = {}
    interactRegistry = {}
    spawnedSiteActors = {}
    spawnedSiteActorSet = {}
    siteActorsByLoc = {}
    veinIdsByLoc = {}
    spawnedIdRegistry = {}
    activeBuildLocId = nil
    activeBuildJobs = {}
    assetCache = {}
    lockedVehicleAddrs = {}
    worldLocationActors = {}
    addedToMgr = {}
    clearedFoliageComps = {}
    lastFoliageClearAt = 0.0
    grassMidCache = {}
    grassMidAddrSet = {}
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
