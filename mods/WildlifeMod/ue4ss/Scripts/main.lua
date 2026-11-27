-- WildlifeMod v1.4 (Balanced Out-of-Sight Map-Wide Encounters + Butcherable Vehicle Roadkill)
--   1. BALANCED NATURAL ENCOUNTERS across the entire map:
--      - Spawns only 1-2 wild animals every ~4.5 to 7.5 minutes (avg ~6 min) while you explore the map.
--      - NEVER pops in on your screen: spawns 95-165m away on your flanks/blind spots (outside direct forward view)
--        so you naturally discover them around bends, hills, and forest edges!
--      - Travel-aware: won't spam-spawn while you're standing around working on your ranch (requires >= 120m travel
--        from the previous encounter spot).
--      - Bears always spawn solo (1), while deer/wolves/foxes/rabbits spawn as 1-2.
--      - Overrides ABP_Comp_Animal_ActivationManager so animals stay visible & active anywhere on the map.
--   2. VEHICLE ROADKILL: hitting any wild animal with ANY moving vehicle (>= 15 km/h) cleanly kills it with
--      DamageRifle (E_DamageType=2 -> butcherable for meat!) + realistic ragdoll knockback.
--      Strictly ignores farm livestock (cows, pigs, chickens, sheep, goats, horses) and companion dogs.
--   3. Press F9 anytime on Host to trigger 1 natural encounter (1-2 animals, out of sight) on demand.

local config = require("config")

local tickInFlight = false
local pendingManualSpawn = false
local nextEncounterAt = 0.0
local lastPopWaveTime = 0.0
local lastSpawnPosByPlayer = {} -- [playerKey] = { X, Y } per-player travel tracking for Co-op!
local boostedCtrlAddrs = {}
local dynamicAnimalAddrs = {}
local recentlyKilledAddrs = {}

math.randomseed(os.time())

local WILD_CLASS_PATTERNS = {
    "Deer",
    "Bear",
    "Wolf",
    "Fox",
    "Rabbit",
}

local WILD_SPECIES_POOL = {
    { weight = 26, solo = false, name = "DeerMale",   path = "/Game/ANIMALS/AdvancedABK/Blueprints/Characters/ANIMALS/GroundAnimals/Prey/ABP_Prey_Deer_Male.ABP_Prey_Deer_Male_C" },
    { weight = 24, solo = false, name = "DeerFemale", path = "/Game/ANIMALS/AdvancedABK/Blueprints/Characters/ANIMALS/GroundAnimals/Prey/ABP_Prey_Deer_Female.ABP_Prey_Deer_Female_C" },
    { weight = 16, solo = false, name = "Wolf",       path = "/Game/ANIMALS/AdvancedABK/Blueprints/Characters/ANIMALS/GroundAnimals/Predator/ABP_Wolf.ABP_Wolf_C" },
    { weight = 12, solo = false, name = "Fox",        path = "/Game/ANIMALS/AdvancedABK/Blueprints/Characters/ANIMALS/GroundAnimals/Predator/ABP_Fox.ABP_Fox_C" },
    { weight = 10, solo = false, name = "Rabbit",     path = "/Game/ANIMALS/AdvancedABK/Blueprints/Characters/ANIMALS/GroundAnimals/Prey/ABP_Rabbit.ABP_Rabbit_C" },
    { weight = 6,  solo = true,  name = "Bear",       path = "/Game/ANIMALS/AdvancedABK/Blueprints/Characters/ANIMALS/GroundAnimals/Predator/ABP_Predator_Bear.ABP_Predator_Bear_C" },
    { weight = 6,  solo = true,  name = "BlackBear",  path = "/Game/ANIMALS/AdvancedABK/Blueprints/Characters/ANIMALS/GroundAnimals/Predator/ABP_Predator_BlackBear.ABP_Predator_BlackBear_C" },
}

local function log(msg)
    if config.VerboseLog then
        print("[WildlifeMod] " .. msg .. "\n")
    end
end

local function rollNextCooldown()
    local minS = config.EncounterMinIntervalSec or 270.0
    local maxS = config.EncounterMaxIntervalSec or 450.0
    if maxS < minS then maxS = minS end
    return minS + math.random() * (maxS - minS)
