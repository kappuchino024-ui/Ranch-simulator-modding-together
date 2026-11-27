-- CarHijack v1.0 Configuration for Ranch Simulator
return {
    Enabled = true,
    -- Max distance (cm) when pressing E near a passing traffic car (550cm = 5.5m)
    HijackRangeE = 550.0,
    -- Max distance (cm) when pressing dedicated Hijack key G (1000cm = 10m, great for moving cars!)
    HijackRangeG = 1000.0,
    -- Fuel fill ratio for hijacked cars (0.85 = 85% full tank)
    HijackFuelRatio = 0.85,
    -- Log hijacks to UE4SS.log
    VerboseLog = true,
}
