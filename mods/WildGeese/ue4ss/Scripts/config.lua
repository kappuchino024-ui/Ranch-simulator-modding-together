-- WildGeese v1.1 Configuration (Smooth 60FPS Flying Wild Geese + Accurate Aim + Hold R to Butcher!)
return {
    Enabled = true,

    -- Flock timing & size (balanced for Solo & Co-op!)
    FlockMinIntervalSec = 210.0,   -- Minimum 3.5 minutes between flocks
    FlockMaxIntervalSec = 360.0,   -- Maximum 6.0 minutes between flocks
    FlockMinSize = 3,              -- 3 to 5 geese per V-formation flock
    FlockMaxSize = 5,
    MaxActiveGeese = 8,

    -- Flight altitude, speed & size
    MinAltitudeCm = 2400.0,        -- 24m above player ground height
    MaxAltitudeCm = 4200.0,        -- 42m above player ground height
    FlightSpeedCm = 1050.0,        -- ~38 km/h cruising speed
    GooseScale = 1.15,

    -- Accurate Shooting (must actually aim at the goose!)
    MaxShotRangeCm = 24000.0,      -- Up to 240m rifle/revolver shot range
    HitRadiusCm = 65.0,            -- Realistic tight hitbox matching actual goose body/wings!
    HitAngularMargin = 0.004,      -- Tiny ~0.23 deg margin for distance

    -- Butchering downed goose carcass (walk up and press/hold R -> drops BP_ChickenMeat!)
    ButcherRangeCm = 300.0,        -- Within 3m of the downed goose carcass
    ButcherHoldSec = 0.8,          -- Hold R (or press R twice quickly) for 0.8s to butcher into meat!
    CarcassLifetimeSec = 300.0,    -- Unbutchered carcasses despawn after 5 minutes
    MeatPerGoose = 1,              -- 1x BP_ChickenMeat per butchered goose

    VerboseLog = true,
}
