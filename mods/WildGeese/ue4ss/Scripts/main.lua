-- WildGeese v1.5 (Smooth 60FPS 3D Flying Wild Geese + Accurate Aim + Real Physics Ground Landing + Native [R] HUD Prompt!)
-- Requires WildGeese_P.pak/.ucas/.utoc in Content\Paks\~mods\
--   - Smooth 60 FPS (16ms) flight & articulated flapping/gliding animation (zero stutter!).
--   - Tight realistic hitbox (~65cm) — you must genuinely aim and hit the goose with Rifle (4) or Revolver (3)!
--   - Shot geese fold their wings, tumble down, and STAY ON THE GROUND as a 3D goose carcass.
--   - Walk up to a downed goose (within 3m) and press/hold R (~0.8s) to butcher it into real BP_ChickenMeat!
--   - Press F10 anytime on Host to send a test V-flock flying across the sky ahead of you.

local config = require("config")

local BODY_MESH_PATH  = "/Game/Mods/WildGeese/SM_Goose_Body.SM_Goose_Body"
local WINGL_MESH_PATH = "/Game/Mods/WildGeese/SM_Goose_WingL.SM_Goose_WingL"
local WINGR_MESH_PATH = "/Game/Mods/WildGeese/SM_Goose_WingR.SM_Goose_WingR"
local MEAT_CLASS_PATH = "/Game/CoreFiles/Blueprints/Actors/BP_ChickenMeat.BP_ChickenMeat_C"

local tickInFlight = false
local pendingManualFlock = false
local pendingShotCheck = false
local pendingButcherStart = false
local shotHookRegistered = false
local nextFlockAt = 0.0
local lastTickClock = 0.0
local smoothDt = 0.016

-- Active geese (states: "flying" | "falling" | "landed")
local activeGeese = {}

-- Active R-butcher progress & native HUD prompt state
local activeButcher = nil
local hudPromptShown = false

math.randomseed(os.time() + 1337)

local function log(msg)
    if config.VerboseLog then
        print("[WildGeese] " .. msg .. "\n")
    end
end

local function isCDO(obj)
    local full = obj:GetFullName()
    if not full then return true end
    return string.find(full, "Default__", 1, true) ~= nil
end

local function rollNextFlockDelay()
    local minS = config.FlockMinIntervalSec or 210.0
    local maxS = config.FlockMaxIntervalSec or 360.0
    if maxS < minS then maxS = minS end
    return minS + math.random() * (maxS - minS)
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

