-- CarHijack v2.4 (GTA Temporary Exact-Model Road Car Hijacking) for Ranch Simulator (UE 5.7 / UE4SS v4.0+)
-- Fixes & Improvements in v2.3:
--   1. ZERO LAG on pressing E: uses FindAllOf("Demo_TrafficVehicle_Base_C") (~8 road cars, ~0.1ms)
--      instead of scanning all 15,000+ world Actors!
--   2. SEAMLESS 1-FRAME SWAP (zero visible wheel popping!): trafficCar freezes visibly on the road while
--      the drivable car prepares invisibly for ~100ms, then swaps atomically in 1 single frame!
--   3. ZERO FLIPPING / ROLLOVER / PHYSICS EXPLOSIONS:
--      - Stops calling ChangeStaticMesh/ResetWheelCollisions (which caused wheel-vs-chassis self-collision!).
--      - Forces CollisionEnabled=0 & SimulatePhysics=false on all visual raycast wheel meshes.
--      - Drops Chaos Center of Mass down to axle height (Z ~ 18cm) after swapping tall traffic meshes
--        (BoxTruck/Camper/SUV/Sedan) and tunes lateral tire grip + angular damping so cars stay glued to the road!
--   4. EXACT WHEEL MESHES, SCALES & RADII read directly from the hijacked traffic car itself!

local config = require("config")

local pendingHijackMode = nil
local pendingEnterInfo = nil -- plain data only (NEVER UObjects!)
local tickInFlight = false
local lastHijackTime = 0.0
local hijackedSeatByAddr = {} -- [carAddr] = { X, Y, Z }
local fixMeshHookRegistered = false

local DONOR_ACCESSORIES = {
    "SC_RooBar",
    "SC_Trunk",
    "Wheel",
    "Hitch_Towball",
    "SM_Car_05c1",
    "SM_Car_05d1",
    "SM_Car_05g",
    "rpm_marker",
    "speed_marker",
    "GasPistolPreview",
    "JerrycanPreview",
}

