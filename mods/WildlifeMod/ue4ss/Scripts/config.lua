-- WildlifeMod v1.4 Configuration for Ranch Simulator (Balanced Realistic Encounters)
return {
    Enabled = true,

    -- Balanced Map-Wide Natural Encounters (ZERO pop-in, no imbalance!)
    DynamicMapWideSpawn = true,
    EncounterMinIntervalSec = 270.0,  -- Minimum 4.5 minutes between encounters
    EncounterMaxIntervalSec = 450.0,  -- Maximum 7.5 minutes (average ~6 minutes, randomized!)
    MinTravelBeforeSpawnCm = 12000.0, -- Must travel >= 120m from last spawn spot (so animals don't farm-spawn on your ranch!)
    SpawnMinDistCm = 9500.0,          -- Minimum 95m away (out of immediate sight -> ZERO pop-in!)
    SpawnMaxDistCm = 16500.0,         -- Maximum 165m away (natural discovery over hills / woods / roadsides)
    MaxAnimalsPerEncounter = 2,       -- Strict cap: only 1 to 2 animals per encounter (Bears always spawn alone!)
    TargetNearbyWildCount = 4,        -- Don't spawn if 4+ live wild animals are already within 260m
    MaxGlobalDynamicWild = 12,        -- Clean global cap for balance & smooth FPS
    DespawnDistanceCm = 42000.0,      -- Despawn dynamic wild animals > 420m behind you

    -- Subtle vanilla spawner balance
    PopulationMultiplier = 1.25,
    MaxPerSpecies = 10,
    RespawnCheckIntervalSec = 300.0,

    -- Vehicle roadkill (hit wild animals with ANY moving car -> clean butcherable kill + ragdoll!)
    RoadkillEnabled = true,
    RoadkillMinSpeedKmh = 15.0,
    RoadkillHitRadiusCm = 245.0,
    RoadkillKnockback = true,

    VerboseLog = true,
}
