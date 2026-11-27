-- UkrainianRadio v1.0 Configuration (Radio Browser API -> Live Ukrainian FM in ALL cars!)
return {
    Enabled = true,
    UseUkrainianRadio = true,    -- true = Live Ukrainian FM via Radio Browser API; false = vanilla in-game radio (no signal loss)
    DefaultVolume = 45,          -- Initial volume 0..100 (adjust in-game with PageUp / PageDown)
    VolumeStep = 10,             -- Volume step per PageUp / PageDown press
    StopOnCarExit = true,        -- Automatically stop radio when exiting the car
    VerboseLog = true,
}