-- Per-traffic-type profiles verified from decompiled Blueprints & StaticMesh bounds:
local TRAFFIC_PROFILES = {
    hatchback = {
        label = "Sedan",
        chassisPaths = {
            "/Game/AdvancedCars/PlayableVehicles/DLC/BP_AV_Sportcar.BP_AV_Sportcar_C",
            "/Game/AdvancedCars/PlayableVehicles/BP_AV_SUV.BP_AV_SUV_C",
        },
        wheelFL = "/Game/AdvancedCars/TrafficControlSystem/DemoAssets/Meshes/Vehicles/Hatchback/Sedan_Wheel.Sedan_Wheel",
        wheelFR = "/Game/AdvancedCars/TrafficControlSystem/DemoAssets/Meshes/Vehicles/Hatchback/Sedan_Wheel.Sedan_Wheel",
        wheelRL = "/Game/AdvancedCars/TrafficControlSystem/DemoAssets/Meshes/Vehicles/Hatchback/Sedan_Wheel.Sedan_Wheel",
        wheelRR = "/Game/AdvancedCars/TrafficControlSystem/DemoAssets/Meshes/Vehicles/Hatchback/Sedan_Wheel.Sedan_Wheel",
        wheelRadius = 31.0,
        wheelYaws = nil, -- BP_AV_Sportcar FL/RL=-180, FR/RR=0 already match Sedan_Wheel
        useLiveWheelMeshes = true,
        massKg = 820.0,
        torqueMult = 1.75,
        meshCenterZ = 80.8,
        targetComZ = 18.0,
        latFriction = 1.60,
        seatLoc   = { X = -5.0, Y = -35.0, Z = 52.0 },
        inCarCam  = { X = 15.0, Y = -35.0, Z = 108.0 },
        camArmLoc = { X = 10.0, Y = 0.0,   Z = 115.0 },
        camArmLen = nil,
        carCenter = { X = 0.0,  Y = 0.0,   Z = 80.0 },
    },
    pickup = {
        label = "TrafficSUV",
        chassisPaths = {
            "/Game/AdvancedCars/PlayableVehicles/BP_AV_SUV.BP_AV_SUV_C",
            "/Game/AdvancedCars/PlayableVehicles/DLC/BP_AV_StartOldCar.BP_AV_StartOldCar_C",
        },
        -- BP_AV_SUV has FL/RL=0, FR/RR=-180; SM_Wheel_L faces -Y at Yaw=0 and +Y at Yaw=-180 -> exact outward match on all 4!
        wheelFL = "/Game/AdvancedCars/Trailers/Meshes/SM_Wheel_L.SM_Wheel_L",
        wheelFR = "/Game/AdvancedCars/Trailers/Meshes/SM_Wheel_L.SM_Wheel_L",
        wheelRL = "/Game/AdvancedCars/Trailers/Meshes/SM_Wheel_L.SM_Wheel_L",
        wheelRR = "/Game/AdvancedCars/Trailers/Meshes/SM_Wheel_L.SM_Wheel_L",
        wheelRadius = 39.2,
        wheelYaws = nil,
        useLiveWheelMeshes = false, -- keep SM_Wheel_L symmetrical for BP_AV_SUV's 0/-180 yaw setup
        massKg = 1450.0,
        torqueMult = 1.45,
        meshCenterZ = 97.4,
        targetComZ = 20.0,
        latFriction = 1.50,
        seatLoc   = { X = 5.0,  Y = -35.0, Z = 86.0 },
        inCarCam  = { X = 35.0, Y = -38.0, Z = 138.0 },
        camArmLoc = { X = 10.0, Y = 0.0,   Z = 130.0 },
        camArmLen = nil,
        carCenter = { X = 10.0, Y = 0.0,   Z = 95.0 },
    },
    delivery = {
        label = "BoxTruck",
        chassisPaths = {
            "/Game/AdvancedCars/PlayableVehicles/DLC/BP_AV_Van.BP_AV_Van_C",
            "/Game/AdvancedCars/PlayableVehicles/BP_AV_SUV.BP_AV_SUV_C",
        },
        wheelFL = "/Game/AdvancedCars/DriveableCars/VehicleVarietyPack/Meshes/truck/truck_front_wheel.truck_front_wheel",
        wheelFR = "/Game/AdvancedCars/DriveableCars/VehicleVarietyPack/Meshes/truck/truck_front_wheel.truck_front_wheel",
        wheelRL = "/Game/AdvancedCars/DriveableCars/VehicleVarietyPack/Meshes/truck/truck_rear_wheel.truck_rear_wheel",
        wheelRR = "/Game/AdvancedCars/DriveableCars/VehicleVarietyPack/Meshes/truck/truck_rear_wheel.truck_rear_wheel",
        wheelRadius = 43.2,
        wheelYaws = { fl = 0.0, fr = 180.0, rl = -180.0, rr = 0.0 },
        useLiveWheelMeshes = true,
        massKg = 1050.0,
        torqueMult = 2.65,
        meshCenterZ = 158.9,
        targetComZ = 22.0,
        latFriction = 1.45,
        seatLoc   = { X = 115.0, Y = -45.0, Z = 155.0 },
        inCarCam  = { X = 155.0, Y = -45.0, Z = 195.0 },
        camArmLoc = { X = -15.0, Y = 0.0,   Z = 195.0 },
        camArmLen = 620.0,
        carCenter = { X = 80.0,  Y = 0.0,   Z = 130.0 },
    },
    semi = {
        label = "CampingTruck",
        chassisPaths = {
            "/Game/AdvancedCars/PlayableVehicles/DLC/BP_AV_Van.BP_AV_Van_C",
            "/Game/AdvancedCars/PlayableVehicles/BP_AV_SUV.BP_AV_SUV_C",
        },
        wheelFL = "/Game/AdvancedCars/DriveableCars/VehicleVarietyPack/Meshes/truck/truck_front_wheel.truck_front_wheel",
        wheelFR = "/Game/AdvancedCars/DriveableCars/VehicleVarietyPack/Meshes/truck/truck_front_wheel.truck_front_wheel",
        wheelRL = "/Game/AdvancedCars/DriveableCars/VehicleVarietyPack/Meshes/truck/truck_rear_wheel.truck_rear_wheel",
        wheelRR = "/Game/AdvancedCars/DriveableCars/VehicleVarietyPack/Meshes/truck/truck_rear_wheel.truck_rear_wheel",
        wheelRadius = 43.2,
        wheelYaws = { fl = 0.0, fr = 180.0, rl = -180.0, rr = 0.0 },
        useLiveWheelMeshes = true,
        massKg = 1100.0,
        torqueMult = 2.75,
        meshCenterZ = 155.3,
        targetComZ = 22.0,
        latFriction = 1.45,
        seatLoc   = { X = 125.0, Y = -45.0, Z = 155.0 },
        inCarCam  = { X = 175.0, Y = -45.0, Z = 195.0 },
        camArmLoc = { X = -15.0, Y = 0.0,   Z = 195.0 },
        camArmLen = 640.0,
        carCenter = { X = 90.0,  Y = 0.0,   Z = 130.0 },
    },
}

local function log(msg)
    if config.VerboseLog then
        print("[CarHijack] " .. msg .. "\n")
    end
end

local function isCDO(obj)
    local full = obj:GetFullName()
    if not full then return true end
    return string.find(full, "Default__", 1, true) ~= nil
end

local function getProfileKey(trafficClsFull)
    local lower = string.lower(trafficClsFull or "")
    if string.find(lower, "delivery", 1, true) then return "delivery" end
    if string.find(lower, "semi", 1, true) then return "semi" end
    if string.find(lower, "pickup", 1, true) then return "pickup" end
    return "hatchback"
end

local function loadVehicleClass(classPath)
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

local function loadStaticMeshAsset(meshPath)
    if not meshPath then return nil end
    local obj = StaticFindObject(meshPath)
    if obj and obj:IsValid() then return obj end
    local ok, loaded = pcall(function()
        local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if not ksl or not ksl:IsValid() then return nil end
        local softPath = ksl:MakeSoftObjectPath(meshPath)
        local softRef  = ksl:Conv_SoftObjPathToSoftObjRef(softPath)
        return ksl:LoadAsset_Blocking(softRef)
    end)
    if ok and loaded and loaded:IsValid() then return loaded end
    return nil
end

