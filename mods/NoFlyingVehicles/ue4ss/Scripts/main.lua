-- NoFlyingVehicles v3.3 for Ranch Simulator (UE 5.7 / UE4SS v4.0+)
-- Fixes in v3.3:
--   - REMOVED player-teleporting K2_SetActorLocation from CarExitSyncFix (eliminates random exit teleports!).
--   - Added TRUE Trailer Anti-Sway physics:
--       * Strong AngularDamping (6.5) + lowered trailer Center of Mass (-35cm) + boosted trailer wheel lateral grip (2.6).
--       * Smooth proportional Anti-Sway counter-force perpendicular to trailer forward axis (kills side-to-side fishtailing!).
--       * Tighter trailer Pitch/Roll (35 deg/s) and Yaw (55 deg/s) oscillation clamps.
--   - Single-queue zero-race LoopAsync for all ticks, hotkeys (F6/F7), and clean exit checks!

local config = require("config")

local modEnabled = config.Enabled
local prevVelZByKey = {}  -- addr -> number
local dampedKeys = {}     -- addr -> true
local isTrailerByKey = {} -- addr -> bool
local isCDOByKey = {}     -- addr -> bool
local tickInFlight = false
local clientIdleMode = false
local lastClientProbe = 0
local clampCount = 0
local lastClampLogTime = 0
local lastCountLog = ""
local apiVerified = false
local exitHooksRegistered = false
local tryRegisterExitSyncHooks = nil

local pendingUnstick = false
local pendingToggle = false
local pendingExitFixes = {} -- array of { addr, runAt }

local NONE_FNAME = FName("None")
local DEG_TO_RAD = math.pi / 180.0

local function log(msg)
    print("[NoFlyingVehicles] " .. msg .. "\n")
end

local function clampVal(v, minV, maxV)
    if v < minV then return minV end
    if v > maxV then return maxV end
    return v
end

local function detectIsTrailerOnce(actor)
    local cls = actor:GetClass()
    if cls and cls:IsValid() then
        local clsName = cls:GetFullName()
        if clsName and string.find(string.lower(clsName), "trailer", 1, true) then
            return true
        end
    end
    local fullName = actor:GetFullName()
    if fullName and string.find(string.lower(fullName), "trailer", 1, true) then
        return true
    end
    return false
end

local function tuneTrailerOnce(actor, root, limits)
    if limits.ComDropZ and limits.ComDropZ ~= 0.0 then
        pcall(function()
            root:SetCenterOfMass({ X = 0.0, Y = 0.0, Z = limits.ComDropZ }, NONE_FNAME)
        end)
    end
    if limits.WheelLateralFriction and limits.WheelLateralFriction > 0.0 then
        pcall(function()
            local wheels = actor.VehicleWheels
            if wheels then
                wheels:ForEach(function(_, elem)
                    local w = elem:get()
                    if w and w:IsValid() then
                        pcall(function()
                            local wcfg = w.WheelConfig
                            if wcfg then
                                local fx = (wcfg.TireFriction and type(wcfg.TireFriction.X) == "number") and wcfg.TireFriction.X or 2.0
                                wcfg.TireFriction = { X = fx, Y = limits.WheelLateralFriction }
                            end
                        end)
                    end
                end)
            end
        end)
    end
end

