-- BiggerCapacity v1.2 for Ranch Simulator (UE 5.7 / UE4SS v4.0+)
-- ZERO-LAG ARCHITECTURE:
--   - NO frequent FindAllOf("Actor") spam! Scans ONCE on map load (+ 1 follow-up 6s later),
--     then a tiny check once every 20s with ZERO per-actor closure allocations (direct GetAddress).
--   - Press F8 anytime right after buying a new bucket/container at the store to boost it immediately!
--   - Covers ALL bucket types (BP_SmallBucket, BP_OldBucket, BP_SteelBucket, BP_SteelBucketDark,
--     BP_Bidet, BP_MilkingMachineMain) + all 21 containers/troughs/trailers from Bigger Capacity 1.4.

local config = require("config")

local TARGET_PATTERNS = {
    "bp_trailer_log",
    "bp_lograck",
    "bp_cooler",
    "bp_eggbasket",
    "bucket",
    "bp_milkingmachinemain",
    "bp_bidet",
    "bp_jerrycan",
    "bp_oilbarrel",
    "bp_honeybarrel",
    "bp_paintcan",
    "bp_pan",
    "bp_mastercontainer",
    "bp_masterliquidcontainer",
    "bp_animalbowl",
    "bp_foodtrough",
    "bp_smallthroughbowl",
    "bp_waterbowl",
    "bp_smallwaterbowl",
    "bp_autofood",
    "bp_autowater",
    "bp_drillingrig",
}

local NUMERIC_TYPES = {
    IntProperty = true,
    FloatProperty = true,
    DoubleProperty = true,
}

local boostedObjects = {}   -- addr -> true
local checkedActorKeys = {} -- addr -> true
local loggedClasses = {}    -- string -> true
local scanInFlight = false
local worldEntered = false

local function log(msg)
    if config.VerboseLog then
        print("[BiggerCapacity] " .. msg .. "\n")
    end
end

local function isCDO(obj)
    local full = obj:GetFullName()
    if not full then return true end
    return string.find(full, "Default__", 1, true) ~= nil
end

local function isTargetContainer(clsFull)
    if not clsFull then return false end
    local lower = string.lower(clsFull)
    for i = 1, #TARGET_PATTERNS do
        if string.find(lower, TARGET_PATTERNS[i], 1, true) then
            return true
        end
    end
    return false
end

local function isCapacityPropName(propName)
    local l = string.lower(propName)
    if string.find(l, "current", 1, true)
        or string.find(l, "cur_", 1, true)
        or string.find(l, "min", 1, true)
        or string.find(l, "index", 1, true)
        or string.find(l, "stage", 1, true)
        or string.find(l, "health", 1, true)
        or string.find(l, "speed", 1, true)
        or string.find(l, "rot", 1, true)
        or string.find(l, "scale", 1, true)
        or string.find(l, "loc", 1, true)
        or string.find(l, "dist", 1, true)
        or string.find(l, "radius", 1, true)
        or string.find(l, "time", 1, true)
        or string.find(l, "cost", 1, true)
        or string.find(l, "price", 1, true)
        or string.find(l, "rate", 1, true)
        or string.find(l, "consume", 1, true)
        or string.find(l, "percent", 1, true)
        or string.find(l, "weight", 1, true)
        or string.find(l, "mass", 1, true)
        or string.find(l, "damage", 1, true)
        or string.find(l, "net", 1, true)
        or string.find(l, "tick", 1, true)
        or string.find(l, "lod", 1, true)
        or string.find(l, "draw", 1, true) then
        return false
    end

    if string.find(l, "capacity", 1, true)
        or string.find(l, "maxfuel", 1, true)
        or string.find(l, "max_fuel", 1, true)
        or string.find(l, "maxfood", 1, true)
        or string.find(l, "max_food", 1, true)
        or string.find(l, "maxwater", 1, true)
        or string.find(l, "max_water", 1, true)
        or string.find(l, "maxliquid", 1, true)
        or string.find(l, "max_liquid", 1, true)
        or string.find(l, "maxamount", 1, true)
        or string.find(l, "max_amount", 1, true)
        or string.find(l, "maxcount", 1, true)
        or string.find(l, "max_count", 1, true)
        or string.find(l, "maxitem", 1, true)
        or string.find(l, "max_item", 1, true)
        or string.find(l, "maxslot", 1, true)
        or string.find(l, "max_slot", 1, true)
        or string.find(l, "maxlog", 1, true)
        or string.find(l, "max_log", 1, true)
        or string.find(l, "maxegg", 1, true)
        or string.find(l, "max_egg", 1, true)
        or string.find(l, "maxoil", 1, true)
        or string.find(l, "max_oil", 1, true)
        or string.find(l, "maxhoney", 1, true)
        or string.find(l, "max_honey", 1, true)
        or string.find(l, "maxpaint", 1, true)
        or string.find(l, "max_paint", 1, true)
        or string.find(l, "maxmilk", 1, true)
        or string.find(l, "max_milk", 1, true)
        or string.find(l, "maxmeat", 1, true)
        or string.find(l, "max_meat", 1, true)
        or string.find(l, "maxvolume", 1, true)
        or string.find(l, "maxfill", 1, true)
        or string.find(l, "maxcap", 1, true)
        or string.find(l, "maxliter", 1, true)
        or string.find(l, "maxlitre", 1, true)
        or string.find(l, "fuelmax", 1, true)
        or string.find(l, "foodmax", 1, true)
        or string.find(l, "watermax", 1, true)
        or string.find(l, "maxvalue", 1, true)
        or string.find(l, "max_value", 1, true) then
        return true
    end
    return false
end