local function pickChassisForProfile(profile)
    for i = 1, #profile.chassisPaths do
        local c = loadVehicleClass(profile.chassisPaths[i])
        if c and c:IsValid() then
            return c, profile.chassisPaths[i]
        end
    end
    return nil, ""
end

local function getActiveOnFootPlayer()
    local pc = FindFirstOf("PlayerController")
    if not pc or not pc:IsValid() then return nil, nil end

    local okM, showCursor = pcall(function() return pc.bShowMouseCursor end)
    if okM and showCursor == true then return nil, nil end

    local okP, pawn = pcall(function() return pc:K2_GetPawn() end)
    if not okP or not pawn or not pawn:IsValid() then return nil, nil end

    local cls = pawn:GetClass()
    local fn = cls and cls:IsValid() and cls:GetFullName() or ""
    if not string.find(fn, "MainCharacter", 1, true) then
        return nil, nil
    end
    return pc, pawn
end

-- FAST (~0.1ms): queries ONLY Demo_TrafficVehicle_Base_C (~5-15 cars), NEVER FindAllOf("Actor")!
local function findNearestTrafficCar(pLoc, maxRange)
    local cars = FindAllOf("Demo_TrafficVehicle_Base_C")
    if not cars or #cars == 0 then return nil, 999999.0, "" end

    local bestCar, bestDist, bestClsName = nil, maxRange, ""
    for i = 1, #cars do
        local a = cars[i]
        if a and a:IsValid() and not isCDO(a) and not a:IsActorBeingDestroyed() then
            local okL, loc = pcall(function() return a:K2_GetActorLocation() end)
            if okL and loc then
                local dx = loc.X - pLoc.X
                local dy = loc.Y - pLoc.Y
                local dz = loc.Z - pLoc.Z
                local d = math.sqrt(dx * dx + dy * dy + dz * dz)
                if d < bestDist then
                    local cls = a:GetClass()
                    bestDist = d
                    bestCar = a
                    bestClsName = (cls and cls:IsValid()) and (cls:GetFullName() or "") or ""
                end
            end
        end
    end
    return bestCar, bestDist, bestClsName
end

local function findTrafficCarByAddr(targetAddr)
    if not targetAddr then return nil end
    local cars = FindAllOf("Demo_TrafficVehicle_Base_C")
    if not cars then return nil end
    for i = 1, #cars do
        local a = cars[i]
        if a and a:IsValid() and not a:IsActorBeingDestroyed() and a:GetAddress() == targetAddr then
            return a
        end
    end
    return nil
end

local function findNearestOwnVehicleDist(pLoc)
    local vehs = FindAllOf("VehicleSystemBase")
    if not vehs then return 999999.0 end
    local best = 999999.0
    for i = 1, #vehs do
        local v = vehs[i]
        if v and v:IsValid() and not isCDO(v) and not v:IsActorBeingDestroyed() then
            local okL, loc = pcall(function() return v:K2_GetActorLocation() end)
            if okL and loc then
                local dx = loc.X - pLoc.X
                local dy = loc.Y - pLoc.Y
                local dz = loc.Z - pLoc.Z
                local d = math.sqrt(dx * dx + dy * dy + dz * dz)
                if d < best then best = d end
            end
        end
    end
    return best
end

local function readTrafficPaintColor(trafficCar)
    local colorVec = nil
    pcall(function()
        local randIdx = trafficCar.Random
        local arr = trafficCar.ColorArray
        if type(randIdx) == "number" and arr then
            local targetIdx = randIdx + 1
            arr:ForEach(function(idx, elem)
                if idx == targetIdx then
                    local v = elem:get()
                    if v then
                        colorVec = { X = v.X, Y = v.Y, Z = v.Z }
                    end
                end
            end)
        end
    end)
    return colorVec
end

local function readWheelSnapshot(trafficCar, mountProp, meshProp)
    local snap = { loc = nil, radius = nil, meshPath = nil, scale = nil }
    pcall(function()
        local m = trafficCar[mountProp]
        if m and m:IsValid() then
            local rl = m.RelativeLocation
            if rl then snap.loc = { X = rl.X, Y = rl.Y, Z = rl.Z } end
            if type(m.WheelRadius) == "number" and m.WheelRadius > 10.0 then
                snap.radius = m.WheelRadius
            end
        end
    end)
    pcall(function()
        local wm = trafficCar[meshProp]
        if wm and wm:IsValid() then
            local sm = wm.StaticMesh
            if sm and sm:IsValid() then
                local fn = sm:GetFullName() or ""
                snap.meshPath = string.match(fn, "^%S+%s+(.+)$")
            end
            local sc = wm.RelativeScale3D
            if sc and type(sc.X) == "number" and sc.X > 0.1 then
                snap.scale = { X = sc.X, Y = sc.Y, Z = sc.Z }
            end
        end
    end)
    return snap
end

