-- BiggerCapacity v1.0 (UE 5.7 / UE4SS port of Bigger Capacity 1.4)
-- Increases capacity of all 21 containers, buckets, baskets, coolers, troughs, jerrycans, log racks & log trailers.

return {
    Enabled = true,

    -- Multiply vanilla max capacity by this factor (e.g. 5 = 5x bigger capacity)
    Multiplier = 5,

    -- How often to scan for newly bought/spawned containers (milliseconds; already-checked actors skipped in <0.1ms)
    ScanIntervalMs = 6000,

    -- Log each boosted class/property once to UE4SS.log
    VerboseLog = true,
}
