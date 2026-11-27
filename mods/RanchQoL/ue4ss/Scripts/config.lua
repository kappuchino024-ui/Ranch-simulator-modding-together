-- RanchQoL v2.0 configuration for Ranch Simulator (UE 5.7 / UE4SS v4.0+)
-- Features:
--   1. NoCropCollision: Walk freely through planted crops
--   2. TableSaw5Logs: Custom 3D 5-slot industrial sawmill visual + 5 visual logs cutting at once
--   3. MultiLogCarry: Pick up & visually carry up to 5 logs at once in your arms

return {
    NoCropCollision = {
        Enabled = true,
        ScanIntervalMs = 5000,
    },

    TableSaw5Logs = {
        Enabled = true,
        CustomVisual = true,
        MaxLogs = 5,
        PlanksPerLog = 2,
        HoverLabelFormat = " | Колод: %d/%d",
    },

    MultiLogCarry = {
        Enabled = true,
        MaxLogs = 5,
    },

    VerboseLog = true,
}