local function ensureDriverSeatSocket(bodyMesh, seatLoc)
    if not bodyMesh or not bodyMesh:IsValid() or not seatLoc then return false end
    local ok, res = pcall(function()
        local existing = bodyMesh:FindSocket(FName("driver_seat"))
        if existing and existing:IsValid() then
            existing.RelativeLocation = { X = seatLoc.X, Y = seatLoc.Y, Z = seatLoc.Z }
            existing.RelativeRotation = { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }
            return true
        end
        local sockCls = StaticFindObject("/Script/Engine.StaticMeshSocket")
        if not sockCls or not sockCls:IsValid() then return false end
        local sock = StaticConstructObject(sockCls, bodyMesh, FName("driver_seat"))
        if not sock or not sock:IsValid() then return false end
        sock.SocketName = FName("driver_seat")
        sock.RelativeLocation = { X = seatLoc.X, Y = seatLoc.Y, Z = seatLoc.Z }
        sock.RelativeRotation = { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }
        sock.RelativeScale = { X = 1.0, Y = 1.0, Z = 1.0 }
        bodyMesh:AddSocket(sock)
        return true
    end)
    return ok and res == true
end

local function resetComponentMaterialsFromMesh(comp, mesh)
    if not comp or not comp:IsValid() or not mesh or not mesh:IsValid() then return end
    pcall(function()
        local numMats = comp:GetNumMaterials()
        if type(numMats) == "number" and numMats > 0 then
            for idx = 0, numMats - 1 do
                local okM, origMat = pcall(function() return mesh:GetMaterial(idx) end)
                if okM and origMat and origMat:IsValid() then
                    pcall(function() comp:SetMaterial(idx, origMat) end)
                end
            end
        end
    end)
end

