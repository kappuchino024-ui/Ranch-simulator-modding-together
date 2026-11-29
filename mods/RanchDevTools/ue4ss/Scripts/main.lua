-- RanchDevTools v1.3 for Ranch Simulator (UE 5.7.4 / UE4SS v4.0+)
-- Native UMG + UE4SS Lua modding/testing toolkit.
-- All cheat toggles default to OFF on startup.

local config = require("config")
local catalog = require("catalog")
local ui = require("ui")
local tickets = require("tickets")

local function getScriptDir()
    local info = debug.getinfo(1, "S")
    local src = info and info.source or ""
    if src:sub(1, 1) == "@" then src = src:sub(2) end
    return src:match("^(.*[/\\])") or ""
end

local SCRIPT_DIR = getScriptDir()
local WAYPOINTS_FILE = SCRIPT_DIR .. "waypoints_save.json"
local INSPECTOR_LOG  = SCRIPT_DIR .. "inspector_log.txt"
local AUTO_DIR          = SCRIPT_DIR .. "..\\..\\RanchAutomation\\Scripts\\"
local AUTO_SCANS_FILE   = AUTO_DIR .. "ranch_automation_site_scans.json"
local AUTO_CATALOG_FILE = AUTO_DIR .. "ranch_automation_prop_catalog.json"
local AUTO_STATE_FILE   = AUTO_DIR .. "ranch_automation_state.json"
local AUTO_RELOAD_FLAG  = AUTO_DIR .. "ranch_automation_reload.flag"
local AUTO_SPAWN_FLAG   = AUTO_DIR .. "ranch_automation_spawn.flag"
local AGENT_AUTOLOAD_FLAG = SCRIPT_DIR .. "agent_autoload.flag"
local AGENT_SESSION_FLAG  = SCRIPT_DIR .. "agent_test_session.flag"
local AGENT_STATUS_FILE   = SCRIPT_DIR .. "agent_status.txt"
local AGENT_MENU_DUMP     = SCRIPT_DIR .. "agent_menu_dump.txt"
local agentMenuEnteredAt  = nil
local agentLoadStage      = 0
local agentStageAt        = 0.0
local agentLastCheckAt    = 0.0
local agentSessionAppliedWorld = nil
local agentCamActor       = nil

tickets.init(SCRIPT_DIR, AUTO_DIR)

local function log(msg)
    print("[RanchDevTools] " .. tostring(msg) .. "\n")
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

-- Runtime state (all cheats OFF by default)
local state = {
    freeBuild      = config.DefaultFreeBuild,
    autoBuild      = config.DefaultAutoInstantBuild,
    eraserMode     = config.DefaultEraserMode,
    eraseBuildings = config.AllowEraseBuildings,
    eraseItems     = config.AllowEraseItems,
    eraseVehicles  = config.AllowEraseVehicles,
    eraseAnimals   = config.AllowEraseAnimals,
    flyMode        = config.DefaultFlyMode,
    godMode        = config.DefaultGodMode,
    infAmmo        = config.DefaultInfiniteAmmo,
    hudInspector   = config.DefaultHudInspector,
    invisible      = config.DefaultInvisible,
    hideHud        = config.DefaultHideHud,
    speedMult      = 1.0,
    timeScale      = 1.0,
}

local pending = {
    toggleMenu    = false,
    escClose      = false,
    restoreInput  = false,
    erase         = false,
    undo          = false,
    buildAim      = false,
    toggleFly     = false,
    inspect       = false,
    toggleHideHud = false,
    ticketPickObj = false,
    ticketAddPt   = false,
    ticketOpenTab = false,
    ticketRadUp   = false,
    ticketRadDown = false,
}

local UNDO_MAX = 25
local undoStack = {}
local hudFlashText = ""
local hudFlashUntil = 0.0

local lastKeyAt = {}
local tickInFlight = false
local autoBuildHooked = false
local pendingAutoBuilds = {} -- { { actor = a, runAt = t }, ... }
local autoBuildQueuedAddrs = {}
local origWalkSpeed = nil
local origMaxAccel = nil
local origFlySpeed = nil
local origGravityScale = nil
local lastFlyTickAt = nil
local lastHudCheck = 0
local lastAmmoCheck = 0
local lastVisCheck = 0
local lastHideHudCheck = 0
local lastOverlayHadPins = false
local hiddenAttachedActors = {}
local hiddenHudWidgets = {}
local customWaypoints = { [1] = nil, [2] = nil }

-- Load saved custom waypoints if present
local function loadWaypointsFromDisk()
    local f = io.open(WAYPOINTS_FILE, "r")
    if not f then return end
    local content = f:read("*a")
    f:close()
    if not content then return end
    for idxStr, xs, ys, zs in string.gmatch(content, '"wp(%d)"%s*:%s*{%s*"x"%s*:%s*([%-%.%d]+)%s*,%s*"y"%s*:%s*([%-%.%d]+)%s*,%s*"z"%s*:%s*([%-%.%d]+)%s*}') do
        local idx = tonumber(idxStr)
        if idx == 1 or idx == 2 then
            customWaypoints[idx] = { X = tonumber(xs), Y = tonumber(ys), Z = tonumber(zs) }
        end
    end
end