end

local function isCDO(obj)
    local full = obj:GetFullName()
    if not full then return true end
    return string.find(full, "Default__", 1, true) ~= nil
end

local function isWildAnimalClass(clsFullName)
    if not clsFullName or clsFullName == "" then return false end
    for i = 1, #WILD_CLASS_PATTERNS do
        if string.find(clsFullName, WILD_CLASS_PATTERNS[i], 1, true) then
            return true
        end
    end
    return false
end

local function loadBlueprintClass(classPath)
    local cls = StaticFindObject(classPath)
    if cls and cls:IsValid() then return cls end
    local ok, loaded = pcall(function()
        local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if not ksl or not ksl:IsValid() then return nil end
        local softPath = ksl:MakeSoftClassPath(classPath)
        local softRef  = ksl:Conv_SoftClassPathToSoftClassRef(softPath)
        return ksl:LoadClassAsset_Blocking(softRef)
    end)
    if ok and loaded and loaded:IsValid() then return loaded end
    return nil
end

local function loadDamageRifleClass()
    return loadBlueprintClass("/Game/CoreFiles/DamageTypes/DamageRifle.DamageRifle_C")
        or StaticFindObject("/Script/Engine.DamageType")
end

local function pickRandomWildSpecies()
    local r = math.random(1, 100)
    local acc = 0
    for i = 1, #WILD_SPECIES_POOL do
        acc = acc + WILD_SPECIES_POOL[i].weight
        if r <= acc then
            return WILD_SPECIES_POOL[i]
        end
    end
    return WILD_SPECIES_POOL[1]
end

local function findGroundPoint(world, x, y, refZ)
    local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    if ksl and ksl:IsValid() then
        local startLoc = { X = x, Y = y, Z = refZ + 2500.0 }
        local endLoc   = { X = x, Y = y, Z = refZ - 2500.0 }
        local outHit   = {}
        local col      = { R = 1, G = 0, B = 0, A = 1 }
        local hitCol   = { R = 0, G = 1, B = 0, A = 1 }

        local ok, bHit = pcall(function()
            return ksl:LineTraceSingle(
                world, startLoc, endLoc,
                0, false, {}, 0, outHit, true, col, hitCol, 0.0
            )
        end)

        if ok and bHit then
            local pt = outHit.ImpactPoint or outHit.Location
            local nrm = outHit.ImpactNormal or outHit.Normal
            if pt and type(pt.Z) == "number" and pt.Z > -1200.0 and pt.Z < 30000.0 then
                if not nrm or type(nrm.Z) ~= "number" or nrm.Z >= 0.40 then
                    return { X = pt.X, Y = pt.Y, Z = pt.Z + 95.0 }
                end
            end
        end
    end

    -- Clean gravity fallback so terrain spawns always succeed
    return { X = x, Y = y, Z = refZ + 180.0 }
end

local function forceActivateWildAnimal(animal)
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

local function spawnWildAnimalAt(world, cls, loc, yaw)
    local spawned = nil
    local rot = { Pitch = 0.0, Yaw = yaw, Roll = 0.0 }

    pcall(function()
        local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        local kml = StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
        if gs and gs:IsValid() and kml and kml:IsValid() then
            local xform = kml:MakeTransform(loc, rot, { X = 1.0, Y = 1.0, Z = 1.0 })
            local def = gs:BeginDeferredActorSpawnFromClass(world, cls, xform, 2, CreateInvalidObject(), 0)
            if def and def:IsValid() then
                local fin = gs:FinishSpawningActor(def, xform, 0)
                if fin and fin:IsValid() then
                    spawned = fin
                elseif def:IsValid() then
                    spawned = def
                end
            end
        end
    end)

    if not spawned or not spawned:IsValid() then
        local okSp, a = pcall(function() return world:SpawnActor(cls, loc, rot) end)
        if okSp and a and a:IsValid() then spawned = a end
    end

    if spawned and spawned:IsValid() then
        forceActivateWildAnimal(spawned)
        return spawned
    end
    return nil
end