-- Returns: counted (0 or 1), isTrailer (bool), hasAuthority (bool)
local function stabilizeActor(actor, seenKeys)
    if not actor or not actor:IsValid() then return 0, false, false end

    local addr = actor:GetAddress()
    if not addr or seenKeys[addr] then return 0, false, false end
    seenKeys[addr] = true

    local cdoFlag = isCDOByKey[addr]
    if cdoFlag == nil then
        local fullName = actor:GetFullName()
        cdoFlag = (not fullName) or (string.find(fullName, "Default__", 1, true) ~= nil)
        isCDOByKey[addr] = cdoFlag
        if not cdoFlag then
            isTrailerByKey[addr] = detectIsTrailerOnce(actor)
        end
    end
    if cdoFlag then return 0, false, false end

    if actor:IsActorBeingDestroyed() then
        prevVelZByKey[addr] = nil
        dampedKeys[addr] = nil
        return 0, false, false
    end

    local isTrailer = isTrailerByKey[addr] == true

    local hasAuth = true
    if config.OnlyOnAuthority then
        hasAuth = actor:HasAuthority()
        if not hasAuth then
            return 1, isTrailer, false
        end
    end

    local root = actor:K2_GetRootComponent()
    if not root or not root:IsValid() then
        return 0, isTrailer, true
    end

    if not root:IsSimulatingPhysics(NONE_FNAME) then
        prevVelZByKey[addr] = 0.0
        return 1, isTrailer, true
    end

    local limits = isTrailer and config.Trailer or config.Vehicle

    -- Apply native UE5 Chaos damping & trailer anti-sway setup ONCE per actor
    if not dampedKeys[addr] then
        dampedKeys[addr] = true
        if limits.AngularDamping and limits.AngularDamping > 0.0 then
            pcall(function() root:SetAngularDamping(limits.AngularDamping) end)
        end
        if limits.LinearDamping and limits.LinearDamping > 0.0 then
            pcall(function() root:SetLinearDamping(limits.LinearDamping) end)
        end
        if isTrailer then
            tuneTrailerOnce(actor, root, limits)
        end
    end

    local vel = root:GetPhysicsLinearVelocity(NONE_FNAME)
    if not vel then
        return 1, isTrailer, true
    end

    local vx, vy, vz = vel.X or 0.0, vel.Y or 0.0, vel.Z or 0.0

    if not apiVerified then
        apiVerified = true
        local name = actor:GetFName():ToString()
        log(string.format("Physics guard v3.3 verified live on %s (%s): vel=(%.1f, %.1f, %.1f), AngDamp=%.2f",
            name, isTrailer and "Trailer" or "Vehicle", vx, vy, vz, limits.AngularDamping or 0.0))
    end

    local prevZ = prevVelZByKey[addr] or 0.0
    local spikeDetected = false
    local reason = ""

    -- 1. Catch sudden upward impulse spike
    local deltaZ = vz - prevZ
    if deltaZ > limits.MaxUpwardSpikePerTick and vz > 120.0 then
        vz = math.min(vz, math.max(prevZ + 40.0, 80.0))
        spikeDetected = true
        reason = string.format("upward spike dZ=%.0f", deltaZ)
    end

    -- 2. Clamp absolute upward Z velocity
    if vz > limits.MaxUpwardSpeed then
        vz = limits.MaxUpwardSpeed
        spikeDetected = true
        if reason == "" then reason = string.format("Z=%.0f>%.0f", vel.Z, limits.MaxUpwardSpeed) end
    end

    -- 3. Clamp horizontal speed
    local horizSpeedSq = vx * vx + vy * vy
    local maxHoriz = limits.MaxHorizontalSpeed
    if horizSpeedSq > (maxHoriz * maxHoriz) then
        local horizSpeed = math.sqrt(horizSpeedSq)
        local scale = maxHoriz / horizSpeed
        vx = vx * scale
        vy = vy * scale
        horizSpeedSq = maxHoriz * maxHoriz
        spikeDetected = true
        if reason == "" then reason = string.format("horiz=%.0f", horizSpeed) end
    end

    if spikeDetected then
        root:SetPhysicsLinearVelocity({ X = vx, Y = vy, Z = vz }, false, NONE_FNAME)
    else
        -- 4. Smooth anti-ice (vehicles) & anti-sway (trailers) lateral counter-acceleration
        local forceStr = limits.AntiIceForceStrength or 0.0
        local minSkid = limits.MinSkidSpeed or 160.0
        local minMoveSq = isTrailer and (120.0 * 120.0) or (minSkid * minSkid)
        if forceStr > 0.0 and horizSpeedSq > minMoveSq and math.abs(vz) < 200.0 then
            local rot = actor:K2_GetActorRotation()
            if rot then
                local yawRad = (rot.Yaw or 0.0) * DEG_TO_RAD
                local rightX = -math.sin(yawRad)
                local rightY = math.cos(yawRad)
                local lateralSpeed = vx * rightX + vy * rightY

                if math.abs(lateralSpeed) > minSkid then
                    local counterAccel = clampVal(-lateralSpeed * forceStr, -2600.0, 2600.0)
                    root:AddForce({ X = rightX * counterAccel, Y = rightY * counterAccel, Z = 0.0 }, NONE_FNAME, true)
                end
            end
        end
    end

    prevVelZByKey[addr] = vz

    -- 5. Spike-only angular velocity clamp (stricter on trailers to kill fishtailing!)
    local ang = root:GetPhysicsAngularVelocityInDegrees(NONE_FNAME)
    if ang then
        local ax, ay, az = ang.X or 0.0, ang.Y or 0.0, ang.Z or 0.0
        local maxPR = limits.MaxPitchRollAngVel
        local maxYaw = limits.MaxYawAngVel

        local nax = clampVal(ax, -maxPR, maxPR)
        local nay = clampVal(ay, -maxPR, maxPR)
        local naz = clampVal(az, -maxYaw, maxYaw)

        if nax ~= ax or nay ~= ay or naz ~= az then
            spikeDetected = true
            if reason == "" then
                reason = string.format("ang=(%.0f,%.0f,%.0f)", ax, ay, az)
            end
            root:SetPhysicsAngularVelocityInDegrees({ X = nax, Y = nay, Z = naz }, false, NONE_FNAME)
        end
    end

    if spikeDetected then
        clampCount = clampCount + 1
        if config.VerboseLog then
            local now = os.clock()
            if now - lastClampLogTime >= 0.5 then
                lastClampLogTime = now
                local name = actor:GetFName():ToString()
                log(string.format("Stabilized %s (%s): %s [total=%d]",
                    name, isTrailer and "Trailer" or "Vehicle", reason, clampCount))
            end
        end
    end

    return 1, isTrailer, true
