-- UkrainianRadio v1.0 (Live Ukrainian FM via Radio Browser API in ALL cars!) for Ranch Simulator (UE 5.7 / UE4SS v4.0+)
--   - Works in EVERY vehicle (starter car, SUV, truck, van, sportcar, AND all hijacked cars!).
--   - Uses the exact same native car radio controls:
--       * R        = Toggle Ukrainian Radio ON / OFF while driving
--       * Tab      = Next Ukrainian station (fetched live from Radio Browser API!)
--       * PageUp   = Volume Up (+10%)
--       * PageDown = Volume Down (-10%)
--   - Automatically stops when you exit the car, and mutes vanilla in-game radio so they never overlap.
--   - Also disables radio-tower signal loss (bAffectedBySignal = false) on all cars so vanilla radio
--     works everywhere on the map if UseUkrainianRadio = false in config.lua!

local config = require("config")

-- Resolve this mod's Scripts directory dynamically (works for both you and your friend regardless of Steam path!)
local function getScriptsDir()
    local src = debug.getinfo(1, "S").source or ""
    if string.sub(src, 1, 1) == "@" then
        src = string.sub(src, 2)
    end
    local dir = string.match(src, "^(.*)[\\/][^\\/]+$")
    return dir or "."
end

local SCRIPTS_DIR = getScriptsDir()
local CMD_FILE    = SCRIPTS_DIR .. "\\radio_cmd.txt"
local CACHE_FILE  = SCRIPTS_DIR .. "\\stations_cache.txt"
local VBS_FILE    = SCRIPTS_DIR .. "\\launch_radio.vbs"

local tickInFlight = false
local pendingAction = nil -- "TOGGLE" | "NEXT" | "VOL_UP" | "VOL_DOWN"
local radioOn = false
local currentStationIdx = 1
local currentVolume = config.DefaultVolume or 45
local stations = {}       -- { { idx, name, url }, ... }
local cmdSeq = 0
local daemonLaunched = false
local wasInCar = false
local lastKeyTime = 0.0
local fixedRadioAddrs = {} -- [addr] = true

local function log(msg)
    if config.VerboseLog then
        print("[UkrainianRadio] " .. msg .. "\n")
    end
end

local function writeRadioCmd(cmdStr)
    cmdSeq = cmdSeq + 1
    local ok = pcall(function()
        local f = io.open(CMD_FILE, "w")
        if f then
            -- Append unique sequence comment? No, daemon checks raw ~= lastCmdText, so include seq as 4th field!
            f:write(cmdStr .. "|" .. tostring(cmdSeq))
            f:close()
        end
    end)
    return ok
end

