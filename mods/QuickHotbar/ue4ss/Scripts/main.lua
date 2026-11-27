-- QuickHotbar v3.1 for Ranch Simulator (UE 5.7 / UE4SS v4.0+)
-- Built directly from decompiled WidgetComponent, MainCharacter3, BP_Magnum, BP_Rifle & GameGS bytecode!
-- Features:
--   - Instant 1-press switching on keys 1-6 + 0 with ZERO Tab wheel flash!
--   - Keeps Revolver & Rifle loaded whenever you haven't shot them empty (pulls honestly from your ammo reserve on first draw / after vehicle or save reload — zero ammo duplication!).
--   - Proper Build Book camera restore (never gets stuck in 1st person), ammo HUD updates, full Solo + Co-op support!
--
-- Keys (the exact 6 tools in Ranch Simulator + Empty Hands):
--   1 : Build Book          (State 1, Overlay 14 via ShowBuildingBook)
--   2 : Crowbar / Demolish  (State 2, Overlay 17 if HasCrowbar?)
--   3 : Revolver            (State 3, Overlay 15 + ammo HUD + auto-loaded)
--   4 : Rifle               (State 4, Overlay 16 + ammo HUD + auto-loaded)
--   5 : Shovel              (State 5, Overlay 21)
--   6 : Fishing Rod         (State 6, Overlay 22)
--   0 : Empty Hands         (State 0, Overlay 0)  — or press the active key again!

local config = require("config")

local pendingKey = nil
local tickInFlight = false
local ammoHooksRegistered = false

-- Per-weapon ammo tracking (never caches UObjects; tracks only integer counts!)
local weaponAmmoState = {
    magnum = { saved = nil, emptiedByShooting = false },
    rifle  = { saved = nil, emptiedByShooting = false },
}

local KEY_TO_TOOL = {
    [0] = { state = 0, name = "Hands (Empty)",      ownerFlag = nil,              overlay = 0,  rotMode = 1 },
    [1] = { state = 1, name = "Build Book",         ownerFlag = "HasHammer?",     overlay = 14, rotMode = 2 },
    [2] = { state = 2, name = "Demolish / Crowbar", ownerFlag = nil,              overlay = 17, rotMode = 2 },
    [3] = { state = 3, name = "Revolver",           ownerFlag = "HasWeapon?",     overlay = 15, rotMode = 1 },
    [4] = { state = 4, name = "Rifle",              ownerFlag = "HasPaintBrush?", overlay = 16, rotMode = 1 },
    [5] = { state = 5, name = "Shovel",             ownerFlag = "HasShovel?",     overlay = 21, rotMode = 1 },
    [6] = { state = 6, name = "Fishing Rod",        ownerFlag = "HasFishingRod?", overlay = 22, rotMode = 2 },
}

local function log(msg)
    if config.VerboseLog then
        print("[QuickHotbar] " .. msg .. "\n")
    end
end

local function classifyGunObj(gunObj)
    if not gunObj or not gunObj:IsValid() then return nil end
    local cls = gunObj:GetClass()
    local fn = cls and cls:IsValid() and cls:GetFullName() or ""
    if string.find(fn, "BP_Rifle", 1, true) then
        return "rifle"
    elseif string.find(fn, "BP_Magnum", 1, true) then
        return "magnum"
    end
    return nil
end