end

local function physicsTick()
    if not exitHooksRegistered then
        pcall(tryRegisterExitSyncHooks)
    end
    if not modEnabled then return end

    local vehicles = FindAllOf("VehicleSystemBase")
    if not vehicles or #vehicles == 0 then
        clientIdleMode = false
        if lastCountLog ~= "0:0" then
            lastCountLog = "0:0"
            prevVelZByKey = {}
            dampedKeys = {}
            isTrailerByKey = {}
            isCDOByKey = {}
            log("Active: 0 vehicle(s) and 0 trailer(s).")
        end
        return
    end

    local seenKeys = {}
    local vCount = 0
    local tCount = 0
    local anyAuth = false

    for i = 1, #vehicles do
        local c, isT, hasAuth = stabilizeActor(vehicles[i], seenKeys)
        if c > 0 then
            if isT then tCount = tCount + 1 else vCount = vCount + 1 end
            if hasAuth then anyAuth = true end
        end
    end

    if (vCount + tCount) > 0 and not anyAuth then
        if not clientIdleMode then
            clientIdleMode = true
            log("Co-op client detected (host controls vehicle physics) -> entering zero-overhead idle mode.")
        end
    else
        clientIdleMode = false
    end

    for k, _ in pairs(prevVelZByKey) do
        if not seenKeys[k] then
            prevVelZByKey[k] = nil
            dampedKeys[k] = nil
            isTrailerByKey[k] = nil
            isCDOByKey[k] = nil
        end
    end

    local countSig = string.format("%d:%d", vCount, tCount)
    if countSig ~= lastCountLog then
        lastCountLog = countSig
        log(string.format("Active: %d vehicle(s) and %d trailer(s).", vCount, tCount))
    end
end