-- Apply exact body, paint, wheels (WITHOUT physics self-collision!), cameras, and low anti-roll Center of Mass!
local function applyExactTrafficSetup(newCar, profile, bodyMesh, paintColorVec, wheelSnaps)
    -- 1. Strip donor accessory meshes
    for i = 1, #DONOR_ACCESSORIES do
        local propName = DONOR_ACCESSORIES[i]
        pcall(function()
            local c = newCar[propName]
            if c and c:IsValid() then
                pcall(function() c:SetStaticMesh(CreateInvalidObject()) end)
                pcall(function() c:SetVisibility(false, true) end)
                pcall(function() c:SetHiddenInGame(true, true) end)
                pcall(function() c:SetCollisionEnabled(0) end)
            end
        end)
    end
    pcall(function()
        local radio = newCar.RadioChild
        if radio and radio:IsValid() then
            radio:SetVisibility(false, true)
            radio:SetHiddenInGame(true, true)
        end
    end)

    -- 2. Inject 'driver_seat' socket into the traffic mesh
    if bodyMesh and bodyMesh:IsValid() and profile and profile.seatLoc then
        ensureDriverSeatSocket(bodyMesh, profile.seatLoc)
    end

    -- 3. Swap VehicleMesh directly to the exact traffic 3D body + native materials + exact paint color
    local vm = newCar.VehicleMesh
    if bodyMesh and bodyMesh:IsValid() and vm and vm:IsValid() then
        pcall(function()
            vm:SetStaticMesh(bodyMesh)
            resetComponentMaterialsFromMesh(vm, bodyMesh)
            if paintColorVec then
                pcall(function()
                    vm:SetVectorParameterValueOnMaterials(FName("03c - Masked Colour"), paintColorVec)
                end)
            end
        end)
    end

    -- 4. Calibrate cameras & exit trace center
    if profile then
        if profile.inCarCam then
            pcall(function()
                local c1 = newCar.Camera_InCar
                if c1 and c1:IsValid() then
                    c1.RelativeLocation = { X = profile.inCarCam.X, Y = profile.inCarCam.Y, Z = profile.inCarCam.Z }
                end
            end)
        end
        if profile.camArmLoc then
            pcall(function()
                local arm = newCar.CameraArm
                if arm and arm:IsValid() then
                    arm.RelativeLocation = { X = profile.camArmLoc.X, Y = profile.camArmLoc.Y, Z = profile.camArmLoc.Z }
                    if profile.camArmLen then
                        arm.TargetArmLength = profile.camArmLen
                    end
                end
            end)
        end
        if profile.carCenter then
            pcall(function()
                local cc = newCar.CarCenterNew
                if cc and cc:IsValid() then
                    cc.RelativeLocation = { X = profile.carCenter.X, Y = profile.carCenter.Y, Z = profile.carCenter.Z }
                end
            end)
        end
    end

    -- 5. Swap ALL 4 wheels cleanly WITHOUT calling ChangeStaticMesh/ResetWheelCollisions
    --    (Direct visual swap + CollisionEnabled=0 + exact WheelRadius + UpdateLocalTransformCache = ZERO self-collision!)
    if profile then
        local wheelSpec = {
            { comp = "Vehicle_Wheel_FL", snap = wheelSnaps and wheelSnaps.fl, fallbackMesh = profile.wheelFL, yaw = profile.wheelYaws and profile.wheelYaws.fl },
            { comp = "Vehicle_Wheel_FR", snap = wheelSnaps and wheelSnaps.fr, fallbackMesh = profile.wheelFR, yaw = profile.wheelYaws and profile.wheelYaws.fr },
            { comp = "Vehicle_Wheel_RL", snap = wheelSnaps and wheelSnaps.rl, fallbackMesh = profile.wheelRL, yaw = profile.wheelYaws and profile.wheelYaws.rl },
            { comp = "Vehicle_Wheel_RR", snap = wheelSnaps and wheelSnaps.rr, fallbackMesh = profile.wheelRR, yaw = profile.wheelYaws and profile.wheelYaws.rr },
        }
        local swappedCount = 0
        for i = 1, #wheelSpec do
            local sp = wheelSpec[i]
            pcall(function()
                local wc = newCar[sp.comp]
                if not wc or not wc:IsValid() then return end

                local snap = sp.snap
                local curLoc = wc.RelativeLocation
                local curRot = wc.RelativeRotation
                local tgtLoc = (snap and snap.loc) and { X = snap.loc.X, Y = snap.loc.Y, Z = snap.loc.Z }
                    or { X = curLoc.X, Y = curLoc.Y, Z = curLoc.Z }
                local tgtRot = {
                    Pitch = curRot and curRot.Pitch or 0.0,
                    Yaw   = (sp.yaw ~= nil) and sp.yaw or (curRot and curRot.Yaw or 0.0),
                    Roll  = curRot and curRot.Roll or 0.0,
                }

                -- Move wheel mount & WheelController cleanly without triggering physics constraint rebuild
                pcall(function() wc:K2_SetRelativeLocationAndRotation(tgtLoc, tgtRot, false, {}, false) end)
                pcall(function()
                    local ctrl = wc.WheelController
                    if ctrl and ctrl:IsValid() then
                        pcall(function() ctrl:K2_SetRelativeLocationAndRotation(tgtLoc, tgtRot, false, {}, false) end)
                        pcall(function() ctrl:SetCollisionEnabled(0) end)
                    end
                end)

                local meshPath = (profile.useLiveWheelMeshes and snap and snap.meshPath) or sp.fallbackMesh
                local wMesh = loadStaticMeshAsset(meshPath)
                if wMesh and wMesh:IsValid() then
                    pcall(function() wc.WheelStaticMesh = wMesh end)
                    local wScale = (snap and snap.scale) or { X = 1.0, Y = 1.0, Z = 1.0 }

                    local function applyToWheelComp(comp)
                        if not comp or not comp:IsValid() then return end
                        pcall(function() comp:SetSimulatePhysics(false) end)
                        pcall(function() comp:SetCollisionEnabled(0) end)
                        pcall(function() comp:SetStaticMesh(wMesh) end)
                        pcall(function() comp:SetSimulatePhysics(false) end)
                        pcall(function() comp:SetCollisionEnabled(0) end)
                        pcall(function() comp:SetRelativeScale3D(wScale) end)
                        resetComponentMaterialsFromMesh(comp, wMesh)
                    end

                    applyToWheelComp(wc.WheelMeshComponent)
                    applyToWheelComp(wc.ProjectedMesh)
                    swappedCount = swappedCount + 1
                end

                -- Calibrate WheelConfig (exact radius + balanced anti-roll lateral grip)
                local tgtRad = (snap and snap.radius) or profile.wheelRadius
                pcall(function()
                    local wcfg = wc.WheelConfig
                    if wcfg then
                        if tgtRad then
                            wcfg.AutoWheelRadius = false
                            wcfg.WheelRadius = tgtRad
                            wcfg.WheelRadiusM = tgtRad / 100.0
                        end
                        if profile.latFriction then
                            wcfg.TireFriction = { X = 2.45, Y = profile.latFriction }
                        end
                    end
                end)

                pcall(function() wc:UpdateWheelRadius() end)
                pcall(function() wc:UpdateLocalTransformCache() end)
            end)
        end
        pcall(function() newCar:UpdateInternalWheelArray() end)
        log(string.format("Configured %d/4 zero-collision exact wheels for %s!", swappedCount, profile.label))
    end

    -- 6. Re-enable physics & anchor Center of Mass LOW (axle height ~18-22cm) so tall trucks/SUVs/sedans NEVER roll over!
    pcall(function() newCar:SetActorEnableCollision(true) end)
    if vm and vm:IsValid() and profile then
        pcall(function() vm:SetSimulatePhysics(true) end)
        pcall(function() vm:SetMassOverrideInKg(FName("None"), profile.massKg or 1500.0, true) end)
        pcall(function() vm:SetAngularDamping(2.8) end)
        pcall(function() vm:SetLinearDamping(0.05) end)

        -- Drop Center of Mass down to profile.targetComZ (prevents tall Camper/BoxTruck/SUV/Sedan from flipping!)
        local comZ = profile.meshCenterZ or 90.0
        pcall(function()
            local vsf = StaticFindObject("/Script/VehicleSystemPlugin.Default__VehicleSystemFunctions")
            if vsf and vsf:IsValid() then
                local curCom = vsf:GetMeshCenterOfMass(vm, FName("None"))
                if curCom and type(curCom.Z) == "number" and curCom.Z > 30.0 then
                    comZ = curCom.Z
                end
            end
        end)
        local dropZ = (profile.targetComZ or 20.0) - comZ
        pcall(function() newCar:InitCOM() end)
        pcall(function() newCar:SetExactCenterOfMass({ X = 0.0, Y = 0.0, Z = profile.targetComZ or 20.0 }) end)
        pcall(function() vm:SetCenterOfMass({ X = 0.0, Y = 0.0, Z = dropZ }, FName("None")) end)

        -- Zero any spawn impulse so the car settles smoothly on the road
        pcall(function() vm:SetPhysicsLinearVelocity({ X = 0.0, Y = 0.0, Z = 0.0 }, false, FName("None")) end)
        pcall(function() vm:SetPhysicsAngularVelocityInDegrees({ X = 0.0, Y = 0.0, Z = 0.0 }, false, FName("None")) end)

        -- Boost engine gear torque so all hijacked cars climb steep hills effortlessly!
        local tMult = profile.torqueMult or 1.5
        if tMult > 1.0 then
            pcall(function()
                local gears = newCar.Gears
                if gears then
                    gears:ForEach(function(_, elem)
                        local g = elem:get()
                        if g then
                            if type(g.MaxTorque) == "number" then g.MaxTorque = g.MaxTorque * tMult end
                            if type(g.MinTorque) == "number" then g.MinTorque = g.MinTorque * tMult end
                        end
                    end)
                end
            end)
        end
    end