local function getActivePlayerContext()
    local pc = FindFirstOf("PlayerController")
    if not pc or not pc:IsValid() then return nil, nil, nil, nil end

    local okP, pawn = pcall(function() return pc:K2_GetPawn() end)
    if not okP or not pawn or not pawn:IsValid() then return nil, nil, nil, nil end
    local cls = pawn:GetClass()
    local fn = cls and cls:IsValid() and cls:GetFullName() or ""
    if not string.find(fn, "MainCharacter", 1, true) then return nil, nil, nil, nil end

    local okCur, curState = pcall(function() return pawn.CharRadialActionState end)
    curState = (okCur and type(curState) == "number") and curState or 0

    -- Ignore keys while cursor is visible (menus, shop, computer, chat),
    -- EXCEPT when Build Book (State == 1) is open so 1-6 / 0 can close or switch out of it!
    local okM, showCursor = pcall(function() return pc.bShowMouseCursor end)
    if okM and showCursor == true and curState ~= 1 then
        return nil, nil, nil, nil
    end

    local okSw, swimming = pcall(function()
        local cmc = pawn.CharacterMovement
        return cmc and cmc:IsValid() and cmc:IsSwimming()
    end)
    if okSw and swimming == true then return nil, nil, nil, nil end

    local okWC, wc = pcall(function() return pawn.WidgetComponent end)
    if not okWC or not wc or not wc:IsValid() then return nil, nil, nil, nil end

    local okH, hud = pcall(function() return wc.AimHudRef end)
    if not okH or not hud or not hud:IsValid() then hud = nil end

    return pc, pawn, wc, hud
end

local function isToolOwned(radial, flagName)
    if not flagName then return true end
    if not radial or not radial:IsValid() then return false end
    local ok, val = pcall(function() return radial[flagName] end)
    return ok and val == true
end

-- ============================================================================
-- HONEST AUTO-LOAD FOR REVOLVER & RIFLE (NEVER FORCES RELOAD UNLESS SHOT EMPTY)
-- ============================================================================
local function ensureWeaponLoaded(pawn, hud, isRifle)
    if not config.AutoLoadWeaponsOnEquip then return end
    if not pawn or not pawn:IsValid() then return end

    local key = isRifle and "rifle" or "magnum"
    local st = weaponAmmoState[key]
    local okG, gunRef = pcall(function() return isRifle and pawn.RifleRef or pawn.MagnumRef end)
    if not okG or not gunRef or not gunRef:IsValid() then return end

    local okC, curBullets = pcall(function() return gunRef.CurrentBullets end)
    local okM, maxBullets = pcall(function() return gunRef.MaxBullets end)
    if not okC or type(curBullets) ~= "number" then return end
    maxBullets = (okM and type(maxBullets) == "number" and maxBullets > 0) and maxBullets or 6

    -- Already has rounds chambered -> remember count & leave untouched!
    if curBullets > 0 then
        st.saved = curBullets
        st.emptiedByShooting = false
        return
    end

    -- Gun currently has 0 bullets in cylinder/magazine:
    -- Case 1: Player genuinely fired all rounds down to 0 -> respect empty gun (must press R to reload!)
    if st.emptiedByShooting then
        return
    end

    -- Case 2: Gun had rounds earlier in this session (e.g. reset by vehicle/respawn) -> restore without double-charging reserve!
    if st.saved and st.saved > 0 then
        local restore = math.min(st.saved, maxBullets)
        pcall(function() gunRef.CurrentBullets = restore end)
        if hud and hud:IsValid() then
            pcall(function() hud:UpdateCurrentBullets(restore) end)
        end
        log(string.format("Restored %s chambered bullets: %d/%d (no reserve deducted)", key, restore, maxBullets))
        return
    end

    -- Case 3: First equip after loading a save (game initializes CurrentBullets=0 even with reserve ammo!)
    -- Pull honestly from GameGS reserve via native DecreaseResource(need, 1, false, 0) — Solo & Co-op compatible!
    local gs = FindFirstOf("GameStateBase")
    if not gs or not gs:IsValid() then return end

    local isServer = false
    pcall(function() isServer = pawn:HasAuthority() end)
    local okAvail, avail = pcall(function()
        return isServer and gs.CurrentBulletsServer or gs.CurrentBulletsClients
    end)
    if not okAvail or type(avail) ~= "number" or avail <= 0 then return end

    local toLoad = math.min(maxBullets, avail)
    if toLoad <= 0 then return end

    local okDec = pcall(function()
        gs:DecreaseResource(toLoad * 1.0, 1, false, 0)
    end)
    if okDec then
        pcall(function() gunRef.CurrentBullets = toLoad end)
        st.saved = toLoad
        st.emptiedByShooting = false
        if hud and hud:IsValid() then
            pcall(function() hud:UpdateCurrentBullets(toLoad) end)
            pcall(function() hud:UpdateMaxBullets(math.max(0, avail - toLoad)) end)
        end
        log(string.format("Auto-loaded %s on equip: %d/%d from reserve (remaining reserve: %d)",
            key, toLoad, maxBullets, math.max(0, avail - toLoad)))
    end
