-- SyncTestMod v1.0 for Ranch Simulator (UE 5.7 / UE4SS v4.0+)
-- Press F5 in-game to toggle Super Jump & Speed (safe test mod for GitHub sync).

local superMode = false
local pendingToggle = false
local lastKeyTime = 0.0
local tickInFlight = false

local origJumpZ = nil
local origWalkSpeed = nil

local function log(msg)
    print("[SyncTestMod] " .. msg .. "\n")
end

local function getMovementComponent()
    local pc = FindFirstOf("PlayerController")
    if not pc or not pc:IsValid() then return nil end

    local okP, pawn = pcall(function() return pc:K2_GetPawn() end)
    if not okP or not pawn or not pawn:IsValid() then return nil end

    local cls = pawn:GetClass()
    local fn = cls and cls:IsValid() and cls:GetFullName() or ""
    if not string.find(fn, "MainCharacter", 1, true) then return nil end

    local okM, cmc = pcall(function() return pawn.CharacterMovement end)
    if not okM or not cmc or not cmc:IsValid() then return nil end
    return cmc
end

local registerKey = RegisterKeyBindAsync or RegisterKeyBind
registerKey(Key.F5, function()
    local now = os.clock()
    if (now - lastKeyTime) < 0.30 then return end
    lastKeyTime = now
    pendingToggle = true
end)

log("v1.0 loaded! Press F5 in-game to toggle Super Jump & Speed.")

LoopAsync(150, function()
    if tickInFlight then return false end
    local doToggle = pendingToggle
    pendingToggle = false

    if not doToggle and not superMode then
        return false
    end

    tickInFlight = true
    ExecuteInGameThread(function()
        pcall(function()
            local cmc = getMovementComponent()
            if not cmc then
                if doToggle then
                    log("Enter the game world on foot first, then press F5.")
                end
                return
            end

            if doToggle then
                superMode = not superMode
                if superMode then
                    if origJumpZ == nil then origJumpZ = cmc.JumpZVelocity end
                    if origWalkSpeed == nil then origWalkSpeed = cmc.MaxWalkSpeed end
                    cmc.JumpZVelocity = 950.0
                    cmc.MaxWalkSpeed = 1200.0
                    log("SUPER MODE: ON (JumpZ=950, WalkSpeed=1200)")
                else
                    if origJumpZ ~= nil then cmc.JumpZVelocity = origJumpZ end
                    if origWalkSpeed ~= nil then cmc.MaxWalkSpeed = origWalkSpeed end
                    log("SUPER MODE: OFF (restored normal speed/jump)")
                end
            elseif superMode then
                -- Keep speed/jump active if ALS locomotion resets MaxWalkSpeed
                cmc.JumpZVelocity = 950.0
                cmc.MaxWalkSpeed = 1200.0
            end
        end)
        tickInFlight = false
    end)

    return false
end)