local function boostObjectProperties(obj, ownerTag)
    if not obj or not obj:IsValid() then return 0 end
    local key = obj:GetAddress()
    if not key or boostedObjects[key] then return 0 end
    boostedObjects[key] = true

    local mult = config.Multiplier or 5
    local boostedCount = 0
    local debugProps = {}

    local cls = obj:GetClass()
    if not cls or not cls:IsValid() then return 0 end

    local cur = cls
    for depth = 1, 6 do
        if not cur or not cur:IsValid() then break end
        local cFull = cur:GetFullName()
        if not cFull then break end
        if string.find(cFull, "/Script/Engine.Actor", 1, true)
            or string.find(cFull, "/Script/Engine.ActorComponent", 1, true)
            or string.find(cFull, "/Script/CoreUObject.Object", 1, true) then
            break
        end

        pcall(function()
            cur:ForEachProperty(function(prop)
                local pType = prop:GetClass():GetFName():ToString()
                if NUMERIC_TYPES[pType] then
                    local pName = prop:GetFName():ToString()
                    if isCapacityPropName(pName) then
                        local okGet, oldVal = pcall(function() return obj[pName] end)
                        if okGet and type(oldVal) == "number" and oldVal > 0 and oldVal < 50000 then
                            local newVal = oldVal * mult
                            if pType == "IntProperty" then
                                newVal = math.floor(newVal + 0.5)
                            end
                            local okSet = pcall(function() obj[pName] = newVal end)
                            if okSet then
                                boostedCount = boostedCount + 1
                                local logKey = ownerTag .. ":" .. pName
                                if not loggedClasses[logKey] then
                                    loggedClasses[logKey] = true
                                    log(string.format("Boosted %s.%s (%s): %s -> %s",
                                        ownerTag, pName, pType, tostring(oldVal), tostring(newVal)))
                                end
                            end
                        end
                    elseif string.find(string.lower(ownerTag), "bucket", 1, true) then
                        table.insert(debugProps, pName)
                    end
                end
            end)
        end)

        local sup = cur:GetSuperStruct()
        if sup and sup:IsValid() then cur = sup else break end
    end

    -- Diagnostic: if a bucket class had 0 matched capacity properties, log its numeric properties once!
    if boostedCount == 0 and #debugProps > 0 and not loggedClasses["DBG:" .. ownerTag] then
        loggedClasses["DBG:" .. ownerTag] = true
        log("INFO unmatched bucket numeric props on " .. ownerTag .. ": " .. table.concat(debugProps, ", "))
    end

    return boostedCount
end

local function scanAndBoostContainers()
    if not config.Enabled then return end

    local actors = FindAllOf("Actor")
    if not actors then return end

    local compCls = StaticFindObject("/Script/Engine.ActorComponent")
    local newlyBoosted = 0

    for i = 1, #actors do
        local actor = actors[i]
        if actor and actor:IsValid() then
            local aKey = actor:GetAddress()
            if aKey and not checkedActorKeys[aKey] then
                checkedActorKeys[aKey] = true
                local cls = actor:GetClass()
                if cls and cls:IsValid() then
                    local clsFull = cls:GetFullName()
                    if isTargetContainer(clsFull) and not isCDO(actor) and not actor:IsActorBeingDestroyed() then
                        local shortName = cls:GetFName():ToString()
                        newlyBoosted = newlyBoosted + boostObjectProperties(actor, shortName)

                        if compCls and compCls:IsValid() then
                            pcall(function()
                                local comps = actor:K2_GetComponentsByClass(compCls)
                                if comps then
                                    comps:ForEach(function(idx, elem)
                                        local c = elem and elem:get() or nil
                                        if c and c:IsValid() then
                                            local cCls = c:GetClass()
                                            local cFull = cCls and cCls:IsValid() and cCls:GetFullName() or nil
                                            if cFull and not string.find(cFull, "/Script/Engine.", 1, true) then
                                                newlyBoosted = newlyBoosted + boostObjectProperties(c, shortName .. "." .. c:GetFName():ToString())
                                            end
                                        end
                                    end)
                                end
                            end)
                        end
                    end
                end
            end
        end
    end

    if newlyBoosted > 0 then
        log(string.format("Boosted %d container property(ies) on this pass.", newlyBoosted))
    end
end

-- Manual rescan hotkey (F8) right after buying a brand-new bucket/container
local registerKey = RegisterKeyBindAsync or RegisterKeyBind
registerKey(Key.F8, function()
    ExecuteInGameThread(function()
        pcall(scanAndBoostContainers)
        log("F8 manual container rescan completed.")
    end)
end)

-- Slow zero-stutter loop: detects world entry quickly (3s), then only checks new containers once every 20 seconds!
local lastScanClock = 0
LoopAsync(3000, function()
    if scanInFlight then return false end
    local now = os.clock()
    if worldEntered and (now - lastScanClock) < 20.0 then
        return false
    end
    scanInFlight = true
    ExecuteInGameThread(function()
        -- Wait until gameplay map has loaded (VehicleSystemBase or TableSaw exists)
        local v = FindFirstOf("VehicleSystemBase")
        if v and v:IsValid() then
            if not worldEntered then
                worldEntered = true
                lastScanClock = os.clock()
                pcall(scanAndBoostContainers)
                -- One follow-up 6s later for streamed/replicated containers
                ExecuteWithDelay(6000, function()
                    ExecuteInGameThread(function()
                        pcall(scanAndBoostContainers)
                    end)
                end)
            else
                lastScanClock = os.clock()
                pcall(scanAndBoostContainers)
            end
        end
        scanInFlight = false
    end)
    return false
end)

log(string.format("BiggerCapacity v1.2 Loaded! (Zero-Lag, All Buckets + Containers, Multiplier = %dx, F8 = Rescan)", config.Multiplier or 5))