end

local function updateGunAmmoHUD(pawn, hud, wc, isRifle)
    ensureWeaponLoaded(pawn, hud, isRifle)

    pcall(function() wc:ShowRifleBullets(true) end)
    if not hud or not hud:IsValid() then return end

    pcall(function()
        local gunRef = isRifle and pawn.RifleRef or pawn.MagnumRef
        if gunRef and gunRef:IsValid() then
            local curBullets = gunRef.CurrentBullets
            if type(curBullets) == "number" then
                hud:UpdateCurrentBullets(curBullets)
            end
        end
    end)

    pcall(function()
        local gs = FindFirstOf("GameStateBase")
        if gs and gs:IsValid() then
            local isServer = pawn:HasAuthority()
            local maxB = isServer and gs.CurrentBulletsServer or gs.CurrentBulletsClients
            if type(maxB) == "number" then
                hud:UpdateMaxBullets(maxB)
            end
        end
    end)

    pcall(function()
        hud:DisplayAdditionalWidget(4, true, FText("to reload"), 1)
    end)
end

-- Track real shots fired & real reloads (works for BOTH QuickHotbar AND vanilla Tab wheel!)
local function tryRegisterAmmoHooks()
    if ammoHooksRegistered then return end
    local magCls = StaticFindObject("/Game/weapon_pack/Blueprints/BP_Magnum.BP_Magnum_C")
    if not magCls or not magCls:IsValid() then return end
    ammoHooksRegistered = true

    -- Track every shot fired so we know if the player genuinely emptied the cylinder/mag
    pcall(function()
        RegisterHook("/Game/weapon_pack/Blueprints/BP_Magnum.BP_Magnum_C:DecrementBullet",
            function(selfParam)
                local gun = selfParam and selfParam:get() or nil
                local key = classifyGunObj(gun)
                if not key then return end
                -- Pre-hook sees count before decrement; after decrement it will be cur - 1
                local okC, cur = pcall(function() return gun.CurrentBullets end)
                if okC and type(cur) == "number" then
                    local afterShot = math.max(0, cur - 1)
                    weaponAmmoState[key].saved = afterShot
                    weaponAmmoState[key].emptiedByShooting = (afterShot <= 0)
                end
            end)
    end)

    -- Track manual reloads on Revolver
    pcall(function()
        RegisterHook("/Game/weapon_pack/Blueprints/BP_Magnum.BP_Magnum_C:ReloadBullets",
            function(selfParam, inParam)
                local gun = selfParam and selfParam:get() or nil
                local key = classifyGunObj(gun)
                if not key then return end
                local inVal = inParam and inParam:get() or 6
                if key == "magnum" then
                    local clamped = math.max(1, math.min(6, tonumber(inVal) or 6))
                    weaponAmmoState.magnum.saved = clamped
                    weaponAmmoState.magnum.emptiedByShooting = false
                end
            end)
    end)

    -- Track manual reloads on Rifle
    pcall(function()
        RegisterHook("/Game/weapon_pack/blueprints/BP_Rifle.BP_Rifle_C:ReloadBullets",
            function(selfParam, inParam)
                local gun = selfParam and selfParam:get() or nil
                if not gun or not gun:IsValid() then return end
                local okC, cur = pcall(function() return gun.CurrentBullets end)
                local okM, maxB = pcall(function() return gun.MaxBullets end)
                local add = tonumber(inParam and inParam:get()) or 1
                local afterReload = math.min((okM and maxB) or 5, ((okC and cur) or 0) + add)
                weaponAmmoState.rifle.saved = afterReload
                weaponAmmoState.rifle.emptiedByShooting = false
            end)
    end)

    -- Also auto-load if the player equips Revolver (3) or Rifle (4) via vanilla Tab wheel!
    pcall(function()
        RegisterHook("/Game/CoreFiles/MainBlueprints/MainCharacter3.MainCharacter3_C:ChangeRoundState",
            function(selfParam, stateParam)
                local pawn = selfParam and selfParam:get() or nil
                local newState = stateParam and stateParam:get() or nil
                if not pawn or not pawn:IsValid() or (newState ~= 3 and newState ~= 4) then return end
                local okL, isLocal = pcall(function() return pawn:IsLocallyControlled() end)
                if not okL or not isLocal then return end
                local hud = nil
                pcall(function()
                    local wc = pawn.WidgetComponent
                    if wc and wc:IsValid() then hud = wc.AimHudRef end
                end)
                ensureWeaponLoaded(pawn, hud, newState == 4)
            end)
    end)

    log("Weapon ammo-persistence hooks registered (Revolver & Rifle auto-load ready).")
