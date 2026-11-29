-- RanchDevTools v1.0 Configuration
-- All cheat toggles start OFF by default for safe co-op play.

return {
    -- Hotkeys (F1-F9)
    KeyToggleMenu       = Key.F1,
    KeyEraseTarget      = Key.F2,
    KeyInstantBuild     = Key.F3,
    KeyToggleFly        = Key.F4,
    KeyInspectTarget    = Key.F5,
    KeyHideHud          = Key.F6,
    KeyTicketPickObject = Key.F7,
    KeyTicketAddPoint   = Key.F8,
    KeyTicketOpenTab    = Key.F9,
    KeyTicketRadiusUp   = Key.PAGE_UP,
    KeyTicketRadiusDown = Key.PAGE_DOWN,

    -- Default states on startup (all OFF)
    DefaultFreeBuild        = false,
    DefaultAutoInstantBuild = false,
    DefaultEraserMode       = false,
    DefaultFlyMode          = false,
    DefaultGodMode          = false,
    DefaultInfiniteAmmo     = false,
    DefaultHudInspector     = false,
    DefaultInvisible        = false,
    DefaultHideHud          = false,

    -- Eraser safety category filters
    AllowEraseBuildings = true,
    AllowEraseItems     = true,
    AllowEraseVehicles  = false,
    AllowEraseAnimals   = false,

    -- Trace distances (Unreal units = cm)
    EraserTraceDist   = 4000.0,   -- 40 m
    BuildTraceDist    = 3000.0,   -- 30 m
    InspectTraceDist  = 10000.0,  -- 100 m
    TicketTraceDist   = 30000.0,  -- 300 m (for aerial quarry inspection)
    TeleportTraceDist = 25000.0,  -- 250 m
    BuildAllRadius    = 5000.0,   -- 50 m
    CleanupRadius     = 1500.0,   -- 15 m

    -- Hard world-protection blacklist (case-insensitive substrings on class or actor full name)
    WorldBlacklist = {
        "Landscape",
        "WorldSettings",
        "LevelBounds",
        "StaticMeshActor",
        "MainCharacter",
        "PlayerController",
        "PlayerState",
        "GameGS",
        "GameGM",
        "Ultra_Dynamic",
        "Sky_Sphere",
        "Shop",
        "GasStation",
        "Spline",
        "Road",
        "Bridge",
        "Water",
        "Terrain",
        "Foliage",
        "Brush",
        "Volume",
        "Light",
        "Sky",
        "NPC_",
        "RanchForSale",
        "RanchActor",
        "GridManager",
        "ActorsTimeManager",
        "LightManager",
        "Population",
        "AnimalSpawner",
    },
}