local function saveWaypointsToDisk()
    local parts = {}
    for _, idx in ipairs({ 1, 2 }) do
        local wp = customWaypoints[idx]
        if wp then
            parts[#parts + 1] = string.format('  "wp%d": { "x": %.2f, "y": %.2f, "z": %.2f }', idx, wp.X, wp.Y, wp.Z)
        end
    end
    local f = io.open(WAYPOINTS_FILE, "w")
    if f then
        f:write("{\n" .. table.concat(parts, ",\n") .. "\n}\n")
        f:close()
    end
end

loadWaypointsFromDisk()

-- ============================================================================
-- ENGINE HELPERS (always called on Game Thread)
-- ============================================================================
local function isCDO(obj)
    if not obj or not obj:IsValid() then return true end
    local ok, fn = pcall(function() return obj:GetFullName() end)
    if not ok or not fn then return true end
    return string.find(fn, "Default__", 1, true) ~= nil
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

local function isMainCharacter(pawn)
    if not pawn or not pawn:IsValid() then return false end
    local ok, cls = pcall(function() return pawn:GetClass() end)
    if not ok or not cls or not cls:IsValid() then return false end
    local fn = cls:GetFullName() or ""
    return string.find(fn, "MainCharacter", 1, true) ~= nil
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

local function shortClassName(actor)
    if not actor or not actor:IsValid() then return "?" end
    local ok, cls = pcall(function() return actor:GetClass() end)
    if ok and cls and cls:IsValid() then
        local fn = cls:GetFName():ToString()
        return fn
    end
    return "?"
end

local function notify(msg)
    ui.setToast(msg)
    log(msg)
end

local function setHudFlash(text, durationSec)
    hudFlashText = text or ""
    hudFlashUntil = os.clock() + (durationSec or 3.0)
end

-- ============================================================================
-- LINE TRACE UNDER CROSSHAIR (UE 5.7 FHitResult -> owning AActor)
-- ============================================================================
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

    -- In UE 5.7 HitObjectHandle.ReferenceObject often returns UPrimitiveComponent
    local okOwn, owner = pcall(function() return obj:GetOwner() end)
    if okOwn and owner and owner:IsValid() then
        return owner
    end

    -- Fallback: walk GetOuter() chain up to 6 levels to find owning AActor
    local cur = obj
    for _ = 1, 6 do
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

local function traceUnderCrosshair(maxDist, traceComplex)
    local pc, pawn, world = getPlayerContext()
    if not pc or not world then return nil end
    local okC, camMgr = pcall(function() return pc.PlayerCameraManager end)
    if not okC or not camMgr or not camMgr:IsValid() then return nil end

    local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local kml = StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
    if not ksl or not ksl:IsValid() or not kml or not kml:IsValid() then return nil end

    local startLoc = camMgr:GetCameraLocation()
    local camRot = camMgr:GetCameraRotation()
    local fwd = kml:GetForwardVector(camRot)
    local endLoc = {
        X = startLoc.X + fwd.X * maxDist,
        Y = startLoc.Y + fwd.Y * maxDist,
        Z = startLoc.Z + fwd.Z * maxDist,
    }

    local ignoreList = {}
    if pawn and pawn:IsValid() then
        ignoreList[1] = pawn
    end

    local useComplex = (traceComplex == true)
    local hitRes = {}
    local zeroCol = { R = 0, G = 0, B = 0, A = 0 }
    local function doTrace(complex)
        hitRes = {}
        return pcall(function()
            return ksl:LineTraceSingle(
                world,
                startLoc,
                endLoc,
                0,      -- ETraceTypeQuery::TraceTypeQuery1 (Visibility)
                complex,
                ignoreList,
                0,      -- EDrawDebugTrace::None
                hitRes,
                true,
                zeroCol,
                zeroCol,
                0.0
            )
        end)
    end

    local okTrace, wasHit = doTrace(useComplex)
    if useComplex and (not okTrace or not wasHit) then
        okTrace, wasHit = doTrace(false)
    end

    if not okTrace or not wasHit then return nil end

    local rawObj = nil
    pcall(function()
        if hitRes.HitObjectHandle and hitRes.HitObjectHandle.ReferenceObject then
            local o = hitRes.HitObjectHandle.ReferenceObject:Get()
            if o and o:IsValid() then rawObj = o end
        end
    end)
    if not rawObj then
        pcall(function()
            if hitRes.Component then
                local comp = hitRes.Component:Get()
                if comp and comp:IsValid() then rawObj = comp end
            end
        end)
    end

    local hitActor = resolveHitActor(rawObj)

    local impact = hitRes.ImpactPoint or hitRes.Location or endLoc
    local dx = impact.X - startLoc.X
    local dy = impact.Y - startLoc.Y
    local dz = impact.Z - startLoc.Z
    local distCm = math.sqrt(dx * dx + dy * dy + dz * dz)

    return {
        actor    = hitActor,
        rawObj   = rawObj,
        location = impact,
        distCm   = distCm,
        distM    = distCm / 100.0,
    }
end

-- ============================================================================
-- 1. BUILDING SYSTEM
-- ============================================================================
local function applyFreeBuildToPawn(pawn)
    if not isMainCharacter(pawn) then return end
    pcall(function()
        local bcomp = pawn.PlayerBuildingComponent
        if bcomp and bcomp:IsValid() then
            bcomp.DeductBuildingCost = (not state.freeBuild)
        end
    end)
end

local function toggleFreeBuild()
    state.freeBuild = not state.freeBuild
    local _, pawn = getPlayerContext()
    applyFreeBuildToPawn(pawn)
    notify("Бесплатная стройка: " .. (state.freeBuild and "ВКЛ" or "ВЫКЛ"))
end

local function toggleAutoBuild()
    state.autoBuild = not state.autoBuild
    notify("Авто-достройка чертежей: " .. (state.autoBuild and "ВКЛ" or "ВЫКЛ"))
end

local function isPrebuildActor(actor)
    if not actor or not actor:IsValid() or isCDO(actor) then return false end
    local clsName = string.lower(shortClassName(actor))
    return string.find(clsName, "prebuild", 1, true) ~= nil
end

local function isPreviewBuildPart(actor, pawn)
    if not actor or not actor:IsValid() then return true end
    local okPrev, prevFlag = pcall(function() return actor.Preview end)
    if okPrev and prevFlag == true then return true end
    if pawn and pawn:IsValid() then
        local isPreviewObj = false
        pcall(function()
            local bcomp = pawn.PlayerBuildingComponent
            if bcomp and bcomp:IsValid() then
                local pActor = bcomp.PreviewActor
                if pActor and pActor:IsValid() and pActor:GetAddress() == actor:GetAddress() then
                    isPreviewObj = true
                end
            end
        end)
        if isPreviewObj then return true end
    end
    return false
end

local function instantBuildCrosshair()
    local _, pawn = getPlayerContext()
    local hit = traceUnderCrosshair(config.BuildTraceDist)
    if not hit or not hit.actor then
        notify("Нет цели под прицелом.")
        return
    end
    local a = hit.actor
    if isPreviewBuildPart(a, pawn) then
        notify("Сначала размести чертёж в мире, потом достраивай!")
        return
    end
    if not isPrebuildActor(a) then
        notify("Объект под прицелом не является чертежом (" .. shortClassName(a) .. ")")
        return
    end
    local ok = pcall(function() a:Build() end)
    if ok then
        notify("Достроен объект: " .. shortClassName(a))
    else
        notify("Не удалось достроить: " .. shortClassName(a))
    end
end

local function instantBuildAll()
    local _, pawn = getPlayerContext()
    if not pawn then return end
    local pLoc = pawn:K2_GetActorLocation()
    local all = FindAllOf("BP_MasterPrebuildPart_C")
    if not all then
        notify("Чертежей поблизости не найдено.")
        return
    end
    local count = 0
    for i = 1, #all do
        local a = all[i]
        if a and a:IsValid() and not isCDO(a) and not isPreviewBuildPart(a, pawn) then
            local okDest, dest = pcall(function() return a:IsActorBeingDestroyed() end)
            if not (okDest and dest) then
                local okL, loc = pcall(function() return a:K2_GetActorLocation() end)
                if okL and loc then
                    local dx, dy, dz = loc.X - pLoc.X, loc.Y - pLoc.Y, loc.Z - pLoc.Z
                    local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
                    if dist <= config.BuildAllRadius then
                        if pcall(function() a:Build() end) then
                            count = count + 1
                        end
                    end
                end
            end
        end
    end
    notify(string.format("Достроено чертежей в радиусе 50 м: %d", count))
end

local function tryRegisterAutoBuildHook()
    if autoBuildHooked then return end
    local cls = StaticFindObject("/Game/PlayerBuildingSystemV2/Blueprints/BuildParts/BP_MasterBuildPart.BP_MasterBuildPart_C")
    if not cls or not cls:IsValid() then return end
    local ok = pcall(function()
        RegisterHook("/Game/PlayerBuildingSystemV2/Blueprints/BuildParts/BP_MasterBuildPart.BP_MasterBuildPart_C:MulticastBuildPartPlaced", function(ctx)
            if not state.autoBuild then return end
            local selfActor = ctx and ctx:get()
            if not selfActor or not selfActor:IsValid() or isCDO(selfActor) then return end
            if not isPrebuildActor(selfActor) then return end
            local _, pawn = getPlayerContext()
            if isPreviewBuildPart(selfActor, pawn) then return end
            local addr = selfActor:GetAddress()
            if addr and not autoBuildQueuedAddrs[addr] then
                autoBuildQueuedAddrs[addr] = true
                pendingAutoBuilds[#pendingAutoBuilds + 1] = { actor = selfActor, addr = addr, runAt = os.clock() + 0.25 }
            end
        end)
    end)
    if ok then
        autoBuildHooked = true
        log("Hooked BP_MasterBuildPart_C:MulticastBuildPartPlaced for AutoInstantBuild")
    end
end

-- ============================================================================
-- 2. ERASER SYSTEM (F2) WITH HARD WORLD PROTECTION
-- ============================================================================
local function classifyAndCheckErase(actor)
    if not actor or not actor:IsValid() or isCDO(actor) then
        return false, "недействителен"
    end
    local okDest, beingDestroyed = pcall(function() return actor:IsActorBeingDestroyed() end)
    if not okDest or beingDestroyed then
        return false, "недействителен"
    end
    local clsName = shortClassName(actor)
    local fullName = ""
    pcall(function() fullName = actor:GetFullName() or "" end)
    local combinedLower = string.lower(clsName .. " " .. fullName)

    -- 1. Hard world blacklist
    for i = 1, #config.WorldBlacklist do
        local kw = string.lower(config.WorldBlacklist[i])
        if string.find(combinedLower, kw, 1, true) then
            return false, "ЗАЩИЩЕНО (мир)"
        end
    end

    -- 2. Category classification
    if string.find(combinedLower, "prebuild", 1, true)
       or string.find(combinedLower, "buildpart", 1, true)
       or string.find(combinedLower, "fence", 1, true)
       or string.find(combinedLower, "wall", 1, true)
       or string.find(combinedLower, "floor", 1, true)
       or string.find(combinedLower, "roof", 1, true)
       or string.find(combinedLower, "barn", 1, true)
       or string.find(combinedLower, "coop", 1, true)
       or string.find(combinedLower, "gate", 1, true)
       or string.find(combinedLower, "door", 1, true) then
        if state.eraseBuildings then return true, "постройка" end
        return false, "постройки выкл."
    end

    if string.find(combinedLower, "vehicle", 1, true)
       or string.find(combinedLower, "bp_av_", 1, true)
       or string.find(combinedLower, "trailer", 1, true) then
        if state.eraseVehicles then return true, "транспорт" end
        return false, "транспорт выкл."
    end

    if string.find(combinedLower, "animal", 1, true)
       or string.find(combinedLower, "chicken", 1, true)
       or string.find(combinedLower, "cow", 1, true)
       or string.find(combinedLower, "bull", 1, true)
       or string.find(combinedLower, "pig", 1, true)
       or string.find(combinedLower, "sheep", 1, true)
       or string.find(combinedLower, "goat", 1, true)
       or string.find(combinedLower, "horse", 1, true)
       or string.find(combinedLower, "bear", 1, true)
       or string.find(combinedLower, "wolf", 1, true)
       or string.find(combinedLower, "deer", 1, true)
       or string.find(combinedLower, "goose", 1, true) then
        if state.eraseAnimals then return true, "животное" end
        return false, "животные выкл."
    end

    if state.eraseItems then
        return true, "предмет"
    end
    return false, "предметы выкл."
end

local function extractClassPath(actor)
    if not actor or not actor:IsValid() then return nil, nil end
    local ok, cls = pcall(function() return actor:GetClass() end)
    if not ok or not cls or not cls:IsValid() then return nil, nil end
    local full = ""
    pcall(function() full = cls:GetFullName() or "" end)
    local path = string.match(full, "^%S+%s+(.+)$")
    return (path or full), cls
end

local function captureActorSnapshot(actor, categoryLabel)
    if not actor or not actor:IsValid() then return nil end
    local classPath, cls = extractClassPath(actor)
    if not classPath and not cls then return nil end
    local cname = shortClassName(actor)

    local loc = { X = 0, Y = 0, Z = 0 }
    local rot = { Pitch = 0, Yaw = 0, Roll = 0 }
    local scale = { X = 1, Y = 1, Z = 1 }
    pcall(function()
        local l = actor:K2_GetActorLocation()
        if l then loc = { X = l.X, Y = l.Y, Z = l.Z } end
    end)
    pcall(function()
        local r = actor:K2_GetActorRotation()
        if r then rot = { Pitch = r.Pitch, Yaw = r.Yaw, Roll = r.Roll } end
    end)
    pcall(function()
        local s = actor:GetActorScale3D()
        if s then scale = { X = s.X, Y = s.Y, Z = s.Z } end
    end)

    local fuel = nil
    pcall(function()
        if actor.Fuel ~= nil and type(actor.Fuel) == "number" then
            fuel = actor.Fuel
        end
    end)

    return {
        className = cname,
        classPath = classPath,
        cls = cls,
        category = categoryLabel or "объект",
        loc = loc,
        rot = rot,
        scale = scale,
        fuel = fuel,
    }
end

local function pushUndoSnapshot(snap)
    if not snap then return end
    undoStack[#undoStack + 1] = snap
    while #undoStack > UNDO_MAX do
        table.remove(undoStack, 1)
    end
end

local function destroyActorSafe(pawn, actor)
    local clsLower = string.lower(shortClassName(actor))
    if (string.find(clsLower, "buildpart", 1, true) or string.find(clsLower, "prebuild", 1, true)) and isMainCharacter(pawn) then
        local okDel = pcall(function()
            local bcomp = pawn.PlayerBuildingComponent
            if bcomp and bcomp:IsValid() then
                bcomp:ServerDeleteActor(actor, true)
            end
        end)
        if okDel and actor:IsActorBeingDestroyed() then
            return true
        end
    end
    return pcall(function() actor:K2_DestroyActor() end)
end

local function eraseTarget(bypassToggle)
    if not bypassToggle and not state.eraserMode then
        notify("Режим ластика выключен! Включи его во вкладке «2. Ластик» (F1).")
        return
    end
    local _, pawn = getPlayerContext()
    local hit = traceUnderCrosshair(config.EraserTraceDist)
    if not hit or not hit.actor then
        notify("Ластик: под прицелом ничего нет.")
        return
    end
    local allowed, reason = classifyAndCheckErase(hit.actor)
    local cname = shortClassName(hit.actor)
    if not allowed then
        notify(string.format("Удаление запрещено (%s): %s", reason, cname))
        return
    end
    local snap = captureActorSnapshot(hit.actor, reason)
    if destroyActorSafe(pawn, hit.actor) then
        if snap then pushUndoSnapshot(snap) end
        local msg = string.format("Удалено (%s): %s  [Ctrl+Z откат: %d]", reason, cname, #undoStack)
        notify(msg)
        setHudFlash(msg, 3.0)
    else
        notify("Не удалось удалить: " .. cname)
    end
end

local function undoLastErase()
    if #undoStack == 0 then
        local msg = "Откат невозможен: история удалений пуста."
        notify(msg)
        setHudFlash(msg, 2.5)
        return
    end
    local _, _, world = getPlayerContext()
    if not world then
        notify("Игровой мир не найден.")
        return
    end
    local snap = table.remove(undoStack)
    local cls = (snap.cls and snap.cls:IsValid()) and snap.cls or nil
    if not cls and snap.classPath then
        cls = loadClassBlocking(snap.classPath)
    end
    if not cls or not cls:IsValid() then
        local msg = string.format("Не удалось загрузить класс для отката: %s", snap.className)
        notify(msg)
        setHudFlash(msg, 3.0)
        return
    end
    local okS, spawned = pcall(function() return world:SpawnActor(cls, snap.loc, snap.rot) end)
    if okS and spawned and spawned:IsValid() then
        pcall(function() spawned:SetActorScale3D(snap.scale) end)
        if snap.fuel ~= nil then
            pcall(function() spawned.Fuel = snap.fuel end)
        end
        local msg = string.format("Восстановлено (Ctrl+Z): %s  [осталось: %d]", snap.className, #undoStack)
        notify(msg)
        setHudFlash(msg, 3.0)
    else
        local msg = string.format("Ошибка спавна при откате: %s", snap.className)
        notify(msg)
        setHudFlash(msg, 3.0)
    end
end

local function cleanupLooseItems()
    local _, pawn = getPlayerContext()
    if not pawn then return end
    local pLoc = pawn:K2_GetActorLocation()
    local classes = { "BP_Log_C", "BP_WoodPlank_C", "BP_WoodPlankFullPack_C", "BP_ChickenMeat_C", "BP_Egg_C" }
    local removed = 0
    for _, cname in ipairs(classes) do
        local list = FindAllOf(cname)
        if list then
            for i = 1, #list do
                local a = list[i]
                if a and a:IsValid() and not isCDO(a) and not a:IsActorBeingDestroyed() then
                    local okL, loc = pcall(function() return a:K2_GetActorLocation() end)
                    if okL and loc then
                        local dx, dy, dz = loc.X - pLoc.X, loc.Y - pLoc.Y, loc.Z - pLoc.Z
                        if math.sqrt(dx * dx + dy * dy + dz * dz) <= config.CleanupRadius then
                            if pcall(function() a:K2_DestroyActor() end) then
                                removed = removed + 1
                            end
                        end
                    end
                end
            end
        end
    end
    notify(string.format("Очищено брёвен/мусора вокруг (15 м): %d", removed))
end

-- ============================================================================
-- 3. SPAWNER SYSTEM
-- ============================================================================
local function forceActivateAnimal(animal)
    if not animal or not animal:IsValid() then return end
    pcall(function() animal:SetActorHiddenInGame(false) end)
    pcall(function() animal.Active = true end)
    pcall(function() animal["Saved?"] = false end)
    pcall(function() animal:SetReplicates(true) end)
    pcall(function() animal:SetReplicateMovement(true) end)
    pcall(function() animal:SpawnDefaultController() end)
    pcall(function()
        local am = animal.ABP_Comp_Animal_ActivationManager
        if am and am:IsValid() then
            pcall(function() am.Active = false end)
            pcall(function() am.ActiveStatus = true end)
            pcall(function() am:fnSetAnimalStatus(true) end)
            pcall(function() am:fnEnableComponents() end)
        end
    end)
end

local function traceQuickGroundZ(world, x, y)
    local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    if not ksl or not ksl:IsValid() or not world or not world:IsValid() then return nil end
    local hitRes = {}
    local zeroCol = { R = 0, G = 0, B = 0, A = 0 }
    local ok, hit = pcall(function()
        return ksl:LineTraceSingle(world, { X = x, Y = y, Z = 60000.0 }, { X = x, Y = y, Z = -120000.0 }, 0, false, {}, 0, hitRes, true, zeroCol, zeroCol, 0.0)
    end)
    if not ok or not hit then return nil end
    local impact = hitRes.ImpactPoint or hitRes.Location
    return impact and impact.Z or nil
end

local function spawnItem(item, qty)
    local pc, pawn, world = getPlayerContext()
    if not pc or not world then return end
    local camMgr = pc.PlayerCameraManager
    local baseLoc = pawn and pawn:K2_GetActorLocation() or camMgr:GetCameraLocation()
    local yaw = camMgr and camMgr:GetCameraRotation().Yaw or 0.0
    local rad = math.rad(yaw)
    local fx, fy = math.cos(rad), math.sin(rad)
    local rx, ry = -fy, fx

    local cls = loadClassBlocking(item.classPath)
    if not cls or not cls:IsValid() then
        notify("Не удалось загрузить класс: " .. item.name)
        return
    end

    local isAnimal = (item.isAnimal == true) or (string.find(string.lower(item.classPath or ""), "/animals/", 1, true) ~= nil)
    local gs = isAnimal and StaticFindObject("/Script/Engine.Default__GameplayStatics") or nil
    local kml = isAnimal and StaticFindObject("/Script/Engine.Default__KismetMathLibrary") or nil

    local dist = item.dist or 250.0
    local step = isAnimal and 140.0 or 95.0
    local count = qty or 1
    local spawned = 0
    for i = 1, count do
        local sideOffset = (i - 1 - (count - 1) * 0.5) * step
        local lx = baseLoc.X + fx * dist + rx * sideOffset
        local ly = baseLoc.Y + fy * dist + ry * sideOffset
        local lz = baseLoc.Z + 80.0
        if isAnimal then
            local gz = traceQuickGroundZ(world, lx, ly)
            if gz then lz = gz + 95.0 end
        end
        local loc = { X = lx, Y = ly, Z = lz }
        local rot = { Pitch = 0.0, Yaw = yaw + 180.0, Roll = 0.0 }

        local actor = nil
        if isAnimal and gs and gs:IsValid() and kml and kml:IsValid() then
            pcall(function()
                local xform = kml:MakeTransform(loc, rot, { X = 1.0, Y = 1.0, Z = 1.0 })
                local def = gs:BeginDeferredActorSpawnFromClass(world, cls, xform, 2, CreateInvalidObject(), 0)
                if def and def:IsValid() then
                    local fin = gs:FinishSpawningActor(def, xform, 0)
                    if fin and fin:IsValid() then
                        actor = fin
                    elseif def:IsValid() then
                        actor = def
                    end
                end
            end)
        end
        if not actor or not actor:IsValid() then
            local okS, a = pcall(function() return world:SpawnActor(cls, loc, rot) end)
            if okS and a and a:IsValid() then actor = a end
        end
        if actor and actor:IsValid() then
            if isAnimal then forceActivateAnimal(actor) end
            spawned = spawned + 1
        end
    end
    notify(string.format("Заспавнено %s x%d (успешно %d)", item.name, count, spawned))
end

local function spawnAutoModItem(kind, id, qty, label)
    local pc, pawn, world = getPlayerContext()
    if not pc or not world then
        notify("Мир не найден.")
        return
    end
    local camMgr = pc.PlayerCameraManager
    local baseLoc = (pawn and pawn:K2_GetActorLocation()) or (camMgr and camMgr:GetCameraLocation())
    if not baseLoc then return end
    local yaw = camMgr and camMgr:GetCameraRotation().Yaw or 0.0
    local rad = math.rad(yaw)
    local fx, fy = math.cos(rad), math.sin(rad)

    local sx, sy, sz = baseLoc.X + fx * 220.0, baseLoc.Y + fy * 220.0, baseLoc.Z
    if kind == "vein" or kind == "crate" or kind == "chunk" then
        local fwdDist = (kind == "vein") and 340.0 or 200.0
        sx = baseLoc.X + fx * fwdDist
        sy = baseLoc.Y + fy * fwdDist
        local hit = traceUnderCrosshair(1800.0)
        if hit and hit.location and (hit.distM or 999) <= 15.0 then
            sx, sy, sz = hit.location.X, hit.location.Y, hit.location.Z
        else
            local gz = traceQuickGroundZ(world, sx, sy)
            if gz then sz = gz end
        end
    end

    local f = io.open(AUTO_SPAWN_FLAG, "a")
    if not f then
        notify("Не удалось записать запрос в RanchAutomation.")
        return
    end
    f:write(string.format("%s|%s|%d|%.1f|%.1f|%.1f|%.1f\n", kind, tostring(id), qty or 1, sx, sy, sz, yaw))
    f:close()

    if kind == "chunk" then
        notify(string.format("Запрос спавна: %s ×%d", label or id, qty or 1))
    elseif kind == "vein" then
        notify("Запрос спавна жилы: " .. (label or id))
    else
        notify("Запрос RanchAutomation: " .. (label or id))
    end
end

-- ============================================================================
-- 4. WORLD, ECONOMY, TIME & WEATHER
-- ============================================================================
local function addMoney(amount)
    local gs = FindFirstOf("GameGS_C")
    if not gs or not gs:IsValid() then
        notify("GameGS не найден (зайди в игровой мир).")
        return
    end
    local ok = pcall(function() gs:IncreaseResource(amount, 0, true, 0) end)
    if not ok then
        ok = pcall(function()
            gs.MONEY = (gs.MONEY or 0) + amount
            gs:OnRep_Money()
        end)
    end
    if ok then
        notify(string.format("Начислено +$%d", amount))
    else
        notify("Не удалось изменить баланс.")
    end
end

local function setTimeOfDay(todVal, silent)
    local sky = FindFirstOf("Ultra_Dynamic_Sky_Ranch_C")
    if not sky or not sky:IsValid() then
        if not silent then notify("Ultra_Dynamic_Sky_Ranch не найден.") end
        return false
    end
    local ok = pcall(function() sky:I_UltraSky_SetDayTime(todVal) end)
    if not silent then
        if ok then
            notify("Время установлено: " .. tostring(todVal))
        else
            notify("Ошибка смены времени суток.")
        end
    end
    return ok
end

local function skipDay()
    local sky = FindFirstOf("Ultra_Dynamic_Sky_Ranch_C")
    if not sky or not sky:IsValid() then
        notify("Ultra_Dynamic_Sky_Ranch не найден.")
        return
    end
    local ok = pcall(function() sky:I_UltraSky_NextDay() end)
    notify(ok and "День промотан (+1 день)" or "Ошибка пропуска дня")
end

local function setTimeScale(scale)
    local _, _, world = getPlayerContext()
    if not world then return end
    local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    if gs and gs:IsValid() then
        if pcall(function() gs:SetGlobalTimeDilation(world, scale) end) then
            state.timeScale = scale
            notify(string.format("Скорость времени: %.1fx", scale))
            return
        end
    end
    notify("Не удалось изменить скорость времени.")
end

local function setWeather(presetName, displayLabel, silent, blendSec)
    local weather = FindFirstOf("Ultra_Dynamic_Weather_Ranch_C")
    if not weather or not weather:IsValid() then
        weather = FindFirstOf("Ultra_Dynamic_Weather_C")
    end
    if not weather or not weather:IsValid() then
        if not silent then notify("Ultra_Dynamic_Weather не найден.") end
        return false
    end
    local presetPath = "/Game/UltraDynamicSky/Blueprints/Weather_Effects/Weather_Presets/" .. presetName .. "." .. presetName
    local preset = loadAssetBlocking(presetPath)
    if not preset or not preset:IsValid() then
        if not silent then notify("Пресет погоды не найден: " .. presetName) end
        return false
    end
    local ok = pcall(function()
        weather["Change Weather"](weather, preset, blendSec or 2.0, false)
    end)
    if not silent then
        notify(ok and ("Погода: " .. displayLabel) or "Ошибка смены погоды")
    end
    return ok
end

-- ============================================================================
-- 5. PLAYER, MOVEMENT, TELEPORTS & VEHICLES
-- ============================================================================
local KEY_SPACE = nil
local KEY_CTRL  = nil
local KEY_SHIFT = nil
local function ensureFlyKeys()
    if not KEY_SPACE then KEY_SPACE = { KeyName = FName("SpaceBar") } end
    if not KEY_CTRL  then KEY_CTRL  = { KeyName = FName("LeftControl") } end
    if not KEY_SHIFT then KEY_SHIFT = { KeyName = FName("LeftShift") } end
end

local function isKeyHeld(pc, fkey)
    if not pc or not pc:IsValid() or not fkey then return false end
    local ok, down = pcall(function() return pc:IsInputKeyDown(fkey) end)
    return ok and down == true
end

local function applyMovement(pc, pawn, dt)
    if not isMainCharacter(pawn) then return end
    pcall(function()
        local cmc = pawn.CharacterMovement
        if not cmc or not cmc:IsValid() then return end
        if origWalkSpeed == nil then origWalkSpeed = cmc.MaxWalkSpeed end
        if origMaxAccel == nil then origMaxAccel = cmc.MaxAcceleration end
        if origFlySpeed == nil then origFlySpeed = cmc.MaxFlySpeed end
        if origGravityScale == nil then origGravityScale = cmc.GravityScale end

        if state.speedMult > 1.05 then
            cmc.MaxWalkSpeed = (origWalkSpeed or 600.0) * state.speedMult
            cmc.MaxAcceleration = (origMaxAccel or 2048.0) * state.speedMult
        else
            if origWalkSpeed ~= nil then cmc.MaxWalkSpeed = origWalkSpeed end
            if origMaxAccel ~= nil then cmc.MaxAcceleration = origMaxAccel end
        end

        if state.flyMode then
            ensureFlyKeys()
            local turbo = (not ui.isMenuOpen() and isKeyHeld(pc, KEY_SHIFT)) and 2.0 or 1.0
            cmc.GravityScale = 0.0
            cmc.MaxFlySpeed = 1400.0 * state.speedMult * turbo
            cmc.BrakingDecelerationFlying = 5000.0 * state.speedMult
            cmc:SetMovementMode(5, 0) -- MOVE_Flying
            pawn:SetActorEnableCollision(false)

            -- Keep vertical hover stable (zero gravity drift) and move smoothly on Space / LeftCtrl
            pcall(function()
                local vel = cmc.Velocity
                if vel then
                    cmc.Velocity = { X = vel.X, Y = vel.Y, Z = 0.0 }
                end
            end)

            if not ui.isMenuOpen() and dt and dt > 0 then
                local up   = isKeyHeld(pc, KEY_SPACE) and 1.0 or 0.0
                local down = isKeyHeld(pc, KEY_CTRL)  and 1.0 or 0.0
                local dz = up - down
                if dz ~= 0.0 then
                    local loc = pawn:K2_GetActorLocation()
                    local stepZ = dz * 900.0 * state.speedMult * turbo * dt
                    pawn:K2_SetActorLocation({ X = loc.X, Y = loc.Y, Z = loc.Z + stepZ }, false, {}, true)
                end
            end
        end
    end)
end

local function toggleFly()
    local pc, pawn = getPlayerContext()
    if not isMainCharacter(pawn) then
        notify("Полёт работает только пешком (вне транспорта).")
        return
    end
    state.flyMode = not state.flyMode
    lastFlyTickAt = os.clock()
    pcall(function()
        local cmc = pawn.CharacterMovement
        if state.flyMode then
            applyMovement(pc, pawn, 0)
        else
            pawn:SetActorEnableCollision(true)
            if cmc and cmc:IsValid() then
                cmc.GravityScale = origGravityScale or 1.0
                cmc:SetMovementMode(1, 0) -- MOVE_Walking
                if origFlySpeed ~= nil then cmc.MaxFlySpeed = origFlySpeed end
            end
        end
    end)
    notify("Полёт (F4 | Space↑ Ctrl↓): " .. (state.flyMode and "ВКЛ" or "ВЫКЛ"))
end

local function toggleGod()
    state.godMode = not state.godMode
    local _, pawn = getPlayerContext()
    if isMainCharacter(pawn) then
        pcall(function()
            if state.godMode then
                pawn:GodModON()
                pawn.CanTakeDamage = false
            else
                pawn.CanTakeDamage = true
            end
        end)
    end
    notify("Бессмертие: " .. (state.godMode and "ВКЛ" or "ВЫКЛ"))
end

local function toggleInfAmmo()
    state.infAmmo = not state.infAmmo
    notify("Бесконечные патроны: " .. (state.infAmmo and "ВКЛ" or "ВЫКЛ"))
end

local function applyInvisibleToPawn(pawn, hide)
    if not pawn or not pawn:IsValid() then return end
    pcall(function() pawn:SetActorHiddenInGame(hide) end)
    pcall(function()
        local root = pawn.RootComponent
        if root and root:IsValid() then
            root:SetHiddenInGame(hide, true)
        end
    end)
    pcall(function()
        for _, prop in ipairs({ "AttachedActor", "LocalAttachedActor", "MagnumRef", "RifleRef", "ToolRef" }) do
            local att = pawn[prop]
            if att and att:IsValid() and not isCDO(att) then
                pcall(function() att:SetActorHiddenInGame(hide) end)
                if hide then
                    local okA, addr = pcall(function() return att:GetAddress() end)
                    if okA and addr then hiddenAttachedActors[addr] = att end
                end
            end
        end
    end)
    if not hide then
        for _, att in pairs(hiddenAttachedActors) do
            if att and att:IsValid() then
                pcall(function() att:SetActorHiddenInGame(false) end)
            end
        end
        hiddenAttachedActors = {}
    end
end

local function toggleInvisible()
    state.invisible = not state.invisible
    local _, pawn = getPlayerContext()
    if pawn and pawn:IsValid() then
        applyInvisibleToPawn(pawn, state.invisible)
    end
    notify("Невидимость персонажа: " .. (state.invisible and "ВКЛ" or "ВЫКЛ"))
end

local function isPausedGame(world)
    if not world or not world:IsValid() then return false end
    local paused = false
    pcall(function()
        local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        if gs and gs:IsValid() and gs:IsGamePaused(world) == true then
            paused = true
        end
    end)
    return paused
end

local function isProtectedMenuWidget(w, menuAddr, hudAddr, overlayAddr)
    local okA, addr = pcall(function() return w:GetAddress() end)
    if not okA or not addr then return true end
    if menuAddr and addr == menuAddr then return true end
    if hudAddr and addr == hudAddr then return true end
    if overlayAddr and addr == overlayAddr then return true end
    local okN, fn = pcall(function() return w:GetFullName() or "" end)
    if not okN or not fn then return true end
    local lo = string.lower(fn)
    for _, pat in ipairs({ "pause", "mainmenu", "options", "settings", "escmenu" }) do
        if string.find(lo, pat, 1, true) then
            return true
        end
    end
    return false
end

local function applyHideHud(pc, world)
    pcall(function()
        if pc and pc:IsValid() and pc.MyHUD and pc.MyHUD:IsValid() then
            pc.MyHUD.bShowHUD = false
        end
    end)
    ui.updateHud("", "", false)
    ui.updateTicketOverlay(pc, world, nil)
    if isPausedGame(world) then return end

    local menuW, hudW, overlayW = ui.getOwnWidgets()
    local menuAddr    = (menuW and menuW:IsValid()) and menuW:GetAddress() or nil
    local hudAddr     = (hudW and hudW:IsValid()) and hudW:GetAddress() or nil
    local overlayAddr = (overlayW and overlayW:IsValid()) and overlayW:GetAddress() or nil

    local widgets = FindAllOf("UserWidget")
    if not widgets then return end
    for i = 1, #widgets do
        local w = widgets[i]
        if w and w:IsValid() and not isCDO(w) and not isProtectedMenuWidget(w, menuAddr, hudAddr, overlayAddr) then
            local okV, vis = pcall(function() return w:GetVisibility() end)
            if okV and (vis == 0 or vis == 3 or vis == 4) then
                local okA, addr = pcall(function() return w:GetAddress() end)
                if okA and addr then
                    if not hiddenHudWidgets[addr] then
                        hiddenHudWidgets[addr] = { widget = w, prevVis = vis }
                    end
                    pcall(function() w:SetVisibility(1) end)
                end
            end
        end
    end
end

local function restoreAllHiddenHud(pc)
    pcall(function()
        if pc and pc:IsValid() and pc.MyHUD and pc.MyHUD:IsValid() then
            pc.MyHUD.bShowHUD = true
        end
    end)
    for _, entry in pairs(hiddenHudWidgets) do
        if entry.widget and entry.widget:IsValid() then
            pcall(function() entry.widget:SetVisibility(entry.prevVis or 0) end)
        end
    end
    hiddenHudWidgets = {}
end

local function toggleHideHud(fromHotkey)
    state.hideHud = not state.hideHud
    local pc, _, world = getPlayerContext()
    if state.hideHud then
        if ui.isMenuOpen() and not fromHotkey then
            ui.setMenuOpen(pc, world, false, false)
        end
        applyHideHud(pc, world)
        log("Весь интерфейс скрыт (нажми F6 или F1 чтобы вернуть).")
    else
        restoreAllHiddenHud(pc)
        notify("Интерфейс восстановлен.")
    end
end

local function setSpeedMult(mult)
    state.speedMult = mult
    local pc, pawn = getPlayerContext()
    applyMovement(pc, pawn, 0)
    notify(string.format("Скорость передвижения: %.1fx", mult))
end

local function teleportPawnTo(loc)
    local _, pawn = getPlayerContext()
    if not pawn or not pawn:IsValid() then
        notify("Персонаж не найден.")
        return false
    end
    local ok = pcall(function()
        pawn:K2_SetActorLocation({ X = loc.X, Y = loc.Y, Z = loc.Z }, false, {}, true)
    end)
    return ok
end

local function teleportToCrosshair()
    local hit = traceUnderCrosshair(config.TeleportTraceDist)
    if not hit then
        notify("Точка для телепорта не найдена.")
        return
    end
    local ok = teleportPawnTo({ X = hit.location.X, Y = hit.location.Y, Z = hit.location.Z + 120.0 })
    notify(ok and string.format("Телепорт на %.1f м", hit.distM) or "Ошибка телепорта")
end

local function teleportLandmark(id, label)
    local classMap = {
        ranch    = { "BP_RanchActor_C", "BP_Ranch_01_House_DLC_C", "BP_Ranch_02_House_DLC_C" },
        hardware = { "BP_HardwareStore_DLC_C" },
        animals  = { "NPC_AnimalShop_C", "BP_DoorAnimalShop_DLC_C" },
        carshop  = { "BP_Carshop_DLC_C", "BP_CarSpawnAreaDLC_C" },
        gas      = { "SM_GasStation_Blueprint_C", "BP_DoorGasStation_C" },
    }
    local list = classMap[id] or {}
    for _, cname in ipairs(list) do
        local a = FindFirstOf(cname)
        if a and a:IsValid() and not isCDO(a) then
            local okL, loc = pcall(function() return a:K2_GetActorLocation() end)
            if okL and loc then
                if teleportPawnTo({ X = loc.X, Y = loc.Y, Z = loc.Z + 380.0 }) then
                    notify("Телепорт: " .. label)
                    return
                end
            end
        end
    end
    notify("Локация не загружена в памяти: " .. label)
end

local function traceGroundZ(world, x, y)
    local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    if not ksl or not ksl:IsValid() or not world or not world:IsValid() then return nil end
    local hitRes = {}
    local zeroCol = { R = 0, G = 0, B = 0, A = 0 }
    local ok, hit = pcall(function()
        return ksl:LineTraceSingle(world, { X = x, Y = y, Z = 60000.0 }, { X = x, Y = y, Z = -120000.0 }, 0, false, {}, 0, hitRes, true, zeroCol, zeroCol, 0.0)
    end)
    if not ok or not hit then return nil end
    local impact = hitRes.ImpactPoint or hitRes.Location
    return impact and impact.Z or nil
end

local function teleportAutoLocation(locId, label)
    local statePath = SCRIPT_DIR .. "..\\..\\RanchAutomation\\Scripts\\ranch_automation_state.json"
    local f = io.open(statePath, "r")
    if not f then
        notify("Файл RanchAutomation ещё не создан (зайди на карту DLC).")
        return
    end
    local raw = f:read("*a")
    f:close()
    local block = raw and string.match(raw, '"' .. locId .. '"%s*:%s*{([^}]*)}')
    if not block then
        notify("Координаты '" .. locId .. "' пока не сохранены в RanchAutomation.")
        return
    end
    local x = tonumber(string.match(block, '"X"%s*:%s*([%-%.%d]+)'))
    local y = tonumber(string.match(block, '"Y"%s*:%s*([%-%.%d]+)'))
    local z = tonumber(string.match(block, '"Z"%s*:%s*([%-%.%d]+)')) or -38931.0
    if not x or not y then
        notify("Не удалось прочитать координаты: " .. locId)
        return
    end

    local _, pawn, world = getPlayerContext()
    if not pawn or not world then
        notify("Персонаж или мир не найдены.")
        return
    end

    local tx, ty = x + 320.0, y
    local gz = traceGroundZ(world, tx, ty)
    if gz then
        teleportPawnTo({ X = tx, Y = ty, Z = gz + 120.0 })
        notify("Телепорт: " .. label)
        return
    end

    -- Distant World Partition cell: place slightly above expected terrain & snap smoothly once streamed in
    teleportPawnTo({ X = tx, Y = ty, Z = z + 450.0 })
    pcall(function()
        local cmc = pawn.CharacterMovement
        if cmc and cmc:IsValid() then
            cmc.Velocity = { X = 0, Y = 0, Z = 0 }
        end
    end)
    notify("Телепорт (подгрузка рельефа): " .. label)

    local snapped = false
    for _, delayMs in ipairs({ 250, 600, 1100 }) do
        delayOnGameThread(delayMs, function()
            if snapped then return end
            local _, curPawn, curWorld = getPlayerContext()
            if not curPawn or not curWorld then return end
            local hitZ = traceGroundZ(curWorld, tx, ty)
            if hitZ then
                snapped = true
                pcall(function()
                    curPawn:K2_SetActorLocation({ X = tx, Y = ty, Z = hitZ + 120.0 }, false, {}, true)
                    local cmc = curPawn.CharacterMovement
                    if cmc and cmc:IsValid() then
                        cmc.Velocity = { X = 0, Y = 0, Z = 0 }
                    end
                end)
            end
        end)
    end
end

local function getActorBoundsSafe(actor)
    if not actor or not actor:IsValid() then return nil, nil end
    local origin, extent = {}, {}
    local ok, r1, r2 = pcall(function()
        return actor:GetActorBounds(false, origin, extent, false)
    end)
    if ok then
        if origin and origin.X ~= nil and extent and extent.X ~= nil then return origin, extent end
        if type(r1) == "userdata" or type(r1) == "table" then
            if r1.X ~= nil and r2 and r2.X ~= nil then return r1, r2 end
        end
    end
    return nil, nil
end

local function extractHitActorFromRes(h)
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
    return resolveHitActor(rawObj)
end

local function traceLandscapeZ(world, x, y, pawn)
    local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    if not ksl or not ksl:IsValid() or not world or not world:IsValid() then return nil end
    local ignoreList = {}
    if pawn and pawn:IsValid() then ignoreList[1] = pawn end
    local zeroCol = { R = 0, G = 0, B = 0, A = 0 }

    local multiHits = {}
    local okM, hitM, retHits = pcall(function()
        return ksl:LineTraceMulti(
            world, { X = x, Y = y, Z = 60000.0 }, { X = x, Y = y, Z = -120000.0 },
            0, false, ignoreList, 0, multiHits, true, zeroCol, zeroCol, 0.0
        )
    end)
    local hitList = (#multiHits > 0 and multiHits) or (type(retHits) == "table" and retHits or nil)
    if okM and hitM and hitList then
        for i = 1, #hitList do
            local h = hitList[i]
            local a = extractHitActorFromRes(h)
            local clsN = a and shortClassName(a) or ""
            if string.find(string.lower(clsN), "landscape", 1, true) then
                local imp = h.ImpactPoint or h.Location
                local nrm = h.ImpactNormal or h.Normal or { X = 0, Y = 0, Z = 1 }
                if imp then
                    return { Z = imp.Z, normalZ = nrm.Z or 1.0, hitClass = clsN }
                end
            end
        end
    end

    local hitRes = {}
    local okS, hitS = pcall(function()
        return ksl:LineTraceSingle(
            world, { X = x, Y = y, Z = 60000.0 }, { X = x, Y = y, Z = -120000.0 },
            0, false, ignoreList, 0, hitRes, true, zeroCol, zeroCol, 0.0
        )
    end)
    if not okS or not hitS then return nil end
    local imp = hitRes.ImpactPoint or hitRes.Location
    local nrm = hitRes.ImpactNormal or hitRes.Normal or { X = 0, Y = 0, Z = 1 }
    local a = extractHitActorFromRes(hitRes)
    if not imp then return nil end
    return { Z = imp.Z, normalZ = nrm.Z or 1.0, hitClass = a and shortClassName(a) or "?" }
end

local siteScanBlobs = {} -- [locId] = preformatted JSON object string

local function loadExistingSiteScanBlobs()
    if next(siteScanBlobs) then return end
    local f = io.open(AUTO_SCANS_FILE, "r")
    if not f then return end
    local raw = f:read("*a")
    f:close()
    if not raw or raw == "" then return end
    for _, key in ipairs({ "scrapyard", "quarry", "saltflat", "mine" }) do
        local startPos = string.find(raw, '"' .. key .. '"%s*:%s*{')
        if startPos then
            local braceStart = string.find(raw, "{", startPos)
            if braceStart then
                local depth, inStr, esc = 0, false, false
                for p = braceStart, #raw do
                    local ch = raw:sub(p, p)
                    if esc then
                        esc = false
                    elseif ch == "\\" then
                        esc = true
                    elseif ch == '"' then
                        inStr = not inStr
                    elseif not inStr then
                        if ch == "{" then depth = depth + 1
                        elseif ch == "}" then
                            depth = depth - 1
                            if depth == 0 then
                                siteScanBlobs[key] = raw:sub(braceStart, p)
                                break
                            end
                        end
                    end
                end
            end
        end
    end
end

local function writeSiteScansFile()
    local parts = {}
    for _, key in ipairs({ "scrapyard", "quarry", "saltflat", "mine" }) do
        if siteScanBlobs[key] then
            parts[#parts + 1] = string.format('  "%s": %s', key, siteScanBlobs[key])
        end
    end
    local f = io.open(AUTO_SCANS_FILE, "w")
    if not f then return false end
    f:write("{\n" .. table.concat(parts, ",\n") .. "\n}\n")
    f:close()
    return true
end

local function updateStateLocationEntry(locId, x, y, z)
    local f = io.open(AUTO_STATE_FILE, "r")
    if not f then return end
    local raw = f:read("*a")
    f:close()
    if not raw or raw == "" then return end
    local pattern = '("' .. locId .. '"%s*:%s*{[^}]*"X"%s*:%s*)[%-%.%d]+([^}]*"Y"%s*:%s*)[%-%.%d]+([^}]*"Z"%s*:%s*)[%-%.%d]+'
    local updated, count = string.gsub(raw, pattern, function(a, b, c)
        return string.format("%s%d%s%d%s%d", a, math.floor(x), b, math.floor(y), c, math.floor(z))
    end)
    if count and count > 0 then
        local fw = io.open(AUTO_STATE_FILE, "w")
        if fw then
            fw:write(updated)
            fw:close()
        end
    end
end

local function scanAutoSite(locId, label)
    loadExistingSiteScanBlobs()
    local pc, pawn, world = getPlayerContext()
    if not pc or not pawn or not world then
        notify("Сканер: игрок или мир не найдены.")
        return
    end
    local pLoc = pawn:K2_GetActorLocation()
    local camMgr = pc.PlayerCameraManager
    local camYaw = 0.0
    local aimJson = "null"
    local hasAimHit = false

    if camMgr and camMgr:IsValid() then
        local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        local kml = StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
        local startLoc = camMgr:GetCameraLocation()
        local camRot = camMgr:GetCameraRotation()
        camYaw = camRot.Yaw or 0.0
        if ksl and kml then
            local fwd = kml:GetForwardVector(camRot)
            local endLoc = { X = startLoc.X + fwd.X * 4500.0, Y = startLoc.Y + fwd.Y * 4500.0, Z = startLoc.Z + fwd.Z * 4500.0 }
            local hitRes = {}
            local zeroCol = { R = 0, G = 0, B = 0, A = 0 }
            local okH, wasHit = pcall(function()
                return ksl:LineTraceSingle(world, startLoc, endLoc, 0, false, { pawn }, 0, hitRes, true, zeroCol, zeroCol, 0.0)
            end)
            if okH and wasHit then
                local imp = hitRes.ImpactPoint or hitRes.Location
                local nrm = hitRes.ImpactNormal or hitRes.Normal or { X = 0, Y = 0, Z = 1 }
                local ha = extractHitActorFromRes(hitRes)
                if imp then
                    hasAimHit = true
                    local dx, dy, dz = imp.X - startLoc.X, imp.Y - startLoc.Y, imp.Z - startLoc.Z
                    local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
                    aimJson = string.format(
                        '{"X": %.1f, "Y": %.1f, "Z": %.1f, "nx": %.3f, "ny": %.3f, "nz": %.3f, "dist": %.1f, "class": "%s"}',
                        imp.X, imp.Y, imp.Z, nrm.X or 0, nrm.Y or 0, nrm.Z or 1, dist,
                        (ha and shortClassName(ha) or "?"):gsub('"', "'")
                    )
                end
            end
        end
    end

    local centerHit = traceLandscapeZ(world, pLoc.X, pLoc.Y, pawn)
    local centerZ = centerHit and centerHit.Z or pLoc.Z

    -- Scan 80x80 m terrain grid (33x33 = 1089 points, step 250cm, half 4000cm)
    local gridSize, stepCm, halfCm = 33, 250, 4000
    local heights = {}
    local minZ, maxZ = 1e9, -1e9
    local slopeSum, slopeCount = 0.0, 0
    for gy = 0, gridSize - 1 do
        local wy = pLoc.Y - halfCm + gy * stepCm
        for gx = 0, gridSize - 1 do
            local wx = pLoc.X - halfCm + gx * stepCm
            local gh = traceLandscapeZ(world, wx, wy, pawn)
            if gh and gh.Z then
                local rz = math.floor(gh.Z + 0.5)
                heights[#heights + 1] = tostring(rz)
                if rz < minZ then minZ = rz end
                if rz > maxZ then maxZ = rz end
                local nz = math.min(1.0, math.max(-1.0, gh.normalZ or 1.0))
                slopeSum = slopeSum + math.deg(math.acos(math.abs(nz)))
                slopeCount = slopeCount + 1
            else
                heights[#heights + 1] = "null"
            end
        end
    end
    local avgSlopeDeg = (slopeCount > 0) and (slopeSum / slopeCount) or 0.0
    if minZ > 1e8 then minZ = math.floor(centerZ) end
    if maxZ < -1e8 then maxZ = math.floor(centerZ) end

    -- Nearby landmark/road/ranch/water actors within 70m
    local nearbyJsonList = {}
    local checkClasses = {
        "RoadSpawnPoint", "BP_Ranch_01_House_DLC_C", "BP_Ranch_02_House_DLC_C",
        "BP_Ranch_03_House_DLC_C", "BP_Ranch_04_House_DLC_C",
        "BP_HardwareStore_DLC_C", "WorldLocation_C", "WaterBody",
    }
    for _, cname in ipairs(checkClasses) do
        local list = FindAllOf(cname)
        if list then
            for i = 1, #list do
                local a = list[i]
                if a and a:IsValid() and not isCDO(a) then
                    local okL, al = pcall(function() return a:K2_GetActorLocation() end)
                    if okL and al then
                        local dx, dy, dz = al.X - pLoc.X, al.Y - pLoc.Y, al.Z - centerZ
                        if (dx * dx + dy * dy) <= (7000.0 * 7000.0) then
                            nearbyJsonList[#nearbyJsonList + 1] = string.format(
                                '{"cls": "%s", "dx": %.0f, "dy": %.0f, "dz": %.0f}',
                                shortClassName(a):gsub('"', "'"), dx, dy, dz
                            )
                        end
                    end
                end
            end
        end
    end

    local blob = string.format(
        '{\n    "id": "%s",\n    "center": {"X": %.1f, "Y": %.1f, "Z": %.1f, "yaw": %.1f},\n    "aimHit": %s,\n    "gridSize": %d,\n    "stepCm": %d,\n    "halfCm": %d,\n    "minZ": %d,\n    "maxZ": %d,\n    "avgSlopeDeg": %.1f,\n    "nearby": [%s],\n    "heights": [%s]\n  }',
        locId, pLoc.X, pLoc.Y, centerZ, camYaw, aimJson,
        gridSize, stepCm, halfCm, minZ, maxZ, avgSlopeDeg,
        table.concat(nearbyJsonList, ", "),
        table.concat(heights, ",")
    )
    siteScanBlobs[locId] = blob
    local wrote = writeSiteScansFile()
    updateStateLocationEntry(locId, pLoc.X, pLoc.Y, centerZ)

    local msg = string.format(
        "Скан '%s' %s (80×80 м, рельеф %.1f м, уклон %.1f°, прицел: %s)",
        label, wrote and "сохранён" or "ОШИБКА ЗАПИСИ",
        (maxZ - minZ) / 100.0, avgSlopeDeg, hasAimHit and "ДА" or "НЕТ"
    )
    notify(msg)
    setHudFlash(msg, 4.5)
end

local function scanNativePropCatalog()
    local _, pawn, world = getPlayerContext()
    if not pawn or not world then
        notify("Каталог пропов: игрок или мир не найдены.")
        return
    end
    local pLoc = pawn:K2_GetActorLocation()
    local smaCls = StaticFindObject("/Script/Engine.StaticMeshActor")
    if not smaCls then
        notify("StaticMeshActor не найден.")
        return
    end

    local propPaths = {
        { id = "CAR_RUST_A",        path = "/Game/PlayerBuildingSystemV2/islamMeshes/RustedMuscleCar/SM_Car_01Rusted.SM_Car_01Rusted" },
        { id = "CAR_RUST_C",        path = "/Game/PlayerBuildingSystemV2/islamMeshes/RustedMuscleCar/SM_RustedCar_01c.SM_RustedCar_01c" },
        { id = "CAR_RUST_E",        path = "/Game/PlayerBuildingSystemV2/islamMeshes/RustedMuscleCar/SM_RustedCar_01e.SM_RustedCar_01e" },
        { id = "CAR_RUST_G",        path = "/Game/PlayerBuildingSystemV2/islamMeshes/RustedMuscleCar/SM_RustedCar_01g.SM_RustedCar_01g" },
        { id = "CONT_GRAY",         path = "/Game/Hangar/Meshes/SM_container_gray.SM_container_gray" },
        { id = "CONT_RED",          path = "/Game/Hangar/Meshes/SM_container_red.SM_container_red" },
        { id = "CONT_GREEN",        path = "/Game/Hangar/Meshes/SM_container_green.SM_container_green" },
        { id = "TANK_VERT",         path = "/Game/Hangar/Meshes/SM_tank_vertical.SM_tank_vertical" },
        { id = "TANK_CONT",         path = "/Game/Hangar/Meshes/SM_tank_container.SM_tank_container" },
        { id = "RUST_PIPE_4",       path = "/Game/Hangar/Meshes/SM_rusty_pipe_04.SM_rusty_pipe_04" },
        { id = "RUST_PIPE_5",       path = "/Game/Hangar/Meshes/SM_rusty_pipe_05.SM_rusty_pipe_05" },
        { id = "PALLET",            path = "/Game/Hangar/Meshes/SM_wooden_pallet_a.SM_wooden_pallet_a" },
        { id = "BOARDS_PILE",       path = "/Game/Hangar/Meshes/SM_pile_of_boards.SM_pile_of_boards" },
        { id = "DEBRIS_1",          path = "/Game/Hangar/Meshes/SM_debris_01.SM_debris_01" },
        { id = "DEBRIS_2",          path = "/Game/Hangar/Meshes/SM_debris_02.SM_debris_02" },
        { id = "TRASH_BOX",         path = "/Game/Hangar/Meshes/SM_trash_box_01.SM_trash_box_01" },
        { id = "ELEC_POLE",         path = "/Game/Hangar/Meshes/SM_electric_pole_03.SM_electric_pole_03" },
        { id = "RIG_HOUSE",         path = "/Game/Hangar/Meshes/SM_landRigHouse_01.SM_landRigHouse_01" },
        { id = "FENCE_COMM",        path = "/Game/PlayerBuildingSystemV2/islamMeshes/Buildings/CommZoneFence/SM_CommZoneFence.SM_CommZoneFence" },
        { id = "FENCE_BARB",        path = "/Game/ModularBarnPack/Meshes/Props/SM_BarbFenceStart_01.SM_BarbFenceStart_01" },
        { id = "FENCE_WOOD_1",      path = "/Game/Barnyard_Vol3_Barn/Meshes/Fences/SM_WoodFence_1.SM_WoodFence_1" },
        { id = "FENCE_WOOD_3",      path = "/Game/Barnyard_Vol3_Barn/Meshes/Fences/SM_WoodFence_3.SM_WoodFence_3" },
        { id = "WOOD_PLAT",         path = "/Game/PlayerBuildingSystemV2/islamMeshes/Buildings/WoodPlatform/SM_WoodenPlatform.SM_WoodenPlatform" },
        { id = "BARREL_GRP",        path = "/Game/Barnyard_Vol3_Barn/Meshes/Props/SM_Steel_Barrel_Group_1.SM_Steel_Barrel_Group_1" },
        { id = "BARREL_STEEL_1",    path = "/Game/Barnyard_Vol3_Barn/Meshes/Props/SM_Steel_Barrel_1.SM_Steel_Barrel_1" },
        { id = "BARREL_OIL",        path = "/Game/PlayerBuildingSystemV2/islamMeshes/OilBarrel/SM_OilBarrel.SM_OilBarrel" },
        { id = "BARREL_WOOD",       path = "/Game/Barnyard_Vol3_Barn/Meshes/Props/SM_WoodBarrel_1.SM_WoodBarrel_1" },
        { id = "CRATES_COV",        path = "/Game/Barnyard_Vol3_Barn/Meshes/Props/SM_Crates_Covered.SM_Crates_Covered" },
        { id = "BOXES_COV",         path = "/Game/Barnyard_Vol3_Barn/Meshes/Props/SM_WoodBoxes_Covered.SM_WoodBoxes_Covered" },
        { id = "WOOD_BOX_1",        path = "/Game/Barnyard_Vol3_Barn/Meshes/Props/SM_Wood_Box_1.SM_Wood_Box_1" },
        { id = "WHEELBARROW",       path = "/Game/Barnyard_Vol3_Barn/Meshes/Props/SM_WheelBarrow.SM_WheelBarrow" },
        { id = "MINE_CART",         path = "/Game/PlayerBuildingSystemV2/islamMeshes/WildWestBuildings/SM_Cart_01a.SM_Cart_01a" },
        { id = "WATER_TANK",        path = "/Game/ModularBarnPack/Meshes/Structures/SM_MediumWaterTank_01.SM_MediumWaterTank_01" },
        { id = "CABLE_DRUM",        path = "/Game/ModularBarnPack/Meshes/Props/SM_CableDrum_01.SM_CableDrum_01" },
        { id = "LOG_PILE",          path = "/Game/Barnyard_Vol3_Barn/Meshes/Props/SM_Log_Pile_2.SM_Log_Pile_2" },
        { id = "SACK",              path = "/Game/PlayerBuildingSystemV2/islamMeshes/WildWestBuildings/SM_Sack.SM_Sack" },
        { id = "SHOVEL",            path = "/Game/PlayerBuildingSystemV2/islamMeshes/Showel/SM_Shovel.SM_Shovel" },
        { id = "WALL_LAMP",         path = "/Game/PlayerBuildingSystemV2/islamMeshes/Other/SM_WallLamp.SM_WallLamp" },
        { id = "BARN_LAMP",         path = "/Game/Barnyard_Vol3_Barn/Meshes/FacadeProps/SM_Lamp_1.SM_Lamp_1" },
        { id = "AMMO_CRATE",        path = "/Game/Megascans/3D_Assets/Wooden_Ammo_Crate_udyrecgfa/S_Wooden_Ammo_Crate_udyrecgfa_lod3_Var1.S_Wooden_Ammo_Crate_udyrecgfa_lod3_Var1" },
        { id = "PLASTIC_CONT",      path = "/Game/Megascans/3D_Assets/Plastic_Container_tl1qfjnfa/S_Plastic_Container_tl1qfjnfa_lod0.S_Plastic_Container_tl1qfjnfa_lod0" },
        { id = "OLD_BEAM",          path = "/Game/Megascans/3D_Assets/Old_Wooden_Beam_vkbfadf/S_Old_Wooden_Beam_vkbfadf_lod3_Var1.S_Old_Wooden_Beam_vkbfadf_lod3_Var1" },
        { id = "ROCK_GROUND",       path = "/Game/Megascans/3D_Assets/Eroded_Rocky_Ground_wgqread/S_Eroded_Rocky_Ground_wgqread_lod3_Var1.S_Eroded_Rocky_Ground_wgqread_lod3_Var1" },
        { id = "BOULDER_03",        path = "/Game/Forest/Content/Rocks/Boulder/SM_Boulder03.SM_Boulder03" },
        { id = "BOULDER_05",        path = "/Game/Forest/Content/Rocks/Boulder/SM_Boulder05.SM_Boulder05" },
        { id = "BOULDER_07",        path = "/Game/Forest/Content/Rocks/Boulder/SM_Boulder07.SM_Boulder07" },
        { id = "STONES_1",          path = "/Game/ShrublandEnv/Meshes/SM_Stones_1.SM_Stones_1" },
        { id = "STONES_2",          path = "/Game/ShrublandEnv/Meshes/SM_Stones_2.SM_Stones_2" },
    }

    local entries = {}
    local okCount = 0
    for _, item in ipairs(propPaths) do
        local sm = loadAssetBlocking(item.path)
        if sm and sm:IsValid() then
            local okA, actor = pcall(function()
                return world:SpawnActor(smaCls, { X = pLoc.X, Y = pLoc.Y, Z = pLoc.Z + 3500.0 }, { Pitch = 0, Yaw = 0, Roll = 0 })
            end)
            if okA and actor and actor:IsValid() then
                local sx, sy, sz, minZ, maxZ, nMats = 0, 0, 0, 0, 0, 1
                pcall(function()
                    local comp = actor.StaticMeshComponent
                    if comp and comp:IsValid() then
                        comp:SetMobility(2)
                        comp:SetStaticMesh(sm)
                        comp:SetCollisionProfileName(FName("NoCollision"), false)
                        nMats = comp:GetNumMaterials() or 1
                        local mn, mx = {}, {}
                        local rA, rB = comp:GetLocalBounds(mn, mx)
                        local lo = (mn and mn.X ~= nil) and mn or rA
                        local hi = (mx and mx.X ~= nil) and mx or rB
                        if lo and hi and lo.X ~= nil and hi.X ~= nil then
                            sx = math.abs(hi.X - lo.X)
                            sy = math.abs(hi.Y - lo.Y)
                            sz = math.abs(hi.Z - lo.Z)
                            minZ = lo.Z
                            maxZ = hi.Z
                        else
                            local _, ext = getActorBoundsSafe(actor)
                            if ext then
                                sx = (ext.X or 0) * 2.0
                                sy = (ext.Y or 0) * 2.0
                                sz = (ext.Z or 0) * 2.0
                                minZ = -(ext.Z or 0)
                                maxZ = (ext.Z or 0)
                            end
                        end
                    end
                end)
                pcall(function() actor:K2_DestroyActor() end)
                okCount = okCount + 1
                entries[#entries + 1] = string.format(
                    '  "%s": {"path": "%s", "sizeX": %.1f, "sizeY": %.1f, "sizeZ": %.1f, "minZ": %.1f, "maxZ": %.1f, "mats": %d}',
                    item.id, item.path, sx, sy, sz, minZ, maxZ, nMats
                )
            end
        end
    end

    local f = io.open(AUTO_CATALOG_FILE, "w")
    if f then
        f:write("{\n" .. table.concat(entries, ",\n") .. "\n}\n")
        f:close()
        local msg = string.format("Каталог пропов снят: %d/%d мешей -> ranch_automation_prop_catalog.json", okCount, #propPaths)
        notify(msg)
        setHudFlash(msg, 4.5)
    else
        notify("Ошибка записи ranch_automation_prop_catalog.json")
    end
end

local function reloadAutoSite()
    local f = io.open(AUTO_RELOAD_FLAG, "w")
    if f then
        f:write("nearest\n")
        f:close()
        local msg = "Hot-Reload: пересборка ближайшей локации..."
        notify(msg)
        setHudFlash(msg, 3.0)
    else
        notify("Ошибка записи ranch_automation_reload.flag")
    end
end

local function saveCustomWaypoint(slotId)
    local _, pawn = getPlayerContext()
    if not pawn then return end
    local okL, loc = pcall(function() return pawn:K2_GetActorLocation() end)
    if okL and loc then
        customWaypoints[slotId] = { X = loc.X, Y = loc.Y, Z = loc.Z }
        saveWaypointsToDisk()
        notify(string.format("Точка %d сохранена (%.0f, %.0f, %.0f)", slotId, loc.X, loc.Y, loc.Z))
    end
end

local function loadCustomWaypoint(slotId)
    local wp = customWaypoints[slotId]
    if not wp then
        notify("Точка " .. slotId .. " ещё не сохранена.")
        return
    end
    if teleportPawnTo({ X = wp.X, Y = wp.Y, Z = wp.Z + 50.0 }) then
        notify("Телепорт в Точку " .. slotId)
    end
end

local function refuelNearestVehicle()
    local _, pawn = getPlayerContext()
    if not pawn then return end
    local pLoc = pawn:K2_GetActorLocation()
    local cars = FindAllOf("Vehicle_RanchBase_C")
    if not cars then
        notify("Машин поблизости не найдено.")
        return
    end
    local bestCar, bestDist = nil, 2500.0
    for i = 1, #cars do
        local c = cars[i]
        if c and c:IsValid() and not isCDO(c) and not c:IsActorBeingDestroyed() then
            local okL, loc = pcall(function() return c:K2_GetActorLocation() end)
            if okL and loc then
                local dx, dy, dz = loc.X - pLoc.X, loc.Y - pLoc.Y, loc.Z - pLoc.Z
                local d = math.sqrt(dx * dx + dy * dy + dz * dz)
                if d < bestDist then
                    bestDist = d
                    bestCar = c
                end
            end
        end
    end
    if not bestCar then
        notify("Нет транспорта в радиусе 25 м.")
        return
    end
    local ok = pcall(function()
        local fc = bestCar.FuelComponent
        if fc and fc:IsValid() then
            local maxF = fc.MaxFuel or 100.0
            fc.CurrentFuel = maxF
            fc:RS_ReplicateFuel(maxF)
        end
    end)
    notify(ok and ("Заправлен транспорт: " .. shortClassName(bestCar)) or "Не удалось заправить авто")
end

-- ============================================================================
-- 6. INSPECTOR (F5) & HUD BADGE
-- ============================================================================
local function inspectTarget(writeLog)
    local hit = traceUnderCrosshair(config.InspectTraceDist, true)
    if not hit or not hit.actor then
        local msg = "Инспектор: под прицелом нет объекта."
        ui.updateInspectorText(msg)
        if writeLog then notify(msg) end
        return
    end
    local a = hit.actor
    local clsName = shortClassName(a)
    local fullCls = "?"
    local objName = "?"
    local loc = { X = 0, Y = 0, Z = 0 }
    local rot = { Pitch = 0, Yaw = 0, Roll = 0 }
    pcall(function() fullCls = a:GetClass():GetFullName() end)
    pcall(function() objName = a:GetFName():ToString() end)
    pcall(function() loc = a:K2_GetActorLocation() end)
    pcall(function() rot = a:K2_GetActorRotation() end)

    local erasable, eraseNote = classifyAndCheckErase(a)
    local meta = tickets.lookupActorMeta(a)
    local idLine = (meta and meta.ra_id) and ("\nRA_ID: " .. tostring(meta.ra_id) .. " (" .. tostring(meta.site or "?") .. ")") or ""
    local summary = string.format(
        "Класс: %s\nПолный класс: %s\nОбъект: %s%s\nДистанция: %.1f м | Ластик: %s\nXYZ: %.1f, %.1f, %.1f\nRot: P=%.1f Y=%.1f R=%.1f",
        clsName, fullCls, objName, idLine, hit.distM,
        erasable and ("МОЖНО (" .. eraseNote .. ")") or ("НЕТ (" .. eraseNote .. ")"),
        loc.X, loc.Y, loc.Z, rot.Pitch, rot.Yaw, rot.Roll
    )
    ui.updateInspectorText(summary)

    if writeLog then
        local f = io.open(INSPECTOR_LOG, "a")
        if f then
            f:write(string.format("[%s] %s\n%s\n---\n", os.date("%Y-%m-%d %H:%M:%S"), clsName, summary))
            f:close()
        end
        notify(string.format("Инспектор -> %s (%.1f м) записано в inspector_log.txt", clsName, hit.distM))
    end
end

-- ============================================================================
-- 6.5 DEV TICKETS (F7 = Object ID, F8 = Area Point, F9 = Ticket Tab)
-- ============================================================================
local function getCameraPov()
    local pc, pawn = getPlayerContext()
    if not pc then return nil end
    local kml = StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
    local loc, rot, fwd = nil, { Pitch = 0, Yaw = 0, Roll = 0 }, { X = 1, Y = 0, Z = 0 }
    pcall(function()
        local cm = pc.PlayerCameraManager
        if cm and cm:IsValid() then
            loc = cm:GetCameraLocation()
            rot = cm:GetCameraRotation()
            if kml and kml:IsValid() then
                fwd = kml:GetForwardVector(rot)
            end
        end
    end)
    if not loc and pawn and pawn:IsValid() then
        pcall(function() loc = pawn:K2_GetActorLocation() end)
    end
    if not loc then return nil end
    return { loc = loc, rot = rot, fwd = fwd }
end

local function ticketPickObject()
    local hit = traceUnderCrosshair(config.TicketTraceDist or 30000.0, true)
    local _, msg = tickets.pickObject(hit)
    ui.refreshTicketUi()
    notify(msg)
end

local function ticketAddPoint()
    local hit = traceUnderCrosshair(config.TicketTraceDist or 30000.0, true)
    local _, msg = tickets.addAreaPoint(hit)
    ui.refreshTicketUi()
    notify(msg)
end

local function ticketSaveAction(commentText)
    local ctx = getCameraPov()
    local aim = traceUnderCrosshair(config.TicketTraceDist or 30000.0, true)
    local ok, msg, needShot = tickets.saveTicket(ctx, aim, commentText)
    if ok then
        ui.clearTicketComment()
        ui.refreshTicketUi()
        notify(msg)
        if needShot then
            local pc, _, world = getPlayerContext()
            if pc and world then
                ui.setMenuOpen(pc, world, false, false)
            end
            delayOnGameThread(120, function()
                local cpc = select(1, getPlayerContext())
                if cpc and cpc:IsValid() then
                    pcall(function() cpc:ConsoleCommand(FText("Shot"), true) end)
                end
            end)
        end
    else
        notify(msg)
    end
end

local function teleportToTicket(ticketId)
    local tgt = tickets.getTeleportTarget(ticketId)
    if not tgt then
        notify("У тикета нет сохранённых координат.")
        return
    end
    if not state.flyMode then
        toggleFly()
    end
    local ok = teleportPawnTo(tgt.loc)
    local pc, _, world = getPlayerContext()
    if ok and pc and pc:IsValid() then
        pcall(function()
            pc:SetControlRotation({
                Pitch = tgt.rot.Pitch or -35.0,
                Yaw   = tgt.rot.Yaw or 0.0,
                Roll  = 0.0,
            })
        end)
    end
    tickets.setPreviewTicket(ticketId)
    if pc and world then
        ui.setMenuOpen(pc, world, false, false)
    end
    notify(string.format("Телепорт к %s (F9 — сменить статус)", tostring(tgt.label)))
end

local function updateHudLive()
    if state.hideHud then
        ui.updateHud("", "", false)
        return
    end
    local badges = {}
    if state.eraserMode then badges[#badges + 1] = "[ЛАСТИК: F2]" end
    if state.freeBuild  then badges[#badges + 1] = "[БЕСПЛ. СТРОЙКА]" end
    if state.autoBuild  then badges[#badges + 1] = "[АВТО-СТРОЙКА]" end
    if state.flyMode    then badges[#badges + 1] = "[ПОЛЁТ: Space↑ Ctrl↓ F4]" end
    if state.godMode    then badges[#badges + 1] = "[GOD]" end
    if state.infAmmo    then badges[#badges + 1] = "[БЕСК. ПАТРОНЫ]" end
    if state.invisible  then badges[#badges + 1] = "[НЕВИДИМОСТЬ]" end
    if math.abs(state.timeScale - 1.0) > 0.05 then
        badges[#badges + 1] = string.format("[TIME %.1fx]", state.timeScale)
    end
    if state.speedMult > 1.05 then
        badges[#badges + 1] = string.format("[SPEED %.1fx]", state.speedMult)
    end
    if state.hudInspector then badges[#badges + 1] = "[ИНСПЕКТОР]" end
    local ticketBadge = tickets.getHudBadgeText()
    if ticketBadge then badges[#badges + 1] = "[" .. ticketBadge .. "]" end

    local now = os.clock()
    if hudFlashText ~= "" then
        if now < hudFlashUntil then
            badges[#badges + 1] = hudFlashText
        else
            hudFlashText = ""
        end
    end

    local showHud = (#badges > 0) and (not ui.isMenuOpen())
    if not showHud then
        ui.updateHud("", "", false)
        return
    end

    local targetLine = ""
    if state.eraserMode or state.hudInspector then
        local maxD = state.eraserMode and config.EraserTraceDist or (config.InspectTraceDist or 10000.0)
        local hit = traceUnderCrosshair(maxD, not state.eraserMode)
        if hit and hit.actor then
            local cname = shortClassName(hit.actor)
            local meta = tickets.lookupActorMeta(hit.actor)
            local raTag = (meta and meta.ra_id) and (" [ID: " .. tostring(meta.ra_id) .. "]") or ""
            local okErase, reason = classifyAndCheckErase(hit.actor)
            if state.eraserMode then
                targetLine = string.format("Цель: %s%s (%.1f м) [%s]", cname, raTag, hit.distM, okErase and ("F2 УДАЛИТЬ: " .. reason) or reason)
            else
                local loc = hit.actor:K2_GetActorLocation()
                targetLine = string.format("%s%s (%.1f м) | XYZ: %.0f, %.0f, %.0f", cname, raTag, hit.distM, loc.X, loc.Y, loc.Z)
            end
        end
    end

    ui.updateHud(table.concat(badges, "  "), targetLine, true)
end

-- ============================================================================
-- UI CALLBACKS & KEYBINDS
-- ============================================================================
ui.init(catalog, {
    getState             = function() return state end,
    onToggleMenu         = function() pending.toggleMenu = true end,
    forceRestoreInput    = function() pending.restoreInput = true end,
    toggleFreeBuild      = toggleFreeBuild,
    toggleAutoBuild      = toggleAutoBuild,
    instantBuildCrosshair= instantBuildCrosshair,
    instantBuildAll      = instantBuildAll,
    toggleEraser         = function()
        state.eraserMode = not state.eraserMode
        notify("Режим ластика (F2): " .. (state.eraserMode and "АКТИВЕН" or "ВЫКЛ"))
    end,
    toggleEraseFilter    = function(kind)
        if kind == "buildings" then state.eraseBuildings = not state.eraseBuildings
        elseif kind == "items" then state.eraseItems = not state.eraseItems
        elseif kind == "vehicles" then state.eraseVehicles = not state.eraseVehicles
        elseif kind == "animals" then state.eraseAnimals = not state.eraseAnimals end
    end,
    eraseTarget          = eraseTarget,
    undoErase            = undoLastErase,
    getUndoCount         = function() return #undoStack end,
    cleanupLooseItems    = cleanupLooseItems,
    spawnItem            = spawnItem,
    spawnAutoModItem     = spawnAutoModItem,
    addMoney             = addMoney,
    setTimeOfDay         = setTimeOfDay,
    skipDay              = skipDay,
    setTimeScale         = setTimeScale,
    setWeather           = setWeather,
    toggleFly            = toggleFly,
    toggleGod            = toggleGod,
    toggleInfAmmo        = toggleInfAmmo,
    toggleInvisible      = toggleInvisible,
    toggleHideHud        = function() toggleHideHud(false) end,
    setSpeedMult         = setSpeedMult,
    teleportToCrosshair  = teleportToCrosshair,
    teleportLandmark      = teleportLandmark,
    teleportAutoLocation  = teleportAutoLocation,
    scanAutoSite          = scanAutoSite,
    scanNativePropCatalog = scanNativePropCatalog,
    reloadAutoSite        = reloadAutoSite,
    saveCustomWaypoint    = saveCustomWaypoint,
    loadCustomWaypoint   = loadCustomWaypoint,
    refuelNearestVehicle = refuelNearestVehicle,
    toggleHudInspector   = function()
        state.hudInspector = not state.hudInspector
        notify("HUD-инспектор: " .. (state.hudInspector and "ВКЛ" or "ВЫКЛ"))
    end,
    inspectTarget        = inspectTarget,
    getTicketSummary     = function() return tickets.getSummaryText() end,
    getTicketCount       = function() return tickets.getTicketCount() end,
    ticketReload         = function()
        local n = tickets.reloadTickets()
        return n
    end,
    getTicketList        = function(f) return tickets.getTicketsFiltered(f) end,
    getTicketDetail      = function(id) return tickets.getTicketDetailText(id) end,
    getTicketById        = function(id) return tickets.getTicketById(id) end,
    ticketSetStatus      = function(id, st)
        local _, m = tickets.setTicketStatus(id, st)
        ui.refreshTicketUi()
        notify(m)
    end,
    ticketDeleteById     = function(id)
        local _, m = tickets.deleteTicketById(id)
        ui.refreshTicketUi()
        notify(m)
    end,
    ticketTeleport       = teleportToTicket,
    ticketTogglePreview  = function(id)
        local cur = tickets.getPreviewTicketId()
        if cur and cur == id then
            tickets.setPreviewTicket(nil)
            notify("3D-подсветка тикета скрыта.")
        else
            tickets.setPreviewTicket(id)
            notify("3D-подсветка тикета: " .. tostring(id))
        end
        ui.refreshVisuals()
    end,
    ticketGetPreviewId   = function() return tickets.getPreviewTicketId() end,
    ticketPickObject     = ticketPickObject,
    ticketClearObjects   = function() local _, m = tickets.clearObjects(); ui.refreshTicketUi(); notify(m) end,
    ticketUndoPoint      = function() local _, m = tickets.undoAreaPoint(); ui.refreshTicketUi(); notify(m) end,
    ticketClearArea      = function() local _, m = tickets.clearArea(); ui.refreshTicketUi(); notify(m) end,
    ticketSetRadiusM     = function(r) tickets.setRadiusM(r); ui.refreshTicketUi() end,
    ticketGetRadiusM     = function() return tickets.getRadiusM() end,
    ticketToggleScreenshot = function() local on = tickets.toggleScreenshot(); ui.refreshTicketUi(); notify("Скриншот тикета: " .. (on and "ДА" or "НЕТ")) end,
    ticketGetScreenshot  = function() return tickets.getTakeScreenshot() end,
    ticketClearDraft     = function() local _, m = tickets.clearDraft(); ui.clearTicketComment(); ui.refreshTicketUi(); notify(m) end,
    ticketSave           = ticketSaveAction,
    ticketDeleteLast     = function() local _, m = tickets.deleteLastTicket(); ui.refreshTicketUi(); notify(m) end,
})

local function bindKey(keyCode, fieldName)
    RegisterKeyBind(keyCode, function()
        local now = os.clock()
        if (now - (lastKeyAt[fieldName] or 0)) < 0.25 then return end
        lastKeyAt[fieldName] = now
        pending[fieldName] = true
    end)
end

bindKey(config.KeyToggleMenu,    "toggleMenu")
bindKey(config.KeyEraseTarget,   "erase")
bindKey(config.KeyInstantBuild,  "buildAim")
bindKey(config.KeyToggleFly,     "toggleFly")
bindKey(config.KeyInspectTarget, "inspect")
if config.KeyHideHud then
    bindKey(config.KeyHideHud,   "toggleHideHud")
end
if config.KeyTicketPickObject then
    bindKey(config.KeyTicketPickObject, "ticketPickObj")
end
if config.KeyTicketAddPoint then
    bindKey(config.KeyTicketAddPoint,   "ticketAddPt")
end
if config.KeyTicketOpenTab then
    bindKey(config.KeyTicketOpenTab,    "ticketOpenTab")
end
if config.KeyTicketRadiusUp then
    bindKey(config.KeyTicketRadiusUp,   "ticketRadUp")
end
if config.KeyTicketRadiusDown then
    bindKey(config.KeyTicketRadiusDown, "ticketRadDown")
end

if Key and Key.Z and ModifierKey and ModifierKey.CONTROL then
    RegisterKeyBind(Key.Z, { ModifierKey.CONTROL }, function()
        local now = os.clock()
        if (now - (lastKeyAt["undo"] or 0)) < 0.25 then return end
        lastKeyAt["undo"] = now
        pending.undo = true
    end)
end

do
    RegisterKeyBind(Key.ESCAPE, function()
        if not ui.isMenuOpen() then return end
        local now = os.clock()
        if (now - (lastKeyAt["escClose"] or 0)) < 0.20 then return end
        lastKeyAt["escClose"] = now
        pending.escClose = true
    end)
end

log("v1.3 loaded! Press F1 in-game to open RanchDevTools menu.")

local function unlockMouseCursorForAgent(pc)
    if not pc or not pc:IsValid() then return end
    pcall(function()
        local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        if wbl and wbl:IsValid() then
            wbl:SetInputMode_GameAndUIEx(pc, nil, 0, false)
        end
    end)
    pcall(function() pc.bShowMouseCursor = true end)
end

local function applyAgentTestSessionDefaults(pc, pawn, world)
    local sf = io.open(AGENT_SESSION_FLAG, "r")
    if not sf then
        agentSessionAppliedWorld = nil
        return
    end
    local cfgText = sf:read("*a") or ""
    sf:close()
    if not pawn or not isMainCharacter(pawn) or not world or not world:IsValid() then return end
    local wAddr = world:GetAddress()
    if agentSessionAppliedWorld ~= wAddr then
        agentSessionAppliedWorld = wAddr
        if not string.find(cfgText, "invisible=0", 1, true) then
            state.invisible = true
            applyInvisibleToPawn(pawn, true)
        end
        if not string.find(cfgText, "hideHud=0", 1, true) then
            state.hideHud = true
            applyHideHud(pc, world)
        end
        if not string.find(cfgText, "unlockMouse=0", 1, true) then
            unlockMouseCursorForAgent(pc)
            delayOnGameThread(600, function()
                local cpc = select(1, getPlayerContext())
                unlockMouseCursorForAgent(cpc)
            end)
        end
        local applyClearNoon = not string.find(cfgText, "clearNoon=0", 1, true)
        if applyClearNoon then
            setTimeOfDay(1250.0, true)
            setWeather("Clear_Skies", "Ясно", true, 0.0)
            delayOnGameThread(1200, function()
                setTimeOfDay(1250.0, true)
                setWeather("Clear_Skies", "Ясно", true, 0.0)
            end)
        end
        log("Applied agent test session defaults (invisible=" .. tostring(state.invisible) .. ", hideHud=" .. tostring(state.hideHud) .. ", clearNoon=" .. tostring(applyClearNoon) .. ").")
    end
end

_G.RDT_AGENT = {
    setTimeOfDay = setTimeOfDay,
    setWeather   = setWeather,
    setCameraView = function(cx, cy, cz, tx, ty, tz, fov)
        local pc, pawn, world = getPlayerContext()
        if not pc or not world then return false end
        local kml = StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
        local cLoc = { X = cx, Y = cy, Z = cz }
        local tLoc = { X = tx, Y = ty, Z = tz }
        local rot = kml:FindLookAtRotation(cLoc, tLoc)

        if not agentCamActor or not agentCamActor:IsValid() then
            local camCls = StaticFindObject("/Script/Engine.CameraActor")
            if camCls then
                local ok, a = pcall(function() return world:SpawnActor(camCls, cLoc, rot) end)
                if ok and a and a:IsValid() then agentCamActor = a end
            end
        end
        if agentCamActor and agentCamActor:IsValid() then
            pcall(function() agentCamActor:K2_SetActorLocationAndRotation(cLoc, rot, false, {}, true) end)
            pcall(function()
                if fov and agentCamActor.CameraComponent and agentCamActor.CameraComponent:IsValid() then
                    agentCamActor.CameraComponent:SetFieldOfView(fov)
                end
            end)
            pcall(function() pc:SetViewTargetWithBlend(agentCamActor, 0.0, 0, 0.0, false) end)
            return true
        end
        if pawn then
            pcall(function() pawn:K2_SetActorLocation(cLoc, false, {}, true) end)
            pcall(function() pc:SetControlRotation(rot) end)
        end
        return true
    end,
    takeShot = function()
        local pc, _, world = getPlayerContext()
        local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if ksl and world and pc then
            pcall(function() ksl:ExecuteConsoleCommand(world, "Shot", pc) end)
            return true
        end
        return false
    end,
    restoreCamera = function()
        local pc, pawn = getPlayerContext()
        if pc and pawn then
            pcall(function() pc:SetViewTargetWithBlend(pawn, 0.0, 0, 0.0, false) end)
        end
        if agentCamActor and agentCamActor:IsValid() then
            pcall(function() agentCamActor:K2_DestroyActor() end)
        end
        agentCamActor = nil
    end,
}

local function checkAgentAutoLoad()
    local now = os.clock()
    if (now - agentLastCheckAt) < 0.35 then return end
    agentLastCheckAt = now

    local pc0, pawn0, world0 = getPlayerContext()
    pcall(applyAgentTestSessionDefaults, pc0, pawn0, world0)

    -- Always process optional live eval file (works in MainMenu or in-game)
    local evalFile = SCRIPT_DIR .. "agent_eval.lua"
    local ef = io.open(evalFile, "r")
    if ef then
        ef:close()
        local outLines = {}
        _G.RDT_LOG = function(s) outLines[#outLines + 1] = tostring(s) end
        local okE, resE = pcall(dofile, evalFile)
        _G.RDT_LOG = nil
        pcall(os.remove, evalFile)
        if not okE then outLines[#outLines + 1] = "ERR:" .. tostring(resE) end
        if resE ~= nil then outLines[#outLines + 1] = "RET:" .. tostring(resE) end
        local of = io.open(SCRIPT_DIR .. "agent_eval_out.txt", "w")
        if of then of:write(table.concat(outLines, "\n") .. "\n"); of:close() end
    end

    local f = io.open(AGENT_AUTOLOAD_FLAG, "r")
    if not f then
        agentMenuEnteredAt = nil
        agentLoadStage = 0
        agentStageAt = 0.0
        return
    end
    local saveTarget = (f:read("*a") or ""):gsub("^\239\187\191", ""):gsub("^%s+", ""):gsub("%s+$", "")
    f:close()
    if saveTarget == "" then saveTarget = "test2" end

    local pc, pawn, world = getPlayerContext()
    local worldName = ""
    if world and world:IsValid() then
        pcall(function() worldName = tostring(world:GetFullName() or "") end)
    end

    if pawn and isMainCharacter(pawn) and worldName ~= "" and not string.find(string.lower(worldName), "menu", 1, true) then
        local sf = io.open(AGENT_STATUS_FILE, "w")
        if sf then
            sf:write("INGAME:" .. worldName .. "\n")
            sf:close()
        end
        pcall(os.remove, AGENT_AUTOLOAD_FLAG)
        agentMenuEnteredAt = nil
        agentLoadStage = 0
        agentStageAt = 0.0
        log("Agent auto-load complete: INGAME (" .. worldName .. ")")
        return
    end

    if not world or not world:IsValid() then return end
    if not agentMenuEnteredAt then
        agentMenuEnteredAt = now
        agentLoadStage = 0
        agentStageAt = now
        return
    end
    if (now - agentMenuEnteredAt) < 1.8 then return end

    -- Stage 0: Click BT_LoadGame on W_MainMenu_C to populate W_Save_C
    if agentLoadStage == 0 then
        local mm = FindFirstOf("W_MainMenu_C")
        if mm and mm:IsValid() and not isCDO(mm) then
            local ok = pcall(function()
                mm:BndEvt__W_MainMenu_BT_LoadGame_K2Node_ComponentBoundEvent_22_OnButtonPressedEvent__DelegateSignature()
            end)
            if ok then
                agentLoadStage = 1
                agentStageAt = now
                log("Agent auto-load: opened Save screen.")
            end
        end
        return
    end

    -- Stage 1: Wait briefly for ScrollBox_58 children, select matching saveTarget, click YesLoad
    if agentLoadStage == 1 and (now - agentStageAt) >= 0.7 then
        local ws = FindFirstOf("W_Save_C")
        if ws and ws:IsValid() and not isCDO(ws) then
            local sb = ws.ScrollBox_58
            if sb and sb:IsValid() then
                local cnt = 0
                pcall(function() cnt = sb:GetChildrenCount() end)
                local targetLower = string.lower(saveTarget)
                local wantSav = string.sub(targetLower, -4) == ".sav" and targetLower or (targetLower .. ".sav")
                local chosen = nil
                local firstChild = nil
                for i = 0, cnt - 1 do
                    local ch = sb:GetChildAt(i)
                    if ch and ch:IsValid() then
                        if not firstChild then firstChild = ch end
                        local sname = ""
                        pcall(function() sname = string.lower(tostring(ch.SaveName and ch.SaveName:ToString() or "")) end)
                        if sname == wantSav or sname == targetLower then
                            chosen = ch
                            break
                        end
                    end
                end
                chosen = chosen or firstChild
                if chosen and chosen:IsValid() then
                    pcall(function() ws.SelectedWidget = chosen end)
                    local okLoad = pcall(function()
                        ws:BndEvt__W_Save_BT_YesLoadCommon_K2Node_ComponentBoundEvent_0_OnButtonPressed__DelegateSignature()
                    end)
                    if okLoad then
                        agentLoadStage = 2
                        agentStageAt = now
                        log("Agent auto-load: triggered load for save '" .. saveTarget .. "'.")
                    end
                end
            end
        elseif (now - agentStageAt) >= 3.0 then
            agentLoadStage = 0
            agentStageAt = now
        end
    elseif agentLoadStage == 2 and (now - agentStageAt) >= 20.0 then
        local df = io.open(AGENT_MENU_DUMP, "w")
        if df then df:write("LOAD_TIMEOUT world=" .. worldName .. "\n"); df:close() end
        local sf = io.open(AGENT_STATUS_FILE, "w")
        if sf then sf:write("TIMEOUT:" .. worldName .. "\n"); sf:close() end
        pcall(os.remove, AGENT_AUTOLOAD_FLAG)
    end
end

-- Main single-threaded Game-Thread tick (eliminates concurrent Lua VM access)
local function runDevToolsTick()
    if tickInFlight then return end
    pcall(checkAgentAutoLoad)
    local tObjCnt, tPtsCnt = tickets.getDraftCounts()
    local hasTicketPins = tickets.hasOverlayActive()
    local needWork = pending.toggleMenu or pending.escClose or pending.restoreInput
                     or pending.erase or pending.undo or pending.buildAim or pending.toggleFly or pending.inspect
                     or pending.toggleHideHud or pending.ticketPickObj or pending.ticketAddPt or pending.ticketOpenTab
                     or pending.ticketRadUp or pending.ticketRadDown
                     or (hudFlashText ~= "") or hasTicketPins or lastOverlayHadPins
                     or ui.isMenuOpen() or (#pendingAutoBuilds > 0) or state.flyMode or state.freeBuild
                     or state.godMode or state.infAmmo or state.invisible or state.hideHud
                     or (state.speedMult > 1.05) or state.eraserMode
                     or state.hudInspector or (not autoBuildHooked)

    if not needWork then
        lastFlyTickAt = nil
        return
    end

    tickInFlight = true
    pcall(function()
        tryRegisterAutoBuildHook()
        local pc, pawn, world = getPlayerContext()
        if not pc or not world then return end

        if pending.toggleMenu then
            pending.toggleMenu = false
            ui.toggleMenu(pc, world)
        end
        if pending.escClose then
            pending.escClose = false
            if ui.isMenuOpen() then
                ui.setMenuOpen(pc, world, false, true)
            end
        end
        if pending.restoreInput then
            pending.restoreInput = false
            ui.setMenuOpen(pc, world, false, false)
            ui.restoreGameInput(pc, world)
            notify("Фокус и управление игрой восстановлены.")
        end

        if ui.isMenuOpen() then
            ui.pollButtons()
        end

        if pending.erase then
            pending.erase = false
            eraseTarget(false)
        end
        if pending.undo then
            pending.undo = false
            undoLastErase()
        end
        if pending.buildAim then
            pending.buildAim = false
            instantBuildCrosshair()
        end
        if pending.toggleFly then
            pending.toggleFly = false
            toggleFly()
        end
        if pending.inspect then
            pending.inspect = false
            inspectTarget(true)
        end
        if pending.toggleHideHud then
            pending.toggleHideHud = false
            toggleHideHud(true)
        end
        if pending.ticketPickObj then
            pending.ticketPickObj = false
            ticketPickObject()
        end
        if pending.ticketAddPt then
            pending.ticketAddPt = false
            ticketAddPoint()
        end
        if pending.ticketOpenTab then
            pending.ticketOpenTab = false
            if ui.isMenuOpen() then
                ui.setMenuOpen(pc, world, false, false)
            else
                ui.openToTab(pc, world, 8)
            end
        end
        if pending.ticketRadUp then
            pending.ticketRadUp = false
            if not ui.isMenuOpen() and tPtsCnt > 0 then
                local r = tickets.stepRadius(1)
                ui.refreshTicketUi()
                notify(string.format("Радиус области: %.0f м", r))
            end
        end
        if pending.ticketRadDown then
            pending.ticketRadDown = false
            if not ui.isMenuOpen() and tPtsCnt > 0 then
                local r = tickets.stepRadius(-1)
                ui.refreshTicketUi()
                notify(string.format("Радиус области: %.0f м", r))
            end
        end

        -- Process queued auto-builds (only non-preview real placed blueprints)
        local now = os.clock()
        if #pendingAutoBuilds > 0 then
            local keep = {}
            for i = 1, #pendingAutoBuilds do
                local item = pendingAutoBuilds[i]
                if now >= item.runAt then
                    if item.actor and item.actor:IsValid() and not isPreviewBuildPart(item.actor, pawn) then
                        local okD, dest = pcall(function() return item.actor:IsActorBeingDestroyed() end)
                        if not (okD and dest) then
                            pcall(function() item.actor:Build() end)
                        end
                    end
                    if item.addr then autoBuildQueuedAddrs[item.addr] = nil end
                else
                    keep[#keep + 1] = item
                end
            end
            pendingAutoBuilds = keep
        end

        local dt = lastFlyTickAt and math.min(0.08, math.max(0.001, now - lastFlyTickAt)) or 0.02
        lastFlyTickAt = now

        -- Keep movement / freeBuild / god / infAmmo enforced while toggled ON
        if pawn and isMainCharacter(pawn) then
            if state.freeBuild then applyFreeBuildToPawn(pawn) end
            if state.flyMode or state.speedMult > 1.05 then applyMovement(pc, pawn, dt) end
            if state.godMode then
                pcall(function() pawn.CanTakeDamage = false end)
            end
            if state.invisible and (now - lastVisCheck) > 0.25 then
                lastVisCheck = now
                applyInvisibleToPawn(pawn, true)
            end
            if state.infAmmo and (now - lastAmmoCheck) > 0.25 then
                lastAmmoCheck = now
                pcall(function()
                    for _, prop in ipairs({ "MagnumRef", "RifleRef" }) do
                        local gun = pawn[prop]
                        if gun and gun:IsValid() then
                            local maxB = gun.MaxBullets or 6
                            if (gun.CurrentBullets or 0) < maxB then
                                gun.CurrentBullets = maxB
                            end
                        end
                    end
                end)
            end
        end

        if state.hideHud and (now - lastHideHudCheck) > 0.25 then
            lastHideHudCheck = now
            applyHideHud(pc, world)
        end

        if (now - lastHudCheck) >= 0.15 then
            lastHudCheck = now
            updateHudLive()
        end
        local showOverlayNow = hasTicketPins and (not state.hideHud)
        if showOverlayNow or lastOverlayHadPins then
            local geom = showOverlayNow and tickets.getOverlayGeometry(world) or nil
            ui.updateTicketOverlay(pc, world, geom)
            lastOverlayHadPins = showOverlayNow
        end
    end)
    tickInFlight = false
end

if LoopInGameThreadWithDelay then
    LoopInGameThreadWithDelay(25, function()
        runDevToolsTick()
        return false
    end)
else
    local function scheduleNextDevTick()
        ExecuteWithDelay(25, function()
            ExecuteInGameThread(function()
                runDevToolsTick()
                scheduleNextDevTick()
            end)
        end)
    end
    scheduleNextDevTick()
end