end

local function spawnChassisSafely(world, chassisCls, spawnLoc, spawnRot)
    local spawned = nil
    pcall(function()
        local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        local kml = StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
        if not gs or not gs:IsValid() or not kml or not kml:IsValid() then return end
        local xform = kml:MakeTransform(spawnLoc, spawnRot, { X = 1.0, Y = 1.0, Z = 1.0 })
        local deferred = gs:BeginDeferredActorSpawnFromClass(world, chassisCls, xform, 1, CreateInvalidObject(), 0)
        if deferred and deferred:IsValid() then
            pcall(function() deferred["Preview?"] = false end)
            -- Spawn completely HIDDEN & non-colliding so donor wheels/body are NEVER seen for even 1 frame!
            pcall(function() deferred:SetActorHiddenInGame(true) end)
            pcall(function() deferred:SetActorEnableCollision(false) end)
            local finished = gs:FinishSpawningActor(deferred, xform, 0)
            if finished and finished:IsValid() then
                spawned = finished
            elseif deferred:IsValid() then
                spawned = deferred
            end
        end
    end)
    if spawned and spawned:IsValid() then
        pcall(function() spawned:SetActorHiddenInGame(true) end)
        pcall(function() spawned:SetActorEnableCollision(false) end)
        pcall(function()
            local vm = spawned.VehicleMesh
            if vm and vm:IsValid() then vm:SetSimulatePhysics(false) end
        end)
        return spawned
    end

    local zOffsets = { 0.0, 35.0, 75.0 }
    for i = 1, #zOffsets do
        local tryLoc = { X = spawnLoc.X, Y = spawnLoc.Y, Z = spawnLoc.Z + zOffsets[i] }
        local okSp, actor = pcall(function()
            return world:SpawnActor(chassisCls, tryLoc, spawnRot)
        end)
        if okSp and actor and actor:IsValid() then
            pcall(function() actor:SetActorHiddenInGame(true) end)
            pcall(function() actor:SetActorEnableCollision(false) end)
            pcall(function()
                local vm = actor.VehicleMesh
                if vm and vm:IsValid() then vm:SetSimulatePhysics(false) end
            end)
            return actor
        end
    end
    return nil
end

local function ensureFixMeshHook()
    if fixMeshHookRegistered then return end
    local ok = pcall(function()
        RegisterHook("/Game/CoreFiles/MainBlueprints/MainCharacter3.MainCharacter3_C:FixMesh", function() end, function(selfRef)
            local char = selfRef:get()
            if not char or not char:IsValid() then return end
            local okP, parent = pcall(function() return char:GetAttachParentActor() end)
            if not okP or not parent or not parent:IsValid() then return end
            local seatLoc = hijackedSeatByAddr[parent:GetAddress()]
            if not seatLoc then return end
            local hasSock = false
            pcall(function()
                local vm = parent.VehicleMesh
                if vm and vm:IsValid() then
                    local sm = vm.StaticMesh
                    if sm and sm:IsValid() then
                        local s = sm:FindSocket(FName("driver_seat"))
                        if s and s:IsValid() then hasSock = true end
                    end
                end
            end)
            if not hasSock then
                local okSet = pcall(function()
                    char:K2_SetActorRelativeLocation(seatLoc, false, {}, false)
                end)
                if not okSet then
                    pcall(function()
                        local rc = char.RootComponent
                        if rc and rc:IsValid() then
                            rc.RelativeLocation = { X = seatLoc.X, Y = seatLoc.Y, Z = seatLoc.Z }
                        end
                    end)
                end
            end
        end)
    end)
    if ok then
        fixMeshHookRegistered = true
        log("Registered MainCharacter3:FixMesh fallback seat hook.")
    end
end