end

local function switchHotbarKey(keyNum)
    if not config.Enabled then return end
    local tool = KEY_TO_TOOL[keyNum]
    if not tool then return end

    tryRegisterAmmoHooks()

    local pc, pawn, wc, hud = getActivePlayerContext()
    if not pawn or not wc then return end

    local radial = nil
    if hud then
        local okR, rad = pcall(function() return hud.RadialMenuGTA end)
        if okR and rad and rad:IsValid() then radial = rad end
    end

    if tool.ownerFlag then
        if radial then pcall(function() radial:UpdatePIEs() end) end
        if not isToolOwned(radial, tool.ownerFlag) then
            log(string.format("Key %d [%s] is locked (not bought yet).", keyNum, tool.name))
            return
        end
    end

    local okCur, prevState = pcall(function() return pawn.CharRadialActionState end)
    prevState = (okCur and type(prevState) == "number") and prevState or 0

    local targetTool = tool
    if config.ToggleToHandsOnRepeat and keyNum ~= 0 and prevState == tool.state then
        targetTool = KEY_TO_TOOL[0]
    end
    local targetState = targetTool.state

    if prevState == targetState then return end

    -- 1. If leaving Build Book (State 1 -> anything else), close Book & restore saved TempViewMode
    if prevState == 1 and targetState ~= 1 then
        pcall(function() wc:ShowBuildingBook(false) end)
        pcall(function() pawn.CanChangeCameraView = true end)
        pcall(function()
            local savedView = pawn.TempViewMode
            if type(savedView) == "number" then
                pawn:SetViewMode(savedView, false)
            end
        end)
    end

    -- 2. Common pre-switch cleanup (exact match to SelectFromRadialMenu [437..1082])
    pcall(function()
        local bComp = pawn.PlayerBuildingComponent
        if bComp and bComp:IsValid() then
            bComp:ClientSelectBuildMode(0)
        end
    end)
    if hud then
        pcall(function() hud:ClearAdditionalWidgets() end)
        pcall(function() hud:DisplayAdditionalWidget(4, false, FText(""), 0) end)
        pcall(function()
            local cui = hud.CharUI
            if cui and cui:IsValid() then cui:ShowHideDot(true) end
        end)
    end
    pcall(function() wc:ShowRifleBullets(false) end)
    pcall(function() pawn:CharManuallyDropAttachedActor() end)
    pcall(function() pawn:SetRotationMode(1, false) end)
    pcall(function() pawn:StopDemolishingAnimation() end)
    pcall(function()
        local fnStop = pawn["StopAnyMontage"]
        if fnStop then fnStop(pawn) end
    end)

    -- 3. Execute exact per-state branch (1-to-1 match to decompiled SelectFromRadialMenu [1714..4396])
    if targetState == 0 then
        pcall(function() pawn:ChangeRoundState(0) end)
        pcall(function() pawn:SetOverlayState(0, false) end)

    elseif targetState == 1 then
        pcall(function()
            if pawn.OverlayState == 17 then pawn:SetOverlayState(0, false) end
        end)
        pcall(function() pawn:ChangeRoundState(1) end)
        pcall(function() wc:ShowBuildingBook(true) end)

    elseif targetState == 2 then
        pcall(function()
            if pawn.OverlayState == 17 then pawn:SetOverlayState(0, false) end
        end)
        pcall(function() pawn:ChangeRoundState(2) end)
        local hasCrowbar = isToolOwned(radial, "HasCrowbar?")
        if hasCrowbar then
            pcall(function() pawn:SetOverlayState(17, false) end)
            pcall(function() pawn:SetRotationMode(2, false) end)
        else
            pcall(function() pawn:SetOverlayState(0, false) end)
        end

    elseif targetState == 3 then
        pcall(function() pawn:ChangeRoundState(3) end)
        updateGunAmmoHUD(pawn, hud, wc, false)
        pcall(function() pawn:SetOverlayState(15, false) end)
        if hud then
            pcall(function()
                local cui = hud.CharUI
                if cui and cui:IsValid() then cui:ShowHideDot(pawn.ViewMode == 0) end
            end)
        end

    elseif targetState == 4 then
        pcall(function() pawn:ChangeRoundState(4) end)
        updateGunAmmoHUD(pawn, hud, wc, true)
        pcall(function() pawn:SetOverlayState(16, false) end)
        if hud then
            pcall(function()
                local cui = hud.CharUI
                if cui and cui:IsValid() then cui:ShowHideDot(pawn.ViewMode == 0) end
            end)
        end

    elseif targetState == 5 then
        pcall(function() pawn:ChangeRoundState(5) end)
        pcall(function() pawn:SetOverlayState(21, false) end)

    elseif targetState == 6 then
        pcall(function() pawn:ChangeRoundState(6) end)
        pcall(function() pawn:SetOverlayState(22, false) end)
        pcall(function() pawn:SetRotationMode(2, false) end)
    end

    -- 4. Common post-switch cleanup
    pcall(function()
        local fnMoney = wc["Show/HideBuildingMoney"]
        if fnMoney then fnMoney(wc, false) end
    end)
    if targetState ~= 1 then
        pcall(function() wc:HideCursor() end)
    end
    pcall(function()
        local fnFish = pawn["Destroy Fishing Projectile"]
        if fnFish then fnFish(pawn) end
    end)
    pcall(function()
        local fnLights = pawn["DisableAllPreviewLights"]
        if fnLights then fnLights(pawn) end
    end)

    log(string.format("Switched %d -> %d [%s] (Overlay=%s)",
        prevState, targetState, targetTool.name, tostring(targetTool.overlay)))