-- Get player's camera look direction (so we spawn OUTSIDE direct field of view — zero pop-in!)
local function getCameraYawRad(pc, pawn)
    local yawDeg = nil
    pcall(function()
        local rot = pc:GetControlRotation()
        if rot and type(rot.Yaw) == "number" then yawDeg = rot.Yaw end
    end)
    if not yawDeg then
        pcall(function()
            local fwd = pawn:GetActorForwardVector()
            if fwd and (fwd.X ~= 0.0 or fwd.Y ~= 0.0) then
                yawDeg = math.atan(fwd.Y, fwd.X) * (180.0 / math.pi)
            end
        end)
    end
    return (yawDeg or 0.0) * (math.pi / 180.0)
end

-- Collect ALL active players in the session (works in Solo AND Co-op for both on-foot & driving players!)
local function collectAllActivePlayers()
    local players = {}
    local seenPawnAddrs = {}

    local pcs = FindAllOf("PlayerController")
    if pcs then
        for i = 1, #pcs do
            local pc = pcs[i]
            if pc and pc:IsValid() and not isCDO(pc) then
                local okP, pawn = pcall(function() return pc:K2_GetPawn() end)
                if okP and pawn and pawn:IsValid() and not pawn:IsActorBeingDestroyed() then
                    local pAddr = pawn:GetAddress()
                    if not seenPawnAddrs[pAddr] then
                        local pCls = pawn:GetClass()
                        local pClsName = (pCls and pCls:IsValid()) and (pCls:GetFullName() or "") or ""
                        local isDriving = (string.find(pClsName, "Vehicle", 1, true) ~= nil) or (string.find(pClsName, "BP_AV_", 1, true) ~= nil)
                        local isOnFoot  = (string.find(pClsName, "MainCharacter", 1, true) ~= nil)
                        if isDriving or isOnFoot then
                            local okL, loc = pcall(function() return pawn:K2_GetActorLocation() end)
                            if okL and loc then
                                seenPawnAddrs[pAddr] = true
                                players[#players + 1] = {
                                    key = pc:GetAddress(),
                                    pc = pc,
                                    pawn = pawn,
                                    loc = loc,
                                    camYaw = getCameraYawRad(pc, pawn),
                                }
                            end
                        end
                    end
                end
            end
        end
    end

    -- Fallback: also include any replicated MainCharacter3 not currently possessed by a local PC
    local chars = FindAllOf("MainCharacter3_C")
    if chars then
        for i = 1, #chars do
            local ch = chars[i]
            if ch and ch:IsValid() and not isCDO(ch) and not ch:IsActorBeingDestroyed() then
                local addr = ch:GetAddress()
                if not seenPawnAddrs[addr] then
                    local okL, loc = pcall(function() return ch:K2_GetActorLocation() end)
                    if okL and loc then
                        seenPawnAddrs[addr] = true
                        local yawRad = 0.0
                        pcall(function()
                            local fwd = ch:GetActorForwardVector()
                            if fwd and (fwd.X ~= 0.0 or fwd.Y ~= 0.0) then yawRad = math.atan(fwd.Y, fwd.X) end
                        end)
                        players[#players + 1] = {
                            key = addr,
                            pc = nil,
                            pawn = ch,
                            loc = loc,
                            camYaw = yawRad,
                        }
                    end
                end
            end
        end
    end

    return players
end

local function minDistSqToAnyPlayer(x, y, players)
    local best = 1e18
    for i = 1, #players do
        local pl = players[i].loc
        local dx = x - pl.X
        local dy = y - pl.Y
        local dSq = dx * dx + dy * dy
        if dSq < best then best = dSq end
    end
    return best
end