local function collectAllActivePlayers()
    local players = {}
    local seen = {}
    local pcs = FindAllOf("PlayerController")
    if pcs then
        for i = 1, #pcs do
            local pc = pcs[i]
            if pc and pc:IsValid() and not isCDO(pc) then
                local okP, pawn = pcall(function() return pc:K2_GetPawn() end)
                if okP and pawn and pawn:IsValid() and not pawn:IsActorBeingDestroyed() then
                    local addr = pawn:GetAddress()
                    if not seen[addr] then
                        local cls = pawn:GetClass()
                        local fn = (cls and cls:IsValid()) and (cls:GetFullName() or "") or ""
                        local isOnFoot = string.find(fn, "MainCharacter", 1, true) ~= nil
                        local isCar = (string.find(fn, "Vehicle", 1, true) ~= nil) or (string.find(fn, "BP_AV_", 1, true) ~= nil)
                        if isOnFoot or isCar then
                            local okL, loc = pcall(function() return pawn:K2_GetActorLocation() end)
                            if okL and loc then
                                seen[addr] = true
                                local yawDeg = 0.0
                                pcall(function()
                                    local r = pc:GetControlRotation()
                                    if r and type(r.Yaw) == "number" then yawDeg = r.Yaw end
                                end)
                                players[#players + 1] = { pc = pc, pawn = pawn, loc = loc, yawDeg = yawDeg, isOnFoot = isOnFoot }
                            end
                        end
                    end
                end
            end
        end
    end
    return players
end

local function spawnPartMeshActor(world, smActorCls, meshAsset, loc, rot, scaleVal)
    local actor = nil
    pcall(function()
        local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        local kml = StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
        if gs and gs:IsValid() and kml and kml:IsValid() then
            local xform = kml:MakeTransform(loc, rot, { X = scaleVal, Y = scaleVal, Z = scaleVal })
            local def = gs:BeginDeferredActorSpawnFromClass(world, smActorCls, xform, 1, CreateInvalidObject(), 0)
            if def and def:IsValid() then
                local fin = gs:FinishSpawningActor(def, xform, 0)
                actor = (fin and fin:IsValid()) and fin or def
            end
        end
    end)
    if not actor or not actor:IsValid() then
        local okSp, a = pcall(function() return world:SpawnActor(smActorCls, loc, rot) end)
        if okSp and a and a:IsValid() then actor = a end
    end
    if not actor or not actor:IsValid() then return nil end

    pcall(function() actor:SetReplicates(true) end)
    pcall(function() actor:SetReplicateMovement(true) end)
    pcall(function() actor:SetActorEnableCollision(false) end)
    pcall(function() actor:SetActorScale3D({ X = scaleVal, Y = scaleVal, Z = scaleVal }) end)

    pcall(function()
        local smc = actor.StaticMeshComponent
        if smc and smc:IsValid() then
            pcall(function() smc:SetMobility(2) end)
            pcall(function() smc:SetCollisionEnabled(0) end)
            pcall(function() smc:SetStaticMesh(meshAsset) end)
            pcall(function() smc:SetCastShadow(true) end)
        end
    end)
    return actor
end

local function spawnGooseFlock(now, manualTrigger)
    if #activeGeese >= (config.MaxActiveGeese or 8) then return end

    local players = collectAllActivePlayers()
    if #players == 0 then return end

    local okAuth, hasAuth = pcall(function() return players[1].pawn:HasAuthority() end)
    if okAuth and not hasAuth then return end

    local world = players[1].pawn:GetWorld()
    if not world or not world:IsValid() then return end

    local bodyMesh  = loadAssetBlocking(BODY_MESH_PATH)
    local wingLMesh = loadAssetBlocking(WINGL_MESH_PATH)
    local wingRMesh = loadAssetBlocking(WINGR_MESH_PATH)
    if not bodyMesh or not wingLMesh or not wingRMesh then
        log("WARNING: WildGeese_P.pak meshes not found! Make sure WildGeese_P.* is in Content\\Paks\\~mods\\")
        nextFlockAt = now + 60.0
        return
    end

    local smActorCls = StaticFindObject("/Script/Engine.StaticMeshActor")
    if not smActorCls or not smActorCls:IsValid() then return end

    local anchor = manualTrigger and players[1] or players[math.random(1, #players)]
    local pLoc = anchor.loc

    local minAlt = config.MinAltitudeCm or 2400.0
    local maxAlt = config.MaxAltitudeCm or 4200.0
    local alt = minAlt + math.random() * (maxAlt - minAlt)
    local speed = config.FlightSpeedCm or 1050.0
    local scale = config.GooseScale or 1.15

    local flyDirRad
    local startX, startY
    if manualTrigger then
        local camRad = anchor.yawDeg * (math.pi / 180.0)
        local targetX = pLoc.X + math.cos(camRad) * 5500.0
        local targetY = pLoc.Y + math.sin(camRad) * 5500.0
        flyDirRad = camRad + (math.pi * 0.5)
        startX = targetX - math.cos(flyDirRad) * 6500.0
        startY = targetY - math.sin(flyDirRad) * 6500.0
    else
        local approachRad = math.random() * math.pi * 2.0
        local startDist = 14500.0 + math.random() * 3500.0
        startX = pLoc.X + math.cos(approachRad) * startDist
        startY = pLoc.Y + math.sin(approachRad) * startDist
        local sideOffset = (math.random() - 0.5) * 6000.0
        local perpRad = approachRad + (math.pi * 0.5)
        local passX = pLoc.X + math.cos(perpRad) * sideOffset
        local passY = pLoc.Y + math.sin(perpRad) * sideOffset
        flyDirRad = math.atan(passY - startY, passX - startX)
    end

    local flyYawDeg = flyDirRad * (180.0 / math.pi)
    local fwdX = math.cos(flyDirRad)
    local fwdY = math.sin(flyDirRad)
    local rightX = -fwdY
    local rightY = fwdX

    local minSz = config.FlockMinSize or 3
    local maxSz = config.FlockMaxSize or 5
    local flockSize = math.min(math.random(minSz, maxSz), (config.MaxActiveGeese or 8) - #activeGeese)
    local spawned = 0

    for i = 1, flockSize do
        local rank = math.floor(i / 2)
        local side = (i == 1) and 0 or ((i % 2 == 0) and -1 or 1)
        local backOff = -rank * 340.0 + (math.random() - 0.5) * 60.0
        local sideOff = side * rank * 320.0 + (math.random() - 0.5) * 60.0
        local zOff    = (math.random() - 0.5) * 180.0

        local gx = startX + fwdX * backOff + rightX * sideOff
        local gy = startY + fwdY * backOff + rightY * sideOff
        local gz = pLoc.Z + alt + zOff

        local spawnLoc = { X = gx, Y = gy, Z = gz }
        local spawnRot = { Pitch = 0.0, Yaw = flyYawDeg, Roll = 0.0 }

        local bodyA  = spawnPartMeshActor(world, smActorCls, bodyMesh,  spawnLoc, spawnRot, scale)
        local wingLA = spawnPartMeshActor(world, smActorCls, wingLMesh, spawnLoc, spawnRot, scale)
        local wingRA = spawnPartMeshActor(world, smActorCls, wingRMesh, spawnLoc, spawnRot, scale)

        if bodyA and wingLA and wingRA then
            pcall(function()
                wingLA:K2_AttachToActor(bodyA, FName("None"), 0, 0, 0, false)
                wingLA:K2_SetActorRelativeLocation({ X = 4.0, Y = -10.0, Z = 2.5 }, false, {}, false)
                wingLA:K2_SetActorRelativeRotation({ Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }, false, {}, false)
            end)
            pcall(function()
                wingRA:K2_AttachToActor(bodyA, FName("None"), 0, 0, 0, false)
                wingRA:K2_SetActorRelativeLocation({ X = 4.0, Y = 10.0, Z = 2.5 }, false, {}, false)
                wingRA:K2_SetActorRelativeRotation({ Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }, false, {}, false)
            end)

            activeGeese[#activeGeese + 1] = {
                bodyAddr = bodyA:GetAddress(),
                wingLAddr = wingLA:GetAddress(),
                wingRAddr = wingRA:GetAddress(),
                x = gx, y = gy, z = gz,
                vx = fwdX * speed, vy = fwdY * speed, vz = 0.0,
                yaw = flyYawDeg,
                groundZ = pLoc.Z,
                phase = math.random() * 6.28,
                flapRate = 7.8 + math.random() * 1.4,
                glideOffset = math.random() * 10.0,
                wingAngleCur = 0.0,
                state = "flying",
                spinRoll = 0.0,
                spinPitch = 0.0,
                bornAt = now,
                landedAt = nil,
            }
            spawned = spawned + 1
        else
            if bodyA and bodyA:IsValid() then pcall(function() bodyA:K2_DestroyActor() end) end
            if wingLA and wingLA:IsValid() then pcall(function() wingLA:K2_DestroyActor() end) end
            if wingRA and wingRA:IsValid() then pcall(function() wingRA:K2_DestroyActor() end) end
        end
    end

    nextFlockAt = now + rollNextFlockDelay()
    if spawned > 0 then
        log(string.format("Spawned Wild Goose V-flock of %d at alt=%.0fm (heading %.0f deg)%s!",
            spawned, alt / 100.0, flyYawDeg, manualTrigger and " [F10]" or ""))
    end
end

local function spawnGooseMeatAt(world, x, y, z)
    local meatCls = loadClassBlocking(MEAT_CLASS_PATH)
    if not meatCls or not meatCls:IsValid() then
        log("WARNING: Could not load BP_ChickenMeat_C for goose drop!")
        return
    end
    local count = config.MeatPerGoose or 1
    for _ = 1, count do
        local loc = {
            X = x + (math.random() - 0.5) * 35.0,
            Y = y + (math.random() - 0.5) * 35.0,
            Z = z + 35.0,
        }
        local rot = { Pitch = 0.0, Yaw = math.random() * 360.0, Roll = 0.0 }
        local meat = nil
        pcall(function()
            local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
            local kml = StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
            if gs and gs:IsValid() and kml and kml:IsValid() then
                local xf = kml:MakeTransform(loc, rot, { X = 1.0, Y = 1.0, Z = 1.0 })
                local def = gs:BeginDeferredActorSpawnFromClass(world, meatCls, xf, 2, CreateInvalidObject(), 0)
                if def and def:IsValid() then
                    local fin = gs:FinishSpawningActor(def, xf, 0)
                    meat = (fin and fin:IsValid()) and fin or def
                end
            end
        end)
        if not meat or not meat:IsValid() then
            pcall(function() meat = world:SpawnActor(meatCls, loc, rot) end)
        end
        if meat and meat:IsValid() then
            pcall(function() meat:SetReplicates(true) end)
            pcall(function() meat:SetReplicateMovement(true) end)
        end
    end
    log(string.format("Butchered downed Wild Goose (R) -> spawned %dx BP_ChickenMeat!", count))
end

-- Accurate crosshair check: requires genuinely aiming at the goose (~65cm radius!)
local function checkShotAgainstGeese()
    if #activeGeese == 0 then return end

    local pc = FindFirstOf("PlayerController")
    if not pc or not pc:IsValid() then return end

    local eyeLoc, aimDir = nil, nil
    pcall(function()
        local cm = pc.PlayerCameraManager
        if cm and cm:IsValid() then
            eyeLoc = cm:GetCameraLocation()
            local rot = cm:GetCameraRotation()
            if rot then
                local pr = rot.Pitch * (math.pi / 180.0)
                local yr = rot.Yaw * (math.pi / 180.0)
                local cp = math.cos(pr)
                aimDir = { X = cp * math.cos(yr), Y = cp * math.sin(yr), Z = math.sin(pr) }
            end
        end
    end)
    if not eyeLoc or not aimDir then return end

    local maxRange = config.MaxShotRangeCm or 24000.0
    local hitRad   = config.HitRadiusCm or 65.0
    local angMarg  = config.HitAngularMargin or 0.004

    local bestIdx, bestT = nil, maxRange
    for i = 1, #activeGeese do
        local g = activeGeese[i]
        if g.state == "flying" then
            local dx = g.x - eyeLoc.X
            local dy = g.y - eyeLoc.Y
            local dz = g.z - eyeLoc.Z
            local t = dx * aimDir.X + dy * aimDir.Y + dz * aimDir.Z
            if t > 250.0 and t < bestT then
                local px = dx - aimDir.X * t
                local py = dy - aimDir.Y * t
                local pz = dz - aimDir.Z * t
                local perpSq = px * px + py * py + pz * pz
                local effRad = hitRad + (t * angMarg)
                if perpSq <= (effRad * effRad) then
                    bestT = t
                    bestIdx = i
                end
            end
        end
    end

    if bestIdx then
        local g = activeGeese[bestIdx]
        g.state = "falling"
        g.fallStartAt = os.clock()
        g.physEnabled = false
        g.vx = g.vx * 0.40
        g.vy = g.vy * 0.40
        g.vz = -160.0
        log(string.format("DIRECT HIT on flying Wild Goose at %.1fm! Falling with real terrain physics...", bestT / 100.0))
    end
end

local function setGooseHudPrompt(pc, show)
    if show == hudPromptShown then return end
    hudPromptShown = show
    if not pc or not pc:IsValid() then return end
    pcall(function()
        local hud = pc:GetHUD()
        if hud and hud:IsValid() then
            -- AimHUD2 WidgetIndex 4 = native [R] Reload/Butcher key icon! KeyState 1 = Press
            if show then
                hud:DisplayAdditionalWidget(4, true, FText("Butcher Goose"), 1)
            else
                hud:DisplayAdditionalWidget(4, false, FText(""), 0)
            end
        end
    end)
end

-- Check if any on-foot player is near a downed ("landed") goose carcass -> show native [R] HUD prompt & butcher on R!
local function updateButchering(now, smMap, players, world)
    local butcherRangeSq = (config.ButcherRangeCm or 350.0) ^ 2
    local holdDuration = 0.55

    local onFootPlayer = nil
    for i = 1, #players do
        if players[i].isOnFoot then
            onFootPlayer = players[i]
            break
        end
    end
    if not onFootPlayer then
        if hudPromptShown then
            local pc = FindFirstOf("PlayerController")
            setGooseHudPrompt(pc, false)
        end
        activeButcher = nil
        pendingButcherStart = false
        return
    end

    local pLoc = onFootPlayer.loc

    -- Find nearest landed goose carcass within range
    local bestIdx, bestDSq = nil, butcherRangeSq
    for i = 1, #activeGeese do
        local g = activeGeese[i]
        if g.state == "landed" then
            local dx = g.x - pLoc.X
            local dy = g.y - pLoc.Y
            local dz = math.abs(g.z - pLoc.Z)
            local dSq = dx * dx + dy * dy
            if dz < 250.0 and dSq < bestDSq then
                bestDSq = dSq
                bestIdx = i
            end
        end
    end

    -- Show / hide native [R] Butcher Goose prompt on AimHUD2!
    setGooseHudPrompt(onFootPlayer.pc, bestIdx ~= nil)

    -- Start butchering on R press near a landed goose carcass
    if pendingButcherStart then
        pendingButcherStart = false
        if bestIdx then
            local targetG = activeGeese[bestIdx]
            if not activeButcher or activeButcher.bodyAddr ~= targetG.bodyAddr then
                activeButcher = { bodyAddr = targetG.bodyAddr, startedAt = now }
                log(string.format("Butchering downed Wild Goose (R) at dist=%.1fm...", math.sqrt(bestDSq) / 100.0))
            end
        end
    end

    if not activeButcher then return end

    local targetG = nil
    for i = 1, #activeGeese do
        if activeGeese[i].bodyAddr == activeButcher.bodyAddr and activeGeese[i].state == "landed" then
            targetG = activeGeese[i]
            break
        end
    end
    if not targetG then
        activeButcher = nil
        return
    end

    local dx = targetG.x - pLoc.X
    local dy = targetG.y - pLoc.Y
    local dz = math.abs(targetG.z - pLoc.Z)
    if dz > 260.0 or (dx * dx + dy * dy) > (butcherRangeSq * 1.4) then
        activeButcher = nil
        return
    end

    if (now - activeButcher.startedAt) >= holdDuration then
        activeButcher = nil
        setGooseHudPrompt(onFootPlayer.pc, false)
        if world and world:IsValid() then
            spawnGooseMeatAt(world, targetG.x, targetG.y, targetG.z)
        end
        local bodyA  = smMap[targetG.bodyAddr]
        local wingLA = smMap[targetG.wingLAddr]
        local wingRA = smMap[targetG.wingRAddr]
        if wingLA and wingLA:IsValid() then pcall(function() wingLA:K2_DestroyActor() end) end
        if wingRA and wingRA:IsValid() then pcall(function() wingRA:K2_DestroyActor() end) end
        if bodyA  and bodyA:IsValid()  then pcall(function() bodyA:K2_DestroyActor() end) end
        targetG.state = "butchered"
    end
end

local function updateActiveGeese(now, dt)
    if #activeGeese == 0 then return end

    local players = collectAllActivePlayers()
    local world = (#players > 0) and players[1].pawn:GetWorld() or nil

    -- Check if we actually need StaticMeshActor handles this tick (flying/falling or active R-butcher)
    local smMap = {}
    local allSM = FindAllOf("StaticMeshActor")
    if allSM then
        for i = 1, #allSM do
            local a = allSM[i]
            if a and a:IsValid() and not a:IsActorBeingDestroyed() then
                smMap[a:GetAddress()] = a
            end
        end
    end

    -- Handle holding R near a landed goose carcass to butcher it into BP_ChickenMeat!
    updateButchering(now, smMap, players, world)

    local remaining = {}
    local despawnDistSq = 32000.0 * 32000.0
    local carcassLife = config.CarcassLifetimeSec or 300.0

    for i = 1, #activeGeese do
        local g = activeGeese[i]
        if g.state == "butchered" then
            -- Already butchered & destroyed cleanly
        else
            local bodyA  = smMap[g.bodyAddr]
            local wingLA = smMap[g.wingLAddr]
            local wingRA = smMap[g.wingRAddr]
            local destroyThis = false

            if not bodyA or not bodyA:IsValid() then
                destroyThis = true
            elseif g.state == "flying" then
                if (now - g.bornAt) > 95.0 then
                    destroyThis = true
                else
                    g.x = g.x + g.vx * dt
                    g.y = g.y + g.vy * dt
                    g.phase = g.phase + g.flapRate * dt

                    local cycle = (now + g.glideOffset) % 7.7
                    local targetWingAngle
                    local bobZ = 0.0
                    if cycle < 5.5 then
                        targetWingAngle = math.sin(g.phase) * 38.0
                        bobZ = -math.sin(g.phase) * 11.0
                    else
                        targetWingAngle = 10.0 -- smooth glide
                    end
                    -- Smooth lerp between flapping & gliding so wing transition never snaps!
                    g.wingAngleCur = g.wingAngleCur + (targetWingAngle - g.wingAngleCur) * math.min(1.0, dt * 16.0)

                    pcall(function()
                        bodyA:K2_SetActorLocationAndRotation(
                            { X = g.x, Y = g.y, Z = g.z + bobZ },
                            { Pitch = 0.0, Yaw = g.yaw, Roll = 0.0 },
                            false, {}, true
                        )
                    end)
                    if wingLA and wingLA:IsValid() then
                        pcall(function()
                            wingLA:K2_SetActorRelativeRotation({ Pitch = 0.0, Yaw = 0.0, Roll = g.wingAngleCur }, false, {}, false)
                        end)
                    end
                    if wingRA and wingRA:IsValid() then
                        pcall(function()
                            wingRA:K2_SetActorRelativeRotation({ Pitch = 0.0, Yaw = 0.0, Roll = -g.wingAngleCur }, false, {}, false)
                        end)
                    end

                    if #players > 0 and (now - g.bornAt) > 12.0 then
                        local minDSq = 1e18
                        for p = 1, #players do
                            local dx = g.x - players[p].loc.X
                            local dy = g.y - players[p].loc.Y
                            local dSq = dx * dx + dy * dy
                            if dSq < minDSq then minDSq = dSq end
                        end
                        if minDSq > despawnDistSq then
                            destroyThis = true
                        end
                    end
                end
            elseif g.state == "falling" then
                local smc = bodyA.StaticMeshComponent
                local fallElapsed = now - (g.fallStartAt or now)

                -- Enable real UE5 Chaos gravity on the goose body (collides ONLY with WorldStatic terrain -> passes right through bushes/grass and lands flush on ANY hill or valley!)
                if not g.physEnabled and smc and smc:IsValid() then
                    g.physEnabled = true
                    pcall(function() bodyA:SetActorEnableCollision(true) end)
                    pcall(function()
                        smc:SetMobility(2)
                        smc:SetCollisionEnabled(3) -- QueryAndPhysics
                        smc:SetCollisionResponseToAllChannels(0) -- Ignore bushes/foliage/triggers/players
                        smc:SetCollisionResponseToChannel(0, 2)  -- Block ONLY ECC_WorldStatic (Landscape/Roads/Ground!)
                        smc:SetEnableGravity(true)
                        smc:SetSimulatePhysics(true)
                        smc:SetLinearDamping(0.35)
                        smc:SetAngularDamping(2.0)
                        smc:SetPhysicsLinearVelocity({ X = g.vx, Y = g.vy, Z = -180.0 }, false, FName("None"))
                        smc:SetPhysicsAngularVelocityInDegrees({ X = 210.0, Y = -80.0, Z = 50.0 }, false, FName("None"))
                    end)
                    if wingLA and wingLA:IsValid() then
                        pcall(function() wingLA:K2_SetActorRelativeRotation({ Pitch = 0.0, Yaw = 10.0, Roll = 55.0 }, false, {}, false) end)
                    end
                    if wingRA and wingRA:IsValid() then
                        pcall(function() wingRA:K2_SetActorRelativeRotation({ Pitch = 0.0, Yaw = -10.0, Roll = -55.0 }, false, {}, false) end)
                    end
                end

                -- Track real physics position & detect exact ground landing
                local curLoc = nil
                local curVel = nil
                pcall(function() curLoc = bodyA:K2_GetActorLocation() end)
                if smc and smc:IsValid() then
                    pcall(function() curVel = smc:GetPhysicsLinearVelocity(FName("None")) end)
                end
                if curLoc then
                    g.x, g.y, g.z = curLoc.X, curLoc.Y, curLoc.Z
                end

                local speedSq = 999999.0
                if curVel then
                    speedSq = curVel.X * curVel.X + curVel.Y * curVel.Y + curVel.Z * curVel.Z
                end

                -- Settled on real solid terrain (or max 5.5s safety timeout)
                if (fallElapsed >= 0.65 and speedSq < (35.0 * 35.0)) or fallElapsed >= 5.5 then
                    pcall(function()
                        if smc and smc:IsValid() then
                            smc:SetSimulatePhysics(false)
                            smc:SetCollisionEnabled(0)
                        end
                        bodyA:SetActorEnableCollision(false)
                        bodyA:K2_SetActorLocationAndRotation(
                            { X = g.x, Y = g.y, Z = g.z - 2.0 },
                            { Pitch = -5.0, Yaw = g.yaw, Roll = 172.0 },
                            false, {}, true
                        )
                    end)
                    if wingLA and wingLA:IsValid() then
                        pcall(function() wingLA:K2_SetActorRelativeRotation({ Pitch = 0.0, Yaw = 12.0, Roll = -6.0 }, false, {}, false) end)
                    end
                    if wingRA and wingRA:IsValid() then
                        pcall(function() wingRA:K2_SetActorRelativeRotation({ Pitch = 0.0, Yaw = -12.0, Roll = 6.0 }, false, {}, false) end)
                    end
                    g.state = "landed"
                    g.landedAt = now
                    log(string.format("Wild Goose physically landed on terrain at (%.0f, %.0f, %.0f)! Walk up & press R to butcher.", g.x, g.y, g.z))
                end
            elseif g.state == "landed" then
                -- Stay lying on the ground waiting for player to hold R (despawn only after 5 min)
                if g.landedAt and (now - g.landedAt) > carcassLife then
                    destroyThis = true
                end
            end

            if destroyThis then
                if wingLA and wingLA:IsValid() then pcall(function() wingLA:K2_DestroyActor() end) end
                if wingRA and wingRA:IsValid() then pcall(function() wingRA:K2_DestroyActor() end) end
                if bodyA  and bodyA:IsValid()  then pcall(function() bodyA:K2_DestroyActor() end) end
            else
                remaining[#remaining + 1] = g
            end
        end
    end

    activeGeese = remaining
end

local function tryRegisterShotHook()
    if shotHookRegistered then return end
    local magCls = StaticFindObject("/Game/weapon_pack/blueprints/BP_Magnum.BP_Magnum_C")
    if not magCls or not magCls:IsValid() then return end
    local ok = pcall(function()
        RegisterHook("/Game/weapon_pack/blueprints/BP_Magnum.BP_Magnum_C:DecrementBullet", function()
            if #activeGeese > 0 then
                pendingShotCheck = true
            end
        end)
    end)
    if ok then
        shotHookRegistered = true
        log("Registered Rifle/Revolver sky-shooting hook (BP_Magnum_C:DecrementBullet).")
    end
end

local registerKey = RegisterKeyBindAsync or RegisterKeyBind
registerKey(Key.F10, function() pendingManualFlock = true end)
registerKey(Key.R, function() pendingButcherStart = true end)

-- Smooth 60 FPS (16ms) single-queue loop with smoothed delta-time -> buttery-smooth wing & flight animation!
LoopAsync(16, function()
    if not config.Enabled or tickInFlight then return false end
    local now = os.clock()
    if nextFlockAt == 0.0 then
        nextFlockAt = now + 75.0
    end

    local doManual = pendingManualFlock
    local doShot   = pendingShotCheck
    local doFlock  = doManual or (now >= nextFlockAt)
    local hasGeese = (#activeGeese > 0)

    if not doFlock and not doShot and not hasGeese and shotHookRegistered then
        lastTickClock = now
        return false
    end

    pendingManualFlock = false
    pendingShotCheck = false

    local rawDt = (lastTickClock > 0.0) and (now - lastTickClock) or 0.016
    if rawDt < 0.004 then rawDt = 0.004 end
    if rawDt > 0.050 then rawDt = 0.050 end
    smoothDt = smoothDt * 0.70 + rawDt * 0.30
    lastTickClock = now

    tickInFlight = true
    ExecuteInGameThread(function()
        if not shotHookRegistered then
            pcall(tryRegisterShotHook)
        end
        if doFlock then
            local okF, errF = pcall(spawnGooseFlock, now, doManual)
            if not okF then log("ERROR in spawnGooseFlock: " .. tostring(errF)) end
        end
        if doShot then
            pcall(checkShotAgainstGeese)
        end
        if #activeGeese > 0 then
            local okU, errU = pcall(updateActiveGeese, now, smoothDt)
            if not okU then log("ERROR in updateActiveGeese: " .. tostring(errU)) end
        end
        tickInFlight = false
    end)
    return false
end)

log("WildGeese v1.5 Loaded! (Smooth 60FPS Flight + Accurate 65cm Aim + Real WorldStatic Gravity Landing + Native [R] HUD Prompt, F10 = Test Flock)")