local function attemptHijack(mode)
    if not config.Enabled then return end
    if pendingEnterInfo ~= nil then return end -- already swapping into a car!
    local now = os.clock()
    if (now - lastHijackTime) < 0.8 then return end

    local pc, pawn = getActiveOnFootPlayer()
    if not pc or not pawn then return end

    local okL, pLoc = pcall(function() return pawn:K2_GetActorLocation() end)
    if not okL or not pLoc then return end

    local maxRange = (mode == "G") and (config.HijackRangeG or 1000.0) or (config.HijackRangeE or 550.0)
    local trafficCar, trafficDist, trafficClsName = findNearestTrafficCar(pLoc, maxRange)
    if not trafficCar or not trafficCar:IsValid() then return end

    if mode == "E" then
        local ownDist = findNearestOwnVehicleDist(pLoc)
        if ownDist < trafficDist and ownDist < 350.0 then
            return
        end
    end

    local okAuth, hasAuth = pcall(function() return pawn:HasAuthority() end)
    if okAuth and not hasAuth then
        log("Hijack requires Host authority in Co-op.")
        return
    end

    local world = pawn:GetWorld()
    if not world or not world:IsValid() then return end

    local carLoc = trafficCar:K2_GetActorLocation()
    local carRot = trafficCar:K2_GetActorRotation()
    if not carLoc or not carRot then return end

    local profileKey = getProfileKey(trafficClsName)
    local profile = TRAFFIC_PROFILES[profileKey] or TRAFFIC_PROFILES.hatchback

    -- 1. Extract exact traffic body mesh, paint color, and ALL 4 wheel meshes/positions/scales/radii!
    local bodyMesh = nil
    local bodyMeshPath = nil
    pcall(function()
        local tvm = trafficCar.VehicleMesh
        if tvm and tvm:IsValid() then
            bodyMesh = tvm.StaticMesh
            if bodyMesh and bodyMesh:IsValid() then
                local fn = bodyMesh:GetFullName() or ""
                bodyMeshPath = string.match(fn, "^%S+%s+(.+)$")
            end
        end
    end)
    local paintColorVec = readTrafficPaintColor(trafficCar)
    local wheelSnaps = {
        fl = readWheelSnapshot(trafficCar, "Wheel_Front_Driver", "WheelMesh1"),
        fr = readWheelSnapshot(trafficCar, "Wheel_Front_Passenger", "WheelMesh2"),
        rl = readWheelSnapshot(trafficCar, "Wheel_Rear_Driver", "WheelMesh3"),
        rr = readWheelSnapshot(trafficCar, "Wheel_Rear_Passenger", "WheelMesh4"),
    }

    local chassisCls, chassisPath = pickChassisForProfile(profile)
    if not chassisCls or not chassisCls:IsValid() then
        log("WARNING: Could not load chassis for " .. trafficClsName)
        return
    end

    lastHijackTime = now
    ensureFixMeshHook()

    if bodyMesh and bodyMesh:IsValid() and profile.seatLoc then
        ensureDriverSeatSocket(bodyMesh, profile.seatLoc)
    end

    pcall(function()
        local horn = trafficCar.car_horn_cue
        if horn and horn:IsValid() then horn:Play(0.0) end
    end)

    -- 2. Freeze trafficCar VISIBLY in place while newCar prepares INVISIBLY -> ZERO visual wheel-swap flash!
    pcall(function()
        local ai = trafficCar.TCS_TrafficVehicle
        if ai and ai:IsValid() then ai.Enabled = false end
    end)
    pcall(function()
        local vp = trafficCar.TCS_VehiclePhysics
        if vp and vp:IsValid() then
            pcall(function() vp:SetThrottle(0.0) end)
            pcall(function() vp:SetBrake(1.0) end)
            pcall(function() vp:SetHandbrake(true) end)
        end
    end)
    pcall(function() trafficCar:SetActorEnableCollision(false) end)
    pcall(function()
        local tvm = trafficCar.VehicleMesh
        if tvm and tvm:IsValid() then
            tvm:SetPhysicsLinearVelocity({ X = 0.0, Y = 0.0, Z = 0.0 }, false, FName("None"))
        end
    end)

    -- 3. Spawn temporary drivable chassis COMPLETELY HIDDEN right at the exact traffic car transform
    local spawnLoc = { X = carLoc.X, Y = carLoc.Y, Z = carLoc.Z + 12.0 }
    local spawnRot = { Pitch = 0.0, Yaw = carRot.Yaw or 0.0, Roll = 0.0 }
    local newCar = spawnChassisSafely(world, chassisCls, spawnLoc, spawnRot)
    if not newCar or not newCar:IsValid() then
        pcall(function() trafficCar:SetActorEnableCollision(true) end)
        pcall(function()
            local ai = trafficCar.TCS_TrafficVehicle
            if ai and ai:IsValid() then ai.Enabled = true end
        end)
        log("WARNING: Failed to spawn chassis [" .. tostring(chassisPath) .. "] — restored traffic car safely.")
        return
    end

    pcall(function() newCar["Preview?"] = false end)
    pcall(function() newCar:SetReplicates(true) end)
    pcall(function() newCar:SetReplicateMovement(true) end)

    -- Temporary vehicle: native RamaSave flag (never saved to save file!)
    pcall(function()
        local rs = newCar.RamaSave
        if rs and rs:IsValid() then
            rs.RamaSave_ShouldSaveActor = false
        end
    end)

    pcall(function()
        local fc = newCar.FuelComponent
        if fc and fc:IsValid() then
            local maxF = (type(fc.MaxFuel) == "number" and fc.MaxFuel > 0) and fc.MaxFuel or 100.0
            local targetF = maxF * (config.HijackFuelRatio or 0.85)
            fc.CurrentFuel = targetF
            pcall(function() fc:FillUpFuel(targetF) end)
        end
    end)

    local carAddr = newCar:GetAddress()
    hijackedSeatByAddr[carAddr] = profile.seatLoc

    -- Plain data only! Atomic 1-frame visual swap + wheel setup + driver seat happens after BeginPlay (~100ms)
    pendingEnterInfo = {
        addr = carAddr,
        trafficAddr = trafficCar:GetAddress(),
        profileKey = profileKey,
        bodyMeshPath = bodyMeshPath,
        paintColorVec = paintColorVec,
        wheelSnaps = wheelSnaps,
        spawnLoc = spawnLoc,
        spawnRot = spawnRot,
        enterAt = os.clock() + 0.10,
    }

    log(string.format("Preparing seamless hijack [%s -> %s] onto [%s] at dist=%.1fm...",
        trafficClsName, profile.label, chassisPath, trafficDist / 100.0))