local function runDynamicMapWideEncounter(now, forceManual)
    if not config.DynamicMapWideSpawn then return end

    local players = collectAllActivePlayers()
    if #players == 0 then return end

    -- Authority check on Host only
    local okAuth, hasAuth = pcall(function() return players[1].pawn:HasAuthority() end)
    if okAuth and not hasAuth then return end

    local world = players[1].pawn:GetWorld()
    if not world or not world:IsValid() then return end

    -- Pick a random active player as this encounter's anchor (fair for Solo & Co-op!)
    local anchor = forceManual and players[1] or players[math.random(1, #players)]
    local pLoc = anchor.loc

    -- Cleanup distant dynamic animals ONLY if > 420m away from EVERY player in Co-op!
    local nearbyRadiusSq = 26000.0 * 26000.0 -- 260m
    local despawnDistSq  = (config.DespawnDistanceCm or 42000.0) ^ 2
    local nearbyWildCount = 0
    local totalDynamicCount = 0
    local aliveDynamicSet = {}

    local animals = FindAllOf("ABP_GroundAnimalBase_C")
    if animals then
        for i = 1, #animals do
            local a = animals[i]
            if a and a:IsValid() and not isCDO(a) and not a:IsActorBeingDestroyed() then
                local addr = a:GetAddress()
                local cls = a:GetClass()
                local clsName = (cls and cls:IsValid()) and (cls:GetFullName() or "") or ""
                if isWildAnimalClass(clsName) then
                    local isDead = false
                    pcall(function() isDead = (a.Dead == true) end)
                    local okAL, aLoc = pcall(function() return a:K2_GetActorLocation() end)
                    if okAL and aLoc then
                        local minPlayerDistSq = minDistSqToAnyPlayer(aLoc.X, aLoc.Y, players)
                        local dxA = aLoc.X - pLoc.X
                        local dyA = aLoc.Y - pLoc.Y
                        local anchorDistSq = dxA * dxA + dyA * dyA

                        if dynamicAnimalAddrs[addr] then
                            if minPlayerDistSq > despawnDistSq then
                                dynamicAnimalAddrs[addr] = nil
                                pcall(function() a:K2_DestroyActor() end)
                            else
                                aliveDynamicSet[addr] = true
                                totalDynamicCount = totalDynamicCount + 1
                                if not isDead then
                                    pcall(function() a:SetActorHiddenInGame(false) end)
                                    if anchorDistSq <= nearbyRadiusSq then
                                        nearbyWildCount = nearbyWildCount + 1
                                    end
                                end
                            end
                        else
                            if not isDead and anchorDistSq <= nearbyRadiusSq then
                                nearbyWildCount = nearbyWildCount + 1
                            end
                        end
                    end
                end
            end
        end
    end
    for addr, _ in pairs(dynamicAnimalAddrs) do
        if not aliveDynamicSet[addr] then
            dynamicAnimalAddrs[addr] = nil
        end
    end

    local targetNearby = config.TargetNearbyWildCount or 4
    -- Scale global cap slightly with player count so Co-op players exploring separately both see wildlife
    local maxGlobal = (config.MaxGlobalDynamicWild or 12) + math.max(0, #players - 1) * 4

    if not forceManual then
        if nearbyWildCount >= targetNearby or totalDynamicCount >= maxGlobal then
            nextEncounterAt = now + rollNextCooldown()
            return
        end
        -- Per-player travel check: don't repeatedly spawn on top of a player who stayed at the ranch!
        local prevPos = lastSpawnPosByPlayer[anchor.key]
        if prevPos then
            local tdx = pLoc.X - prevPos.X
            local tdy = pLoc.Y - prevPos.Y
            local minTravel = config.MinTravelBeforeSpawnCm or 12000.0
            if (tdx * tdx + tdy * tdy) < (minTravel * minTravel) then
                nextEncounterAt = now + 45.0
                return
            end
        end
    end

    -- Pick 1 species for this natural encounter (1 animal, or a small pair of 2 for non-solo species!)
    local spec = pickRandomWildSpecies()
    local maxPerEnc = math.min(2, config.MaxAnimalsPerEncounter or 2)
    local countToSpawn = 1
    if not spec.solo and maxPerEnc >= 2 and math.random() < 0.55 then
        countToSpawn = 2
    end
    if not forceManual then
        countToSpawn = math.min(countToSpawn, targetNearby - nearbyWildCount, maxGlobal - totalDynamicCount)
    end
    if countToSpawn <= 0 then
        nextEncounterAt = now + rollNextCooldown()
        return
    end

    local cls = loadBlueprintClass(spec.path)
    if not cls or not cls:IsValid() then
        log("WARNING: Could not load animal class: " .. spec.path)
        nextEncounterAt = now + rollNextCooldown()
        return
    end

    -- Find a flank/blind-spot position that is >= SpawnMinDistCm away from EVERY player in Co-op (ZERO pop-in for anyone!)
    local minDist = config.SpawnMinDistCm or 9500.0
    local maxDist = config.SpawnMaxDistCm or 16500.0
    local minDistSq = minDist * minDist
    local baseX, baseY, chosenDist, chosenOffsetDeg = nil, nil, minDist, 90.0

    for _attempt = 1, 8 do
        local sideSign = (math.random() < 0.5) and 1.0 or -1.0
        local offsetDeg = 65.0 + math.random() * 90.0 -- 65°..155° off-axis (out of direct sight!)
        local angle = anchor.camYaw + sideSign * (offsetDeg * math.pi / 180.0)
        local dist = minDist + math.random() * (maxDist - minDist)
        local cx = pLoc.X + math.cos(angle) * dist
        local cy = pLoc.Y + math.sin(angle) * dist
        if minDistSqToAnyPlayer(cx, cy, players) >= minDistSq then
            baseX, baseY, chosenDist, chosenOffsetDeg = cx, cy, dist, offsetDeg
            break
        end
    end

    if not baseX then
        -- All candidate spots were too close to another Co-op player -> retry gently in 30s
        nextEncounterAt = now + 30.0
        return
    end

    local spawnedCount = 0
    for i = 1, countToSpawn do
        local ox = (i == 1) and 0.0 or ((math.random() - 0.5) * 900.0)
        local oy = (i == 1) and 0.0 or ((math.random() - 0.5) * 900.0)
        local groundLoc = findGroundPoint(world, baseX + ox, baseY + oy, pLoc.Z)
        local yaw = math.random() * 360.0
        local animal = spawnWildAnimalAt(world, cls, groundLoc, yaw)
        if animal and animal:IsValid() then
            dynamicAnimalAddrs[animal:GetAddress()] = true
            spawnedCount = spawnedCount + 1
        end
    end

    lastSpawnPosByPlayer[anchor.key] = { X = pLoc.X, Y = pLoc.Y }
    local nextSec = rollNextCooldown()
    nextEncounterAt = now + nextSec

    log(string.format("Natural Encounter (players=%d): +%d %s at %.0fm (flank %.0f deg, out of sight for ALL) | next in %.1f min%s",
        #players, spawnedCount, spec.name, chosenDist / 100.0, chosenOffsetDeg, nextSec / 60.0, forceManual and " [F9]" or ""))
end

local function boostSpeciesArray(ctrl)
    local mult = config.PopulationMultiplier or 1.25
    local cap = config.MaxPerSpecies or 10
    local boostedSpecies = 0
    pcall(function()
        local details = ctrl.SpeciesDetails
        if not details then return end
        details:ForEach(function(_, elem)
            local s = elem:get()
            if not s then return end
            local minKey = "MinimumPopulation_40_EB934AE4441C1073026CF480BA3CC9B1"
            local maxKey = "MaximumPopulation_42_705A5E5246255C0846AF3CBA3FB70884"
            local curMin = s[minKey]
            local curMax = s[maxKey]
            if type(curMin) == "number" and curMin > 0 then
                s[minKey] = math.min(cap, math.floor(curMin * mult + 0.5))
            end
            if type(curMax) == "number" and curMax > 0 then
                s[maxKey] = math.min(cap, math.floor(curMax * mult + 0.5))
                boostedSpecies = boostedSpecies + 1
            end
        end)
    end)
    return boostedSpecies
end

local function runVanillaPopulationWave()
    local advCtrls = FindAllOf("ABP_AdvancedPopulationControl_C")
    if advCtrls then
        for i = 1, #advCtrls do
            local ctrl = advCtrls[i]
            if ctrl and ctrl:IsValid() and not isCDO(ctrl) and not ctrl:IsActorBeingDestroyed() then
                local okAuth, hasAuth = pcall(function() return ctrl:HasAuthority() end)
                if not okAuth or hasAuth then
                    local addr = ctrl:GetAddress()
                    if not boostedCtrlAddrs[addr] then
                        boostedCtrlAddrs[addr] = true
                        local count = boostSpeciesArray(ctrl)
                        pcall(function() ctrl.CheckFrequency = config.RespawnCheckIntervalSec or 300.0 end)
                        log(string.format("Subtly tuned vanilla ABP_AdvancedPopulationControl (%d species x%.2f).",
                            count, config.PopulationMultiplier or 1.25))
                    end
                    pcall(function() ctrl:CheckWildPopulation() end)
                end
            end
        end
    end
end

local function killWildAnimalByVehicle(animal, driverPawn, driverCtrl, carVel, speedKmh, clsName)
    local dmgCls = loadDamageRifleClass()
    local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local causer = (driverPawn and driverPawn:IsValid()) and driverPawn or CreateInvalidObject()
    local instigator = (driverCtrl and driverCtrl:IsValid()) and driverCtrl or CreateInvalidObject()

    pcall(function() animal.CanTakeDamage = true end)

    local impX = (carVel and carVel.X or 0.0) * 1.45
    local impY = (carVel and carVel.Y or 0.0) * 1.45
    local impZ = math.min(520.0, 260.0 + speedKmh * 5.0)
    pcall(function()
        animal.Impulse = { X = impX, Y = impY, Z = impZ }
    end)

    if gs and gs:IsValid() and dmgCls and dmgCls:IsValid() then
        pcall(function()
            gs:ApplyDamage(animal, 9999.0, instigator, causer, dmgCls)
        end)
    end

    local isDead = false
    pcall(function() isDead = (animal.Dead == true) end)
    if not isDead then
        pcall(function()
            animal.CurrentHP = 0.0
            pcall(function() animal:OnRep_CurrentHP() end)
            pcall(function() animal:DeathByType(2) end)
            pcall(function() animal:EventDead() end)
        end)
    end

    if config.RoadkillKnockback then
        pcall(function()
            local cap = animal.CapsuleComponent
            if cap and cap:IsValid() then
                pcall(function() cap:SetCollisionEnabled(0) end)
            end
            local mesh = animal.Mesh
            if mesh and mesh:IsValid() then
                pcall(function() mesh:SetCollisionEnabled(3) end)
                pcall(function() mesh:SetSimulatePhysics(true) end)
                pcall(function() mesh:AddImpulse({ X = impX, Y = impY, Z = impZ }, FName("None"), true) end)
            end
        end)
    end

    log(string.format("ROADKILL! Hit [%s] at %.0f km/h (DamageType=2 butcherable + ragdoll impulse)!", clsName, speedKmh))
end

local function checkVehicleRoadkill(now)
    if not config.RoadkillEnabled then return end

    local vehs = FindAllOf("VehicleSystemBase")
    if not vehs or #vehs == 0 then return end

    local minSpeedCm = (config.RoadkillMinSpeedKmh or 15.0) * (100000.0 / 3600.0)
    local minSpeedSq = minSpeedCm * minSpeedCm
    local hitRadius = config.RoadkillHitRadiusCm or 245.0
    local hitRadiusSq = hitRadius * hitRadius

    local movingCars = {}
    for i = 1, #vehs do
        local v = vehs[i]
        if v and v:IsValid() and not isCDO(v) and not v:IsActorBeingDestroyed() then
            local okAuth, hasAuth = pcall(function() return v:HasAuthority() end)
            if not okAuth or hasAuth then
                local driver = nil
                pcall(function() driver = v["+Driver"] end)
                if driver and driver:IsValid() then
                    local vm = v.VehicleMesh
                    if vm and vm:IsValid() then
                        local okV, vel = pcall(function() return vm:GetPhysicsLinearVelocity(FName("None")) end)
                        if okV and vel then
                            local spdSq = vel.X * vel.X + vel.Y * vel.Y
                            if spdSq >= minSpeedSq then
                                local okL, loc = pcall(function() return v:K2_GetActorLocation() end)
                                local okF, fwd = pcall(function() return v:GetActorForwardVector() end)
                                if okL and loc then
                                    local fx = (okF and fwd) and fwd.X or 0.0
                                    local fy = (okF and fwd) and fwd.Y or 0.0
                                    local ctrl = nil
                                    pcall(function() ctrl = v:GetController() end)
                                    movingCars[#movingCars + 1] = {
                                        loc = loc,
                                        bumperX = loc.X + fx * 155.0,
                                        bumperY = loc.Y + fy * 155.0,
                                        vel = vel,
                                        speedKmh = math.sqrt(spdSq) * 0.036,
                                        driver = driver,
                                        ctrl = ctrl,
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if #movingCars == 0 then return end

    local animals = FindAllOf("ABP_GroundAnimalBase_C")
    if not animals or #animals == 0 then return end

    for i = 1, #animals do
        local a = animals[i]
        if a and a:IsValid() and not isCDO(a) and not a:IsActorBeingDestroyed() then
            local addr = a:GetAddress()
            local prevKill = recentlyKilledAddrs[addr]
            if not prevKill or (now - prevKill) > 5.0 then
                local cls = a:GetClass()
                local clsName = (cls and cls:IsValid()) and (cls:GetFullName() or "") or ""
                if isWildAnimalClass(clsName) then
                    local isDead = false
                    local isComp = false
                    pcall(function() isDead = (a.Dead == true) end)
                    pcall(function() isComp = (a.IsCompanion == true) end)
                    if not isDead and not isComp then
                        local okL, aLoc = pcall(function() return a:K2_GetActorLocation() end)
                        if okL and aLoc then
                            for c = 1, #movingCars do
                                local car = movingCars[c]
                                local dz = math.abs(aLoc.Z - car.loc.Z)
                                if dz < 185.0 then
                                    local dxC = aLoc.X - car.loc.X
                                    local dyC = aLoc.Y - car.loc.Y
                                    local dxB = aLoc.X - car.bumperX
                                    local dyB = aLoc.Y - car.bumperY
                                    local distCSq = dxC * dxC + dyC * dyC
                                    local distBSq = dxB * dxB + dyB * dyB
                                    if distCSq <= hitRadiusSq or distBSq <= hitRadiusSq then
                                        recentlyKilledAddrs[addr] = now
                                        killWildAnimalByVehicle(a, car.driver, car.ctrl, car.vel, car.speedKmh, clsName)
                                        break
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

local registerKey = RegisterKeyBindAsync or RegisterKeyBind
registerKey(Key.F9, function() pendingManualSpawn = true end)

LoopAsync(100, function()
    if not config.Enabled or tickInFlight then return false end
    local now = os.clock()
    local popInterval = config.RespawnCheckIntervalSec or 300.0

    -- First natural encounter after ~90s of play, then every 4.5-7.5 min (~6 min avg) while exploring!
    if nextEncounterAt == 0.0 then
        nextEncounterAt = now + 90.0
    end

    local doManual = pendingManualSpawn
    pendingManualSpawn = false
    local doEncounter = doManual or (now >= nextEncounterAt)
    local doVanilla = (lastPopWaveTime == 0.0 and now > 25.0) or (lastPopWaveTime > 0.0 and (now - lastPopWaveTime) >= popInterval)

    tickInFlight = true
    ExecuteInGameThread(function()
        if doEncounter then
            local okD, errD = pcall(runDynamicMapWideEncounter, now, doManual)
            if not okD then log("ERROR in runDynamicMapWideEncounter: " .. tostring(errD)) end
        end
        if doVanilla then
            lastPopWaveTime = now
            local okV, errV = pcall(runVanillaPopulationWave)
            if not okV then log("ERROR in runVanillaPopulationWave: " .. tostring(errV)) end
        end
        local okR, errR = pcall(checkVehicleRoadkill, now)
        if not okR then log("ERROR in checkVehicleRoadkill: " .. tostring(errR)) end
        tickInFlight = false
    end)
    return false
end)

log("WildlifeMod v1.4 Loaded! (Balanced Out-of-Sight Encounters: 1-2 animals every 4.5-7.5 min while exploring, Roadkill butcherable, F9 = Test Encounter)")