end

-- Zero-race single-queue keybinds (1-6 + 0)
local registerKey = RegisterKeyBindAsync or RegisterKeyBind

registerKey(Key.ONE,   function() pendingKey = 1 end)
registerKey(Key.TWO,   function() pendingKey = 2 end)
registerKey(Key.THREE, function() pendingKey = 3 end)
registerKey(Key.FOUR,  function() pendingKey = 4 end)
registerKey(Key.FIVE,  function() pendingKey = 5 end)
registerKey(Key.SIX,   function() pendingKey = 6 end)
registerKey(Key.ZERO,  function() pendingKey = 0 end)

local lastHookTry = 0
LoopAsync(40, function()
    if tickInFlight then return false end
    local now = os.clock()
    if pendingKey == nil then
        if ammoHooksRegistered or (now - lastHookTry) < 2.0 then
            return false
        end
        lastHookTry = now
    end

    local k = pendingKey
    pendingKey = nil
    tickInFlight = true
    ExecuteInGameThread(function()
        if not ammoHooksRegistered then
            pcall(tryRegisterAmmoHooks)
        end
        if k ~= nil then
            pcall(switchHotbarKey, k)
        end
        tickInFlight = false
    end)
    return false
end)

log("QuickHotbar v3.1 Loaded! (1=BuildBook, 2=Crowbar, 3=Revolver, 4=Rifle, 5=Shovel, 6=FishingRod, 0=Hands + Auto-Loaded Guns)")
