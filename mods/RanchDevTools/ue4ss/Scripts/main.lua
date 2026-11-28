-- RanchDevTools v1.0 for Ranch Simulator (UE 5.7.4 / UE4SS v4.0+)
-- Native UMG + UE4SS Lua modding/testing toolkit.
-- All cheat toggles default to OFF on startup.

local config = require("config")
local catalog = require("catalog")
local ui = require("ui")

local function getScriptDir()
    local info = debug.getinfo(1, "S")
    local src = info and info.source or ""
    if src:sub(1, 1) == "@" then src = src:sub(2) end
    return src:match("^(.*[/\\])") or ""
end

local SCRIPT_DIR = getScriptDir()
local WAYPOINTS_FILE = SCRIPT_DIR .. "waypoints_save.json"
local INSPECTOR_LOG  = SCRIPT_DIR .. "inspector_log.txt"

local function log(msg)
    print("[RanchDevTools] " .. tostring(msg) .. "\n")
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
    speedMult      = 1.0,
    timeScale      = 1.0,
}

local pending = {
    toggleMenu = false,
    erase      = false,
    buildAim   = false,
    toggleFly  = false,
    inspect    = false,
}

local lastKeyAt = {}
local tickInFlight = false
local autoBuildHooked = false
local pendingAutoBuilds = {} -- { { actor = a, runAt = t }, ... }
local origWalkSpeed = nil
local origFlySpeed = nil
local lastHudCheck = 0
local lastAmmoCheck = 0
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