end

local function finishEnterHijackedCar()
    if not pendingEnterInfo then return end
    local info = pendingEnterInfo
    pendingEnterInfo = nil

    local trafficCar = findTrafficCarByAddr(info.trafficAddr)
    local profile = TRAFFIC_PROFILES[info.profileKey] or TRAFFIC_PROFILES.hatchback

    local pc, pawn = getActiveOnFootPlayer()
    local targetCar = nil
    local vehs = FindAllOf("VehicleSystemBase")
    if vehs then
        for i = 1, #vehs do
            local v = vehs[i]
            if v and v:IsValid() and not v:IsActorBeingDestroyed() and v:GetAddress() == info.addr then
                targetCar = v
                break
            end
        end
    end

    if not targetCar then
        -- Restore frozen trafficCar if spawned car vanished before finishing
        if trafficCar and trafficCar:IsValid() then
            pcall(function() trafficCar:SetActorEnableCollision(true) end)
            pcall(function()
                local ai = trafficCar.TCS_TrafficVehicle
                if ai and ai:IsValid() then ai.Enabled = true end
            end)
        end
        log("WARNING: Hidden hijacked chassis not found — restored trafficCar.")
        return
    end

    -- Snap to exact frozen trafficCar position right before the 1-frame atomic swap!
    if trafficCar and trafficCar:IsValid() then
        pcall(function()
            local tLoc = trafficCar:K2_GetActorLocation()
            local tRot = trafficCar:K2_GetActorRotation()
            if tLoc and tRot then
                targetCar:K2_SetActorLocationAndRotation(
                    { X = tLoc.X, Y = tLoc.Y, Z = tLoc.Z + 8.0 },
                    { Pitch = 0.0, Yaw = tRot.Yaw or 0.0, Roll = 0.0 },
                    false, {}, true
                )
            end
        end)
    end

    -- Configure exact traffic body, paint, zero-collision wheels, and low anti-roll COM while STILL hidden!
    local bodyMesh = loadStaticMeshAsset(info.bodyMeshPath)
    applyExactTrafficSetup(targetCar, profile, bodyMesh, info.paintColorVec, info.wheelSnaps)

    pcall(function()
        local fc = targetCar.FuelComponent
        if fc and fc:IsValid() then
            local maxF = (type(fc.MaxFuel) == "number" and fc.MaxFuel > 0) and fc.MaxFuel or 100.0
            if (fc.CurrentFuel or 0) < (maxF * 0.5) then
                fc.CurrentFuel = maxF * (config.HijackFuelRatio or 0.85)
            end
        end
    end)

    -- ATOMIC 1-FRAME SWAP: reveal finished exact car & remove frozen trafficCar on the exact same tick!
    pcall(function() targetCar:SetActorHiddenInGame(false) end)
    if trafficCar and trafficCar:IsValid() then
        pcall(function() trafficCar:K2_DestroyActor() end)
    end

    -- Switch to 3rd-person GTA camera
    pcall(function()
        targetCar["FP_Camera?"] = false
        local cam3 = targetCar.Camera
        local cam1 = targetCar.Camera_InCar
        if cam1 and cam1:IsValid() then cam1:SetActive(false, false) end
        if cam3 and cam3:IsValid() then cam3:SetActive(true, false) end
    end)

    -- Seat player & auto-start engine immediately!
    if pc and pawn then
        local okE, errE = pcall(function() targetCar:EnterCar(pawn) end)
        pcall(function() targetCar:EngineOn() end)
        log("Seamless 1-frame hijack complete [" .. profile.label .. "]: EnterCar=" .. tostring(okE) .. (okE and "" or (" (" .. tostring(errE) .. ")")))
    end
end

-- Zero-race single-queue keybinds
local registerKey = RegisterKeyBindAsync or RegisterKeyBind

registerKey(Key.E, function() pendingHijackMode = "E" end)
registerKey(Key.G, function() pendingHijackMode = "G" end)

LoopAsync(40, function()
    if tickInFlight then return false end
    local now = os.clock()
    local doEnter = (pendingEnterInfo ~= nil and now >= pendingEnterInfo.enterAt)
    if pendingHijackMode == nil and not doEnter then return false end

    local mode = pendingHijackMode
    pendingHijackMode = nil
    tickInFlight = true
    ExecuteInGameThread(function()
        if doEnter then
            pcall(finishEnterHijackedCar)
        elseif mode ~= nil then
            pcall(attemptHijack, mode)
        end
        tickInFlight = false
    end)
    return false
end)

log("CarHijack v2.4 (Zero-Lag E + Seamless 1-Frame Swap + Anti-Roll COM + Hill-Climb Torque Boost) Loaded!")
