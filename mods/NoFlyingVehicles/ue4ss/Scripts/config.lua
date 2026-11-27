-- NoFlyingVehicles v3.3 configuration for Ranch Simulator (UE4SS)
-- All linear velocities are in Unreal units (cm/s): 100 cm/s = 1 m/s = 3.6 km/h
-- All angular velocities are in degrees per second (deg/s)

return {
    -- Enable/disable the mod on startup (can also toggle in-game with F7)
    Enabled = true,

    -- Only apply physics stabilization on the host/server (recommended for co-op & single-player)
    OnlyOnAuthority = true,

    -- Vehicle limits & native Chaos damping (cars, trucks, UTV, ATV, tractors, harvesters, mowers)
    Vehicle = {
        MaxUpwardSpeed = 320.0,
        MaxUpwardSpikePerTick = 180.0,
        MaxHorizontalSpeed = 4800.0,
        MaxPitchRollAngVel = 75.0,
        MaxYawAngVel = 130.0,

        AngularDamping = 0.8,
        LinearDamping = 0.05,

        AntiIceForceStrength = 2.5,
        MinSkidSpeed = 160.0,
    },

    -- Trailer limits & Anti-Sway stabilization (animal, log, fuel, car hauler, farming trailers)
    Trailer = {
        MaxUpwardSpeed = 160.0,
        MaxUpwardSpikePerTick = 100.0,
        MaxHorizontalSpeed = 4500.0,
        MaxPitchRollAngVel = 35.0,
        MaxYawAngVel = 55.0,

        -- Strong native Chaos damping + low Center of Mass + high lateral tire grip -> ZERO fishtailing!
        AngularDamping = 6.5,
        LinearDamping = 0.18,
        ComDropZ = -35.0,
        WheelLateralFriction = 2.6,

        -- Smooth velocity-proportional anti-sway force (kills side-to-side whipping while allowing normal turns!)
        AntiIceForceStrength = 4.2,
        MinSkidSpeed = 35.0,
    },

    -- Emergency unstick / upright hotkey (F6)
    UnstickRadius = 2500.0,
    UnstickLiftZ = 80.0,

    -- Log anti-fly / anti-spin interventions to UE4SS.log
    VerboseLog = true,

    -- Physics monitor interval (milliseconds; 33ms ~= 30 Hz)
    TickIntervalMs = 33,
}