-- Emergency settle, lift & upright nearby vehicles/trailers (F6)
local function unstickNearbyVehiclesOnGameThread()
    local pc = FindFirstOf("PlayerController")
    local playerLoc = nil
    if pc and pc:IsValid() then
        local pawn = pc:K2_GetPawn()
        if pawn and pawn:IsValid() then
            playerLoc = pawn:K2_GetActorLocation()
        end
    end

    local liftZ = config.UnstickLiftZ or 80.0
    local fixed = 0
    local vehicles = FindAllOf("VehicleSystemBase")
    if vehicles then
        for i = 1, #vehicles do
            local actor = vehicles[i]
            if actor and actor:IsValid() and not actor:IsActorBeingDestroyed() then
                if (not config.OnlyOnAuthority) or actor:HasAuthority() then
                    local fullName = actor:GetFullName()
                    if fullName and not string.find(fullName, "Default__", 1, true) then
                        local root = actor:K2_GetRootComponent()
                        local loc = actor:K2_GetActorLocation()
                        if root and root:IsValid() and loc then
                            local inRange = true
                            if playerLoc then
                                local dx = loc.X - playerLoc.X
                                local dy = loc.Y - playerLoc.Y
                                local dz = loc.Z - playerLoc.Z
                                if math.sqrt(dx * dx + dy * dy + dz * dz) > config.UnstickRadius then
                                    inRange = false
                                end
                            end
                            if inRange then
                                pcall(function()
                                    root:SetPhysicsLinearVelocity({ X = 0.0, Y = 0.0, Z = 0.0 }, false, NONE_FNAME)
                                    root:SetPhysicsAngularVelocityInDegrees({ X = 0.0, Y = 0.0, Z = 0.0 }, false, NONE_FNAME)
                                end)
                                local rot = actor:K2_GetActorRotation()
                                local yaw = (rot and rot.Yaw) or 0.0
                                pcall(function()
                                    actor:K2_SetActorLocationAndRotation(
                                        { X = loc.X, Y = loc.Y, Z = loc.Z + liftZ },
                                        { Pitch = 0.0, Yaw = yaw, Roll = 0.0 },
                                        false, {}, true
                                    )
                                end)
                                local addr = actor:GetAddress()
                                if addr then prevVelZByKey[addr] = 0.0 end
                                fixed = fixed + 1
                            end
                        end
                    end
                end
            end
        end
    end
    log(string.format("F6 Unstick: lifted (+%.0fcm) & uprighted %d nearby vehicle(s)/trailer(s).", liftZ, fixed))
end

-- ============================================================================
-- SAFE CO-OP VEHICLE EXIT FIX (ZERO TELEPORTING!)
-- Ensures clean detach, collision enabled, MOVE_Walking, and ForceNetUpdate —
-- NEVER calls K2_SetActorLocation so it can NEVER teleport the player!
-- ============================================================================
local lastExitFixByAddr = {}

local function findCharacterByAddr(targetAddr)
    local chars = FindAllOf("MainCharacter3_C")
    if not chars then return nil end
    for i = 1, #chars do
        local ch = chars[i]
        if ch and ch:IsValid() and ch:GetAddress() == targetAddr then
            return ch
        end
    end
    return nil
end