-- ============================================================================
-- LINE TRACE UNDER CROSSHAIR (UE 5.7 FHitResult)
-- ============================================================================
local function traceUnderCrosshair(maxDist)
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

    local hitRes = {}
    local zeroCol = { R = 0, G = 0, B = 0, A = 0 }
    local okTrace, wasHit = pcall(function()
        return ksl:LineTraceSingle(
            world,
            startLoc,
            endLoc,
            0,      -- ETraceTypeQuery::TraceTypeQuery1 (Visibility)
            false,  -- bTraceComplex
            ignoreList,
            0,      -- EDrawDebugTrace::None
            hitRes,
            true,
            zeroCol,
            zeroCol,
            0.0
        )
    end)

    if not okTrace or not wasHit then return nil end

    local hitActor = nil
    pcall(function()
        if hitRes.HitObjectHandle and hitRes.HitObjectHandle.ReferenceObject then
            local a = hitRes.HitObjectHandle.ReferenceObject:Get()
            if a and a:IsValid() then hitActor = a end
        end
    end)

    local impact = hitRes.ImpactPoint or hitRes.Location or endLoc
    local dx = impact.X - startLoc.X
    local dy = impact.Y - startLoc.Y
    local dz = impact.Z - startLoc.Z
    local distCm = math.sqrt(dx * dx + dy * dy + dz * dz)

    return {
        actor    = hitActor,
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

local function instantBuildCrosshair()
    local hit = traceUnderCrosshair(config.BuildTraceDist)
    if not hit or not hit.actor then
        notify("Нет цели под прицелом.")
        return
    end
    local a = hit.actor
    local ok = false
    if isPrebuildActor(a) then
        ok = pcall(function() a:Build() end)
    else
        ok = pcall(function() a:Build() end)
    end
    if ok then
        notify("Достроен объект: " .. shortClassName(a))
    else
        notify("Объект под прицелом не является чертежом (" .. shortClassName(a) .. ")")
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
        if a and a:IsValid() and not isCDO(a) and not a:IsActorBeingDestroyed() then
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
    notify(string.format("Достроено чертежей в радиусе 50 м: %d", count))
end

local function tryRegisterAutoBuildHook()
    if autoBuildHooked then return end
    local cls = StaticFindObject("/Game/PlayerBuildingSystemV2/Blueprints/BuildParts/BP_MasterPrebuildPart.BP_MasterPrebuildPart_C")
    if not cls or not cls:IsValid() then return end
    local ok = pcall(function()
        RegisterHook("/Game/PlayerBuildingSystemV2/Blueprints/BuildParts/BP_MasterPrebuildPart.BP_MasterPrebuildPart_C:ReceiveBeginPlay", function(ctx)
            if not state.autoBuild then return end
            local selfActor = ctx and ctx:get()
            if selfActor and selfActor:IsValid() and not isCDO(selfActor) then
                pendingAutoBuilds[#pendingAutoBuilds + 1] = { actor = selfActor, runAt = os.clock() + 0.20 }
            end
        end)
    end)
    if ok then
        autoBuildHooked = true
        log("Hooked BP_MasterPrebuildPart_C:ReceiveBeginPlay for optional AutoInstantBuild")
    end
end

-- ============================================================================
-- 2. ERASER SYSTEM (F2) WITH HARD WORLD PROTECTION
-- ============================================================================
local function classifyAndCheckErase(actor)
    if not actor or not actor:IsValid() or isCDO(actor) or actor:IsActorBeingDestroyed() then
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
    if destroyActorSafe(pawn, hit.actor) then
        notify(string.format("Удалено (%s): %s", reason, cname))
    else
        notify("Не удалось удалить: " .. cname)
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

    local dist = item.dist or 250.0
    local count = qty or 1
    local spawned = 0
    for i = 1, count do
        local sideOffset = (i - 1 - (count - 1) * 0.5) * 95.0
        local loc = {
            X = baseLoc.X + fx * dist + rx * sideOffset,
            Y = baseLoc.Y + fy * dist + ry * sideOffset,
            Z = baseLoc.Z + 80.0,
        }
        local rot = { Pitch = 0.0, Yaw = yaw + 180.0, Roll = 0.0 }
        local okS, actor = pcall(function() return world:SpawnActor(cls, loc, rot) end)
        if okS and actor and actor:IsValid() then
            spawned = spawned + 1
        end
    end
    notify(string.format("Заспавнено %s x%d (успешно %d)", item.name, count, spawned))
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

local function setTimeOfDay(todVal)
    local sky = FindFirstOf("Ultra_Dynamic_Sky_Ranch_C")
    if not sky or not sky:IsValid() then
        notify("Ultra_Dynamic_Sky_Ranch не найден.")
        return
    end
    local ok = pcall(function() sky:I_UltraSky_SetDayTime(todVal) end)
    if ok then
        notify("Время установлено: " .. tostring(todVal))
    else
        notify("Ошибка смены времени суток.")
    end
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

local function setWeather(presetName, displayLabel)
    local weather = FindFirstOf("Ultra_Dynamic_Weather_Ranch_C")
    if not weather or not weather:IsValid() then
        weather = FindFirstOf("Ultra_Dynamic_Weather_C")
    end
    if not weather or not weather:IsValid() then
        notify("Ultra_Dynamic_Weather не найден.")
        return
    end
    local presetPath = "/Game/UltraDynamicSky/Blueprints/Weather_Effects/Weather_Presets/" .. presetName .. "." .. presetName
    local preset = loadAssetBlocking(presetPath)
    if not preset or not preset:IsValid() then
        notify("Пресет погоды не найден: " .. presetName)
        return
    end
    local ok = pcall(function()
        weather["Change Weather"](weather, preset, 2.0, false)
    end)
    notify(ok and ("Погода: " .. displayLabel) or "Ошибка смены погоды")
end

-- ============================================================================
-- 5. PLAYER, MOVEMENT, TELEPORTS & VEHICLES
-- ============================================================================
local function applyMovement(pawn)
    if not isMainCharacter(pawn) then return end
    pcall(function()
        local cmc = pawn.CharacterMovement
        if not cmc or not cmc:IsValid() then return end
        if origWalkSpeed == nil then origWalkSpeed = cmc.MaxWalkSpeed end
        if origFlySpeed == nil then origFlySpeed = cmc.MaxFlySpeed end

        if state.speedMult > 1.05 then
            cmc.MaxWalkSpeed = (origWalkSpeed or 600.0) * state.speedMult
        elseif origWalkSpeed ~= nil then
            cmc.MaxWalkSpeed = origWalkSpeed
        end

        if state.flyMode then
            cmc.MaxFlySpeed = 1400.0 * state.speedMult
            cmc.BrakingDecelerationFlying = 4000.0
            cmc:SetMovementMode(5, 0) -- MOVE_Flying
            pawn:SetActorEnableCollision(false)
        end
    end)
end

local function toggleFly()
    local _, pawn = getPlayerContext()
    if not isMainCharacter(pawn) then
        notify("Полёт работает только пешком (вне транспорта).")
        return
    end
    state.flyMode = not state.flyMode
    pcall(function()
        local cmc = pawn.CharacterMovement
        if state.flyMode then
            applyMovement(pawn)
        else
            pawn:SetActorEnableCollision(true)
            if cmc and cmc:IsValid() then
                cmc:SetMovementMode(1, 0) -- MOVE_Walking
                if origFlySpeed ~= nil then cmc.MaxFlySpeed = origFlySpeed end
            end
        end
    end)
    notify("Полёт / NoClip (F4): " .. (state.flyMode and "ВКЛ" or "ВЫКЛ"))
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

local function setSpeedMult(mult)
    state.speedMult = mult
    local _, pawn = getPlayerContext()
    applyMovement(pawn)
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
    local hit = traceUnderCrosshair(config.InspectTraceDist)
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
    local summary = string.format(
        "Класс: %s\nПолный класс: %s\nОбъект: %s\nДистанция: %.1f м | Ластик: %s\nXYZ: %.1f, %.1f, %.1f\nRot: P=%.1f Y=%.1f R=%.1f",
        clsName, fullCls, objName, hit.distM,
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

local function updateHudLive()
    local badges = {}
    if state.eraserMode then badges[#badges + 1] = "[ЛАСТИК: F2]" end
    if state.freeBuild  then badges[#badges + 1] = "[БЕСПЛ. СТРОЙКА]" end
    if state.autoBuild  then badges[#badges + 1] = "[АВТО-СТРОЙКА]" end
    if state.flyMode    then badges[#badges + 1] = "[ПОЛЁТ: F4]" end
    if state.godMode    then badges[#badges + 1] = "[GOD]" end
    if state.infAmmo    then badges[#badges + 1] = "[БЕСК. ПАТРОНЫ]" end
    if math.abs(state.timeScale - 1.0) > 0.05 then
        badges[#badges + 1] = string.format("[TIME %.1fx]", state.timeScale)
    end
    if state.speedMult > 1.05 then
        badges[#badges + 1] = string.format("[SPEED %.1fx]", state.speedMult)
    end
    if state.hudInspector then badges[#badges + 1] = "[ИНСПЕКТОР]" end

    local showHud = (#badges > 0) and (not ui.isMenuOpen())
    if not showHud then
        ui.updateHud("", "", false)
        return
    end

    local targetLine = ""
    if state.eraserMode or state.hudInspector then
        local hit = traceUnderCrosshair(config.EraserTraceDist)
        if hit and hit.actor then
            local cname = shortClassName(hit.actor)
            local okErase, reason = classifyAndCheckErase(hit.actor)
            if state.eraserMode then
                targetLine = string.format("Цель: %s (%.1f м) [%s]", cname, hit.distM, okErase and ("F2 УДАЛИТЬ: " .. reason) or reason)
            else
                local loc = hit.actor:K2_GetActorLocation()
                targetLine = string.format("%s (%.1f м) | XYZ: %.0f, %.0f, %.0f", cname, hit.distM, loc.X, loc.Y, loc.Z)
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
    cleanupLooseItems    = cleanupLooseItems,
    spawnItem            = spawnItem,
    addMoney             = addMoney,
    setTimeOfDay         = setTimeOfDay,
    skipDay              = skipDay,
    setTimeScale         = setTimeScale,
    setWeather           = setWeather,
    toggleFly            = toggleFly,
    toggleGod            = toggleGod,
    toggleInfAmmo        = toggleInfAmmo,
    setSpeedMult         = setSpeedMult,
    teleportToCrosshair  = teleportToCrosshair,
    teleportLandmark     = teleportLandmark,
    saveCustomWaypoint   = saveCustomWaypoint,
    loadCustomWaypoint   = loadCustomWaypoint,
    refuelNearestVehicle = refuelNearestVehicle,
    toggleHudInspector   = function()
        state.hudInspector = not state.hudInspector
        notify("HUD-инспектор: " .. (state.hudInspector and "ВКЛ" or "ВЫКЛ"))
    end,
    inspectTarget        = inspectTarget,
})

local function bindKey(keyCode, fieldName)
    local registerKey = RegisterKeyBindAsync or RegisterKeyBind
    registerKey(keyCode, function()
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

log("v1.0 loaded! Press F1 in-game to open RanchDevTools menu.")

-- Main lightweight async loop (polls buttons at ~25ms when menu open, updates HUD/movement at ~150ms)
LoopAsync(25, function()
    if tickInFlight then return false end
    local needWork = pending.toggleMenu or pending.erase or pending.buildAim or pending.toggleFly or pending.inspect
                     or ui.isMenuOpen() or (#pendingAutoBuilds > 0) or state.flyMode or state.freeBuild
                     or state.godMode or state.infAmmo or (state.speedMult > 1.05) or state.eraserMode
                     or state.hudInspector or (not autoBuildHooked)

    if not needWork then return false end

    tickInFlight = true
    ExecuteInGameThread(function()
        pcall(function()
            tryRegisterAutoBuildHook()
            local pc, pawn, world = getPlayerContext()
            if not pc or not world then return end

            if pending.toggleMenu then
                pending.toggleMenu = false
                ui.toggleMenu(pc, world)
            end

            if ui.isMenuOpen() then
                ui.pollButtons()
            end

            if pending.erase then
                pending.erase = false
                eraseTarget(false)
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

            -- Process queued auto-builds
            local now = os.clock()
            if #pendingAutoBuilds > 0 then
                local keep = {}
                for i = 1, #pendingAutoBuilds do
                    local item = pendingAutoBuilds[i]
                    if now >= item.runAt then
                        if item.actor and item.actor:IsValid() and not item.actor:IsActorBeingDestroyed() then
                            pcall(function() item.actor:Build() end)
                        end
                    else
                        keep[#keep + 1] = item
                    end
                end
                pendingAutoBuilds = keep
            end

            -- Keep movement / freeBuild / god / infAmmo enforced while toggled ON
            if pawn and isMainCharacter(pawn) then
                if state.freeBuild then applyFreeBuildToPawn(pawn) end
                if state.flyMode or state.speedMult > 1.05 then applyMovement(pawn) end
                if state.godMode then
                    pcall(function() pawn.CanTakeDamage = false end)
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

            if (now - lastHudCheck) >= 0.15 then
                lastHudCheck = now
                updateHudLive()
            end
        end)
        tickInFlight = false
    end)

    return false
end)