local function loadStationsCache()
    local loaded = {}
    pcall(function()
        local f = io.open(CACHE_FILE, "r")
        if not f then return end
        for line in f:lines() do
            local idx, name, url = string.match(line, "^(%d+)|([^|]+)|(.+)$")
            if idx and name then
                loaded[#loaded + 1] = { idx = tonumber(idx), name = name, url = url }
            end
        end
        f:close()
    end)
    if #loaded > 0 then
        stations = loaded
    end
end

local function launchDaemonOnce()
    if daemonLaunched or not config.UseUkrainianRadio then return end
    daemonLaunched = true
    -- Clear old command file first
    pcall(function()
        local f = io.open(CMD_FILE, "w")
        if f then f:write("") f:close() end
    end)
    -- Launch completely hidden via WScript.Shell (0 = no window flash, no focus steal!)
    pcall(function()
        os.execute('start "" /B wscript.exe //Nologo "' .. VBS_FILE .. '"')
    end)
    log("Launched hidden Radio Browser API daemon (UA stations).")
end

local function getDrivenVehicle()
    local pc = FindFirstOf("PlayerController")
    if not pc or not pc:IsValid() then return nil, nil end

    local okM, showCursor = pcall(function() return pc.bShowMouseCursor end)
    if okM and showCursor == true then return pc, nil end

    local okP, pawn = pcall(function() return pc:K2_GetPawn() end)
    if not okP or not pawn or not pawn:IsValid() then return pc, nil end

    local cls = pawn:GetClass()
    local fn = (cls and cls:IsValid()) and (cls:GetFullName() or "") or ""
    if string.find(fn, "Vehicle", 1, true) or string.find(fn, "BP_AV_", 1, true) then
        return pc, pawn
    end
    return pc, nil
end

-- Ensure car's native BP_CarRadio works everywhere (no tower signal loss) & mute it when UkrainianRadio is playing
local function syncNativeCarRadio(car, muteNative)
    if not car or not car:IsValid() then return end
    pcall(function()
        local cr = car.BP_CarRadio
        if not cr or not cr:IsValid() then
            -- Fallback: check RadioChild's ChildActor
            local rc = car.RadioChild
            if rc and rc:IsValid() then
                cr = rc.ChildActor
            end
        end
        if not cr or not cr:IsValid() then return end

        local addr = cr:GetAddress()
        if not fixedRadioAddrs[addr] then
            fixedRadioAddrs[addr] = true
            pcall(function() cr.bAffectedBySignal = false end)
            pcall(function() cr.defaultSignalSetting = false end)
        end

        if muteNative then
            pcall(function()
                if cr.bTurnedOn == true then
                    cr:TurnOff()
                end
            end)
            pcall(function()
                local ma = cr.MainAudio
                if ma and ma:IsValid() then ma:Stop() end
            end)
            pcall(function()
                local sa = cr.StaticAudio
                if sa and sa:IsValid() then sa:Stop() end
            end)
            pcall(function()
                car["RadioTurnOn?"] = false
            end)
        end
    end)
end

local function playRadioClickSound(car)
    if not car or not car:IsValid() then return end
    pcall(function()
        local cr = car.BP_CarRadio
        if not cr or not cr:IsValid() then
            local rc = car.RadioChild
            if rc and rc:IsValid() then cr = rc.ChildActor end
        end
        if cr and cr:IsValid() then
            local btn = cr["cassette-player-button-1"]
            if btn and btn:IsValid() then btn:Play(0.0) end
        end
    end)
end

local function getStationLabel(idx)
    if #stations == 0 then loadStationsCache() end
    if stations[idx] then
        return string.format("#%d/%d %s", idx, #stations, stations[idx].name)
    end
    return string.format("#%d (UA Radio)", idx)
end

local function handleRadioAction(action)
    if not config.Enabled then return end
    local _, car = getDrivenVehicle()
    if not car then return end

    if not config.UseUkrainianRadio then
        -- Vanilla mode: just ensure native radio has full signal everywhere
        syncNativeCarRadio(car, false)
        return
    end

    launchDaemonOnce()
    if #stations == 0 then loadStationsCache() end
    local total = (#stations > 0) and #stations or 11

    if action == "TOGGLE" then
        radioOn = not radioOn
        playRadioClickSound(car)
        syncNativeCarRadio(car, true)
        if radioOn then
            writeRadioCmd(string.format("PLAY|%d|%d", currentStationIdx, currentVolume))
            log("ON -> " .. getStationLabel(currentStationIdx) .. " (vol=" .. tostring(currentVolume) .. "%)")
        else
            writeRadioCmd("STOP")
            log("OFF")
        end
    elseif action == "NEXT" then
        if not radioOn then
            radioOn = true
        else
            currentStationIdx = (currentStationIdx % total) + 1
        end
        playRadioClickSound(car)
        syncNativeCarRadio(car, true)
        writeRadioCmd(string.format("PLAY|%d|%d", currentStationIdx, currentVolume))
        log("SWITCH -> " .. getStationLabel(currentStationIdx))
    elseif action == "VOL_UP" then
        currentVolume = math.min(100, currentVolume + (config.VolumeStep or 10))
        writeRadioCmd(string.format("VOL|%d", currentVolume))
        log("Volume -> " .. tostring(currentVolume) .. "%")
    elseif action == "VOL_DOWN" then
        currentVolume = math.max(0, currentVolume - (config.VolumeStep or 10))
        writeRadioCmd(string.format("VOL|%d", currentVolume))
        log("Volume -> " .. tostring(currentVolume) .. "%")
    end
end

-- Keybinds: same native R (toggle radio) & Tab (switch station), plus PageUp / PageDown for volume
local registerKey = RegisterKeyBindAsync or RegisterKeyBind

local function queueKey(act)
    local now = os.clock()
    if (now - lastKeyTime) < 0.20 then return end
    lastKeyTime = now
    pendingAction = act
end

registerKey(Key.R, function() queueKey("TOGGLE") end)
registerKey(Key.TAB, function() queueKey("NEXT") end)
registerKey(Key.PAGE_UP, function() queueKey("VOL_UP") end)
registerKey(Key.PAGE_DOWN, function() queueKey("VOL_DOWN") end)

-- Launch daemon cleanly after short startup delay so station list is cached before you even enter a car!
local startedAt = os.clock()

LoopAsync(120, function()
    if not config.Enabled or tickInFlight then return false end
    local now = os.clock()

    if not daemonLaunched and config.UseUkrainianRadio and (now - startedAt) > 2.5 then
        launchDaemonOnce()
    end

    local act = pendingAction
    pendingAction = nil

    tickInFlight = true
    ExecuteInGameThread(function()
        local _, car = getDrivenVehicle()
        local inCar = (car ~= nil)

        if inCar then
            if act then
                pcall(handleRadioAction, act)
            end
            -- Keep vanilla car radio muted while UkrainianRadio is active (and signal-free otherwise)
            if config.UseUkrainianRadio then
                syncNativeCarRadio(car, true)
            else
                syncNativeCarRadio(car, false)
            end
        else
            -- Exited vehicle -> automatically stop Ukrainian radio!
            if wasInCar and radioOn and config.StopOnCarExit then
                radioOn = false
                writeRadioCmd("STOP")
                log("Exited car -> radio stopped.")
            end
        end

        wasInCar = inCar
        tickInFlight = false
    end)
    return false
end)

log("UkrainianRadio v1.0 Loaded! (R = Toggle UA FM, Tab = Next Station, PageUp/PageDown = Volume, Radio Browser API)")