local function queueCleanVehicleExit(charAddr)
    if not charAddr then return end
    local now = os.clock()
    if lastExitFixByAddr[charAddr] and (now - lastExitFixByAddr[charAddr]) < 0.4 then
        return
    end
    lastExitFixByAddr[charAddr] = now
    pendingExitFixes[#pendingExitFixes + 1] = { addr = charAddr, runAt = now + 0.15 }
end

local function processDueExitFixes(now)
    if #pendingExitFixes == 0 then return end
    local remaining = {}
    for i = 1, #pendingExitFixes do
        local item = pendingExitFixes[i]
        if now >= item.runAt then
            local ch = findCharacterByAddr(item.addr)
            if ch and ch:IsValid() and not ch:IsActorBeingDestroyed() then
                -- 1. Guarantee full detachment from vehicle (KeepWorld = 1)
                pcall(function()
                    local attachParent = ch:GetAttachParentActor()
                    if attachParent and attachParent:IsValid() then
                        ch:K2_DetachFromActor(1, 1, 1)
                    end
                end)
                -- 2. Re-enable character & capsule collision
                pcall(function() ch:SetActorEnableCollision(true) end)
                pcall(function()
                    local cap = ch.CapsuleComponent
                    if cap and cap:IsValid() then cap:SetCollisionEnabled(1) end
                end)
                -- 3. Fix CharacterMovement stuck in MOVE_None (0) or MOVE_Custom (6)
                pcall(function()
                    local cmc = ch.CharacterMovement
                    if cmc and cmc:IsValid() then
                        local okMode, mode = pcall(function() return cmc.MovementMode end)
                        if okMode and (mode == 0 or mode == 6) then
                            cmc:SetMovementMode(1, 0) -- MOVE_Walking = 1
                        end
                    end
                end)
                -- 4. Force immediate network update on Host (NO K2_SetActorLocation teleport!)
                local okAuth, hasAuth = pcall(function() return ch:HasAuthority() end)
                if okAuth and hasAuth then
                    pcall(function() ch:ForceNetUpdate() end)
                end
            end
        else
            remaining[#remaining + 1] = item
        end
    end
    pendingExitFixes = remaining
end

tryRegisterExitSyncHooks = function()
    if exitHooksRegistered then return end
    local vehBase = StaticFindObject("/Game/AdvancedCars/Vehicle_RanchBase.Vehicle_RanchBase_C")
    local charBase = StaticFindObject("/Game/CoreFiles/MainBlueprints/MainCharacter3.MainCharacter3_C")
    if (not vehBase or not vehBase:IsValid()) or (not charBase or not charBase:IsValid()) then
        return
    end
    exitHooksRegistered = true

    pcall(function()
        RegisterHook("/Game/AdvancedCars/Vehicle_RanchBase.Vehicle_RanchBase_C:_Net_ExitVehicle",
            function(selfParam, driverParam)
                local drv = driverParam and driverParam:get() or nil
                if drv and drv:IsValid() then
                    queueCleanVehicleExit(drv:GetAddress())
                end
            end)
    end)

    pcall(function()
        RegisterHook("/Game/CoreFiles/MainBlueprints/MainCharacter3.MainCharacter3_C:DetachFromVehicle",
            function(selfParam)
                local ch = selfParam and selfParam:get() or nil
                if ch and ch:IsValid() then
                    queueCleanVehicleExit(ch:GetAddress())
                end
            end)
    end)

    log("CarExitSyncFix hooks registered (zero-teleport mode).")
end

local registerKey = RegisterKeyBindAsync or RegisterKeyBind
registerKey(Key.F6, function() pendingUnstick = true end)
registerKey(Key.F7, function() pendingToggle = true end)

-- Single-queue zero-race physics guard loop (33ms on host, 2000ms idle on co-op clients!)
local loggedErr = false
LoopAsync(config.TickIntervalMs or 33, function()
    if tickInFlight then return false end
    local now = os.clock()
    local hasQueuedWork = pendingUnstick or pendingToggle or (#pendingExitFixes > 0)

    if clientIdleMode and not hasQueuedWork then
        if (now - lastClientProbe) < 2.0 then
            return false
        end
        lastClientProbe = now
    end

    local doUnstick = pendingUnstick
    local doToggle  = pendingToggle
    pendingUnstick = false
    pendingToggle  = false

    tickInFlight = true
    ExecuteInGameThread(function()
        if doToggle then
            modEnabled = not modEnabled
            if not modEnabled then
                prevVelZByKey = {}
                dampedKeys = {}
            end
            log("Mod " .. (modEnabled and "ENABLED" or "DISABLED") .. " (F7)")
        end
        if doUnstick then
            pcall(unstickNearbyVehiclesOnGameThread)
        end
        if #pendingExitFixes > 0 then
            pcall(processDueExitFixes, now)
        end
        local ok, err = pcall(physicsTick)
        if not ok and not loggedErr then
            loggedErr = true
            log("ERROR in physicsTick: " .. tostring(err))
        end
        tickInFlight = false
    end)
    return false
end)

log("v3.3 Loaded! Zero-Teleport ExitFix + Trailer Anti-Sway (AngDamp=6.5, Low COM, Lateral Grip) + Anti-Fly active (F6 = Unstick, F7 = Toggle).")
