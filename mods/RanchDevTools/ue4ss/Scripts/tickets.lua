-- RanchDevTools - Dev Ticket & Object/Area Pinning System
-- Pins exact actor IDs (including RanchAutomation spawned props/veins),
-- single/multi-point terrain areas, camera POV, and saves structured tickets.

local M = {}

local FALLBACK_CENTERS = {
    scrapyard = { X = 146480.0,  Y = -50585.9, Z = -36142.7 },
    quarry    = { X = -35612.3,  Y = -93702.6, Z = -43883.8 },
    saltflat  = { X = -143882.3, Y = 81878.4,  Z = -41879.7 },
    mine      = { X = 106287.5,  Y = 91629.8,  Z = -43090.6 },
}

local PRIMARY_TICKETS_FILE = "D:\\Antigravity\\Mods\\dev_tickets\\tickets.json"
local fallbackTicketsFile  = nil
local spawnedIdsFile       = nil
local activeTicketsFile    = PRIMARY_TICKETS_FILE

local siteCenters   = {}
local spawnedActors = {}
local lastIdsLoadAt = 0

local savedTickets    = {}
local ticketSeq       = 0
local ARRAY_MT        = { __is_json_array = true }
local previewTicketId = nil
local previewGeomCache = nil

local STATUS_LABELS = {
    open     = "Открыт",
    review   = "На проверку",
    resolved = "На проверку",
    rework   = "Доработка",
    verified = "Принят",
}
M.STATUS_LABELS = STATUS_LABELS

local RADII = { 5, 10, 20, 35, 50 }

local draft = {
    category       = "general",
    objects        = {},
    areaPoints     = {},
    areaRadiusM    = 20.0,
    takeScreenshot = true,
    comment        = "",
    _geomCache     = nil,
}

local function asArray(t)
    t = t or {}
    return setmetatable(t, ARRAY_MT)
end

local function round2(v)
    return math.floor((tonumber(v) or 0.0) * 100.0 + 0.5) / 100.0
end

local function round1(v)
    return math.floor((tonumber(v) or 0.0) * 10.0 + 0.5) / 10.0
end

-- ============================================================================
-- Self-contained UTF-8 JSON Encoder & Decoder
-- ============================================================================
local function jsonEscape(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\")
         :gsub('"', '\\"')
         :gsub("\r", "\\r")
         :gsub("\n", "\\n")
         :gsub("\t", "\\t")
    return '"' .. s .. '"'
end

local function isArrayTable(t)
    if getmetatable(t) == ARRAY_MT then return true end
    local count = 0
    local maxIdx = 0
    for k in pairs(t) do
        if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then
            return false
        end
        count = count + 1
        if k > maxIdx then maxIdx = k end
    end
    return count > 0 and count == maxIdx
end

local function encodeJsonValue(val, indent)
    local tv = type(val)
    if val == nil then
        return "null"
    elseif tv == "boolean" then
        return val and "true" or "false"
    elseif tv == "number" then
        if val ~= val or val == math.huge or val == -math.huge then
            return "0"
        end
        if math.abs(val - math.floor(val)) < 1e-9 and math.abs(val) < 1e12 then
            return string.format("%d", math.floor(val))
        end
        return string.format("%.2f", val)
    elseif tv == "string" then
        return jsonEscape(val)
    elseif tv == "table" then
        local pad = string.rep("  ", indent)
        local padIn = string.rep("  ", indent + 1)
        if isArrayTable(val) then
            if #val == 0 then return "[]" end
            local items = {}
            for i = 1, #val do
                items[i] = padIn .. encodeJsonValue(val[i], indent + 1)
            end
            return "[\n" .. table.concat(items, ",\n") .. "\n" .. pad .. "]"
        else
            local keys = {}
            for k in pairs(val) do
                if type(k) == "string" and k:sub(1, 1) ~= "_" then
                    keys[#keys + 1] = k
                end
            end
            if #keys == 0 then return "{}" end
            table.sort(keys)
            local items = {}
            for i = 1, #keys do
                local k = keys[i]
                items[#items + 1] = padIn .. jsonEscape(k) .. ": " .. encodeJsonValue(val[k], indent + 1)
            end
            return "{\n" .. table.concat(items, ",\n") .. "\n" .. pad .. "}"
        end
    end
    return "null"
end

local function utf8FromCodepoint(cp)
    if cp < 0x80 then
        return string.char(cp)
    elseif cp < 0x800 then
        return string.char(
            0xC0 + math.floor(cp / 0x40),
            0x80 + (cp % 0x40)
        )
    elseif cp < 0x10000 then
        return string.char(
            0xE0 + math.floor(cp / 0x1000),
            0x80 + (math.floor(cp / 0x40) % 0x40),
            0x80 + (cp % 0x40)
        )
    end
    return "?"
end

local function decodeJson(str)
    if type(str) ~= "string" or str == "" then return nil end
    local len = #str
    local pos = 1

    local function skipWs()
        while pos <= len do
            local b = str:byte(pos)
            if b == 32 or b == 9 or b == 10 or b == 13 then
                pos = pos + 1
            else
                break
            end
        end
    end

    local parseValue

    local function parseString()
        pos = pos + 1 -- skip opening "
        local out = {}
        while pos <= len do
            local c = str:sub(pos, pos)
            if c == '"' then
                pos = pos + 1
                return table.concat(out)
            elseif c == "\\" then
                pos = pos + 1
                local esc = str:sub(pos, pos)
                if esc == '"' or esc == "\\" or esc == "/" then
                    out[#out + 1] = esc
                elseif esc == "n" then
                    out[#out + 1] = "\n"
                elseif esc == "r" then
                    out[#out + 1] = "\r"
                elseif esc == "t" then
                    out[#out + 1] = "\t"
                elseif esc == "b" then
                    out[#out + 1] = "\b"
                elseif esc == "f" then
                    out[#out + 1] = "\f"
                elseif esc == "u" then
                    local hex = str:sub(pos + 1, pos + 4)
                    local cp = tonumber(hex, 16)
                    if cp then
                        out[#out + 1] = utf8FromCodepoint(cp)
                        pos = pos + 4
                    end
                else
                    out[#out + 1] = esc
                end
                pos = pos + 1
            else
                out[#out + 1] = c
                pos = pos + 1
            end
        end
        return table.concat(out)
    end

    local function parseNumber()
        local start = pos
        local numStr = str:match("^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
        if not numStr or numStr == "" then return 0 end
        pos = start + #numStr
        return tonumber(numStr) or 0
    end

    local function parseArray()
        pos = pos + 1 -- skip [
        local arr = asArray({})
        skipWs()
        if str:sub(pos, pos) == "]" then
            pos = pos + 1
            return arr
        end
        while pos <= len do
            arr[#arr + 1] = parseValue()
            skipWs()
            local ch = str:sub(pos, pos)
            if ch == "," then
                pos = pos + 1
            elseif ch == "]" then
                pos = pos + 1
                break
            else
                break
            end
        end
        return arr
    end

    local function parseObject()
        pos = pos + 1 -- skip {
        local obj = {}
        skipWs()
        if str:sub(pos, pos) == "}" then
            pos = pos + 1
            return obj
        end
        while pos <= len do
            skipWs()
            if str:sub(pos, pos) ~= '"' then break end
            local k = parseString()
            skipWs()
            if str:sub(pos, pos) == ":" then pos = pos + 1 end
            obj[k] = parseValue()
            skipWs()
            local ch = str:sub(pos, pos)
            if ch == "," then
                pos = pos + 1
            elseif ch == "}" then
                pos = pos + 1
                break
            else
                break
            end
        end
        return obj
    end

    parseValue = function()
        skipWs()
        local ch = str:sub(pos, pos)
        if ch == '"' then
            return parseString()
        elseif ch == "{" then
            return parseObject()
        elseif ch == "[" then
            return parseArray()
        elseif ch == "t" and str:sub(pos, pos + 3) == "true" then
            pos = pos + 4
            return true
        elseif ch == "f" and str:sub(pos, pos + 4) == "false" then
            pos = pos + 5
            return false
        elseif ch == "n" and str:sub(pos, pos + 3) == "null" then
            pos = pos + 4
            return nil
        else
            return parseNumber()
        end
    end

    local ok, res = pcall(parseValue)
    if ok then return res end
    return nil
end

-- ============================================================================
-- Spawned IDs Registry & Site Local Coordinate Helpers
-- ============================================================================
local function refreshSpawnedIds(force)
    local now = os.time()
    if not force and (now - lastIdsLoadAt) < 2 then return end
    lastIdsLoadAt = now

    for k, v in pairs(FALLBACK_CENTERS) do
        if not siteCenters[k] then
            siteCenters[k] = { X = v.X, Y = v.Y, Z = v.Z }
        end
    end

    if not spawnedIdsFile then return end
    local f = io.open(spawnedIdsFile, "r")
    if not f then return end
    local raw = f:read("*a")
    f:close()
    local parsed = decodeJson(raw)
    if type(parsed) ~= "table" then return end

    if type(parsed.centers) == "table" then
        for locId, c in pairs(parsed.centers) do
            if type(c) == "table" and c.X and c.Y and c.Z then
                siteCenters[locId] = { X = tonumber(c.X), Y = tonumber(c.Y), Z = tonumber(c.Z) }
            end
        end
    end
    if type(parsed.actors) == "table" then
        spawnedActors = parsed.actors
    end
end

local function detectNearestSite(loc)
    refreshSpawnedIds(false)
    if not loc or not loc.X or not loc.Y then return "world", nil end
    local bestName = "world"
    local bestCenter = nil
    local bestD2 = math.huge
    for name, c in pairs(siteCenters) do
        local dx = loc.X - c.X
        local dy = loc.Y - c.Y
        local d2 = dx * dx + dy * dy
        if d2 < bestD2 then
            bestD2 = d2
            bestName = name
            bestCenter = c
        end
    end
    -- Within 600 m of a site center -> attribute to that site
    if bestCenter and bestD2 <= (60000.0 * 60000.0) then
        return bestName, bestCenter
    end
    return "world", nil
end

local function toLocalMeters(worldLoc, siteName)
    if not worldLoc then return nil end
    local c = siteName and siteCenters[siteName] or nil
    if not c then
        local nearName, nearC = detectNearestSite(worldLoc)
        c = nearC
        siteName = nearName
    end
    if not c then return nil end
    return {
        dx = round2((worldLoc.X - c.X) / 100.0),
        dy = round2((worldLoc.Y - c.Y) / 100.0),
        dz = round2((worldLoc.Z - c.Z) / 100.0),
    }
end

local function getActorFName(actor)
    if not actor or not actor:IsValid() then return nil end
    local ok, fn = pcall(function() return actor:GetFName():ToString() end)
    if ok and fn and fn ~= "" then return fn end
    return nil
end

local function getActorClassName(actor)
    if not actor or not actor:IsValid() then return "Unknown" end
    local ok, cn = pcall(function() return actor:GetClass():GetFName():ToString() end)
    if ok and cn and cn ~= "" then return cn end
    return "Unknown"
end

local function getActorMeshPath(actor)
    if not actor or not actor:IsValid() then return nil end
    local meshPath = nil
    pcall(function()
        local comp = actor.StaticMeshComponent
        if not (comp and comp:IsValid()) and actor.GetComponentByClass then
            local smcCls = StaticFindObject("/Script/Engine.StaticMeshComponent")
            if smcCls then comp = actor:GetComponentByClass(smcCls) end
        end
        if comp and comp:IsValid() then
            local sm = comp.StaticMesh
            if sm and sm:IsValid() then
                local full = sm:GetFullName() or ""
                meshPath = full:match("^%S+%s+(.+)$") or full
            end
        end
    end)
    return meshPath
end

local function isLandscapeOrTerrain(fname, clsName)
    local s = string.lower(tostring(fname or "") .. " " .. tostring(clsName or ""))
    return string.find(s, "landscape", 1, true) ~= nil
        or string.find(s, "terrain", 1, true) ~= nil
end

function M.lookupActorMeta(actor)
    if not actor or not actor:IsValid() then return nil end
    refreshSpawnedIds(false)
    local fn = getActorFName(actor)
    if not fn then return nil end
    local reg = spawnedActors[fn]
    if reg then
        return {
            actor_fname = fn,
            ra_id       = reg.id,
            ra_key      = reg.key,
            site        = reg.site,
            dx_m        = reg.dx_m,
            dy_m        = reg.dy_m,
        }
    end
    return { actor_fname = fn }
end

-- ============================================================================
-- Ticket Storage (D:\Antigravity\Mods\dev_tickets\tickets.json)
-- ============================================================================
local function loadSavedTickets()
    savedTickets = asArray({})
    local paths = { PRIMARY_TICKETS_FILE }
    if fallbackTicketsFile then paths[#paths + 1] = fallbackTicketsFile end

    for _, path in ipairs(paths) do
        local f = io.open(path, "r")
        if f then
            local raw = f:read("*a")
            f:close()
            local parsed = decodeJson(raw)
            if type(parsed) == "table" and type(parsed.tickets) == "table" then
                savedTickets = asArray(parsed.tickets)
                activeTicketsFile = path
                return
            end
        end
    end
end

local function writeSavedTickets()
    local payload = {
        version = 1,
        updated_at = os.date("%Y-%m-%d %H:%M:%S"),
        count = #savedTickets,
        tickets = asArray(savedTickets),
    }
    local encoded = encodeJsonValue(payload, 0) .. "\n"

    local f, err = io.open(PRIMARY_TICKETS_FILE, "w")
    if f then
        f:write(encoded)
        f:close()
        activeTicketsFile = PRIMARY_TICKETS_FILE
        return true, PRIMARY_TICKETS_FILE
    end

    if fallbackTicketsFile then
        local fb, fbErr = io.open(fallbackTicketsFile, "w")
        if fb then
            fb:write(encoded)
            fb:close()
            activeTicketsFile = fallbackTicketsFile
            return true, fallbackTicketsFile
        end
        return false, tostring(fbErr or err)
    end
    return false, tostring(err)
end

-- ============================================================================
-- Initialization & Public Draft Operations
-- ============================================================================
function M.init(scriptDir, autoDir)
    fallbackTicketsFile = (scriptDir or "") .. "dev_tickets.json"
    spawnedIdsFile = (autoDir or ((scriptDir or "") .. "..\\..\\RanchAutomation\\Scripts\\")) .. "ranch_automation_spawned_ids.json"
    refreshSpawnedIds(true)
    loadSavedTickets()
end

function M.getCategories()
    return {}
end

function M.getCategory()
    return draft.category
end

function M.setCategory(catId)
    draft.category = catId or "general"
end

function M.getRadiusM()
    return draft.areaRadiusM
end

function M.setRadiusM(r)
    draft.areaRadiusM = tonumber(r) or 20.0
    draft._geomCache = nil
end

function M.stepRadius(delta)
    local cur = draft.areaRadiusM or 20.0
    local bestIdx = 3
    local bestDiff = math.huge
    for i = 1, #RADII do
        local d = math.abs(RADII[i] - cur)
        if d < bestDiff then
            bestDiff = d
            bestIdx = i
        end
    end
    local nextIdx = math.max(1, math.min(#RADII, bestIdx + (delta >= 0 and 1 or -1)))
    draft.areaRadiusM = RADII[nextIdx]
    draft._geomCache = nil
    return draft.areaRadiusM
end

function M.getTakeScreenshot()
    return draft.takeScreenshot
end

function M.toggleScreenshot()
    draft.takeScreenshot = not draft.takeScreenshot
    return draft.takeScreenshot
end

function M.getTicketCount()
    return #savedTickets
end

function M.getTicketsFilePath()
    return activeTicketsFile
end

function M.getDraftCounts()
    return #draft.objects, #draft.areaPoints
end

function M.pickObject(traceRes)
    if not traceRes or not traceRes.location then
        return false, "Прицел не попал ни в один объект."
    end
    local actor = traceRes.actor
    if not actor or not actor:IsValid() then
        return false, "Под прицелом нет актёра (для области жмите F8)."
    end

    local fn = getActorFName(actor)
    local clsName = getActorClassName(actor)
    if not fn or isLandscapeOrTerrain(fn, clsName) then
        return false, "Под прицелом ландшафт — отметьте точкой области (F8)."
    end

    if previewTicketId then
        previewTicketId = nil
        previewGeomCache = nil
    end
    for i = #draft.objects, 1, -1 do
        if draft.objects[i].actor_fname == fn then
            local removed = draft.objects[i]
            table.remove(draft.objects, i)
            draft._geomCache = nil
            local label = removed.ra_id or removed.actor_fname
            return true, string.format("Убран объект: %s (осталось %d)", label, #draft.objects)
        end
    end

    refreshSpawnedIds(true)
    local reg = spawnedActors[fn]
    local aLoc = traceRes.location
    pcall(function()
        local l = actor:K2_GetActorLocation()
        if l then aLoc = l end
    end)
    local aRot = { Pitch = 0, Yaw = 0, Roll = 0 }
    pcall(function()
        local r = actor:K2_GetActorRotation()
        if r then aRot = r end
    end)
    local aScale = { X = 1, Y = 1, Z = 1 }
    pcall(function()
        local s = actor:GetActorScale3D()
        if s then aScale = s end
    end)

    local siteName = (reg and reg.site) or select(1, detectNearestSite(aLoc))
    local localM = toLocalMeters(aLoc, siteName)
    if not localM and reg and reg.dx_m and reg.dy_m then
        localM = { dx = round2(reg.dx_m), dy = round2(reg.dy_m), dz = 0.0 }
    end

    local hitLoc = traceRes.location
    local entry = {
        actor_fname = fn,
        ra_id       = reg and reg.id or nil,
        ra_key      = reg and reg.key or nil,
        site        = siteName,
        class       = clsName,
        mesh        = getActorMeshPath(actor),
        world       = { x = round1(aLoc.X), y = round1(aLoc.Y), z = round1(aLoc.Z) },
        hit_world   = { x = round1(hitLoc.X), y = round1(hitLoc.Y), z = round1(hitLoc.Z) },
        local_m     = localM,
        rot         = { pitch = round1(aRot.Pitch), yaw = round1(aRot.Yaw), roll = round1(aRot.Roll) },
        scale       = { x = round2(aScale.X), y = round2(aScale.Y), z = round2(aScale.Z) },
        _drawPos    = { X = hitLoc.X, Y = hitLoc.Y, Z = hitLoc.Z },
    }
    draft.objects[#draft.objects + 1] = entry
    draft._geomCache = nil

    local tag = entry.ra_id or entry.ra_key or fn
    return true, string.format("+ Объект: %s (всего %d)", tag, #draft.objects)
end

function M.addAreaPoint(traceRes)
    if not traceRes or not traceRes.location then
        return false, "Прицел не попал в поверхность (дистанция до 300 м)."
    end

    local hitLoc = traceRes.location
    local actor = traceRes.actor
    local fn = (actor and actor:IsValid()) and getActorFName(actor) or nil
    local clsName = (actor and actor:IsValid()) and getActorClassName(actor) or nil
    local isGround = (not fn) or isLandscapeOrTerrain(fn, clsName)

    refreshSpawnedIds(false)
    local reg = (fn and not isGround) and spawnedActors[fn] or nil
    local siteName = (reg and reg.site) or select(1, detectNearestSite(hitLoc))
    local localM = toLocalMeters(hitLoc, siteName)

    local idx = #draft.areaPoints + 1
    draft.areaPoints[idx] = {
        index       = idx,
        site        = siteName,
        hit_kind    = isGround and "ground" or "object",
        actor_fname = (not isGround) and fn or nil,
        ra_id       = reg and reg.id or nil,
        world       = { x = round1(hitLoc.X), y = round1(hitLoc.Y), z = round1(hitLoc.Z) },
        local_m     = localM,
        _drawPos    = { X = hitLoc.X, Y = hitLoc.Y, Z = hitLoc.Z },
    }
    draft._geomCache = nil
    previewTicketId = nil
    previewGeomCache = nil

    local locText = localM
        and string.format("%s dx=%.1f dy=%.1f", siteName, localM.dx, localM.dy)
        or string.format("X=%.0f Y=%.0f", hitLoc.X, hitLoc.Y)
    return true, string.format("+ Точка области #%d (%s)", idx, locText)
end

function M.undoAreaPoint()
    local n = #draft.areaPoints
    if n == 0 then return false, "Точек области нет." end
    table.remove(draft.areaPoints, n)
    draft._geomCache = nil
    return true, string.format("Удалена точка #%d (осталось %d)", n, #draft.areaPoints)
end

function M.clearArea()
    draft.areaPoints = {}
    draft._geomCache = nil
    return true, "Точки области очищены."
end

function M.clearObjects()
    draft.objects = {}
    draft._geomCache = nil
    return true, "Список объектов очищен."
end

function M.clearDraft()
    draft.objects = {}
    draft.areaPoints = {}
    draft.comment = ""
    draft._geomCache = nil
    return true, "Черновик тикета очищен."
end

local function buildAreaSummary(siteName)
    local pts = draft.areaPoints
    local n = #pts
    if n == 0 then
        return { mode = "none", points = asArray({}) }
    end

    local mode = "polygon"
    if n == 1 then
        mode = "circle"
    elseif n == 2 then
        mode = "line"
    end

    local sumX, sumY, sumZ = 0.0, 0.0, 0.0
    local minX, maxX = math.huge, -math.huge
    local minY, maxY = math.huge, -math.huge
    local cleanPts = asArray({})

    for i = 1, n do
        local p = pts[i]
        sumX = sumX + p.world.x
        sumY = sumY + p.world.y
        sumZ = sumZ + p.world.z
        local lm = p.local_m or toLocalMeters({ X = p.world.x, Y = p.world.y, Z = p.world.z }, siteName)
        if lm then
            if lm.dx < minX then minX = lm.dx end
            if lm.dx > maxX then maxX = lm.dx end
            if lm.dy < minY then minY = lm.dy end
            if lm.dy > maxY then maxY = lm.dy end
        end
        cleanPts[i] = {
            index       = p.index,
            hit_kind    = p.hit_kind,
            actor_fname = p.actor_fname,
            ra_id       = p.ra_id,
            world       = p.world,
            local_m     = lm,
        }
    end

    local centerW = { x = round1(sumX / n), y = round1(sumY / n), z = round1(sumZ / n) }
    local centerL = toLocalMeters({ X = centerW.x, Y = centerW.y, Z = centerW.z }, siteName)

    local area = {
        mode           = mode,
        center_world   = centerW,
        center_local_m = centerL,
        points         = cleanPts,
    }
    if n <= 2 then
        area.radius_m = draft.areaRadiusM
    end
    if minX < math.huge then
        area.bbox_local_m = {
            min_dx = minX, max_dx = maxX,
            min_dy = minY, max_dy = maxY,
        }
    end
    return area
end

function M.saveTicket(ctx, aimTrace, commentText)
    local trimmed = tostring(commentText or ""):match("^%s*(.-)%s*$") or ""
    if #draft.objects == 0 and #draft.areaPoints == 0 and trimmed == "" then
        return false, "Черновик пуст: отметьте объект (F7), точку области (F8) или напишите описание."
    end

    -- Choose primary site
    local siteName = "world"
    if #draft.objects > 0 and draft.objects[1].site and draft.objects[1].site ~= "world" then
        siteName = draft.objects[1].site
    elseif #draft.areaPoints > 0 and draft.areaPoints[1].site and draft.areaPoints[1].site ~= "world" then
        siteName = draft.areaPoints[1].site
    elseif ctx and ctx.loc then
        siteName = select(1, detectNearestSite(ctx.loc))
    end

    local camData = nil
    if ctx and ctx.loc then
        local rot = ctx.rot or { Pitch = 0, Yaw = 0, Roll = 0 }
        local fwd = ctx.fwd or { X = 1, Y = 0, Z = 0 }
        camData = {
            world   = { x = round1(ctx.loc.X), y = round1(ctx.loc.Y), z = round1(ctx.loc.Z) },
            local_m = toLocalMeters(ctx.loc, siteName),
            rot     = { pitch = round1(rot.Pitch), yaw = round1(rot.Yaw), roll = round1(rot.Roll) },
            forward = { x = round2(fwd.X), y = round2(fwd.Y), z = round2(fwd.Z) },
        }
    end

    local aimData = nil
    if aimTrace and aimTrace.location then
        local al = aimTrace.location
        local meta = M.lookupActorMeta(aimTrace.actor)
        aimData = {
            world       = { x = round1(al.X), y = round1(al.Y), z = round1(al.Z) },
            local_m     = toLocalMeters(al, siteName),
            actor_fname = meta and meta.actor_fname or nil,
            ra_id       = meta and meta.ra_id or nil,
        }
    end

    local cleanObjs = asArray({})
    for i = 1, #draft.objects do
        local o = draft.objects[i]
        cleanObjs[i] = {
            actor_fname = o.actor_fname,
            ra_id       = o.ra_id,
            ra_key      = o.ra_key,
            site        = o.site,
            class       = o.class,
            mesh        = o.mesh,
            world       = o.world,
            hit_world   = o.hit_world,
            local_m     = o.local_m,
            rot         = o.rot,
            scale       = o.scale,
        }
    end

    loadSavedTickets()
    ticketSeq = ticketSeq + 1
    local tId = string.format("T_%s_%02d", os.date("%Y%m%d_%H%M%S"), ticketSeq)
    local entry = {
        id             = tId,
        created_at     = os.date("%Y-%m-%d %H:%M:%S"),
        status         = "open",
        site           = siteName,
        category       = draft.category,
        comment        = trimmed,
        screenshot_req = draft.takeScreenshot == true,
        camera         = camData,
        aim_hit        = aimData,
        objects        = cleanObjs,
        area           = buildAreaSummary(siteName),
    }

    savedTickets[#savedTickets + 1] = entry
    local okW, savedPath = writeSavedTickets()
    if not okW then
        table.remove(savedTickets, #savedTickets)
        return false, "Ошибка записи тикета: " .. tostring(savedPath)
    end

    local needShot = (draft.takeScreenshot == true)
    M.clearDraft()
    return true, string.format("Тикет %s сохранён! Всего тикетов: %d", tId, #savedTickets), needShot
end

function M.reloadTickets()
    loadSavedTickets()
    if previewTicketId and not M.getTicketById(previewTicketId) then
        previewTicketId = nil
        previewGeomCache = nil
    end
    return #savedTickets
end

function M.getTicketById(id)
    if not id then return nil end
    for i = 1, #savedTickets do
        if savedTickets[i].id == id then
            return savedTickets[i], i
        end
    end
    return nil
end

function M.getTicketsFiltered(statusFilter)
    local f = statusFilter or "all"
    local out = {}
    for i = #savedTickets, 1, -1 do
        local tk = savedTickets[i]
        local st = tk.status or "open"
        local match = (f == "all") or (st == f) or (f == "review" and st == "resolved")
        if match then
            out[#out + 1] = { idx = i, ticket = tk }
        end
    end
    return out
end

function M.getTicketDetailText(id)
    local tk, idx = M.getTicketById(id)
    if not tk then return "Выберите тикет из списка." end
    local st = tk.status or "open"
    local stRu = STATUS_LABELS[st] or st
    local objs = tk.objects or {}
    local objStr = tostring(#objs)
    if #objs > 0 then
        local names = {}
        for i = 1, math.min(3, #objs) do
            names[i] = objs[i].ra_id or objs[i].ra_key or objs[i].actor_fname or "?"
        end
        if #objs > 3 then names[#names + 1] = "..." end
        objStr = string.format("%d (%s)", #objs, table.concat(names, ", "))
    end
    local area = tk.area or {}
    local mode = area.mode or "none"
    local c = area.center_local_m
    local areaStr = mode
    if c then
        if mode == "circle" or mode == "line" then
            areaStr = string.format("%s R=%.0fм @ %.0f, %.0f", mode, tonumber(area.radius_m) or 20, c.dx or 0, c.dy or 0)
        else
            areaStr = string.format("%s (%d т.) @ %.0f, %.0f", mode, #(area.points or {}), c.dx or 0, c.dy or 0)
        end
    end
    local cmt = tostring(tk.comment or "")
    if cmt == "" then cmt = "(без описания)" end
    return string.format("#%d  |  %s  |  [%s]  |  %s\nОбъекты: %s  |  Область: %s\nОписание: %s",
        idx or 0, tostring(tk.id), stRu, tostring(tk.site or "world"), objStr, areaStr, cmt)
end

function M.setTicketStatus(id, newStatus)
    loadSavedTickets()
    local tk = M.getTicketById(id)
    if not tk then return false, "Тикет не найден." end
    local prev = tk.status
    tk.status = newStatus or "open"
    local okW, err = writeSavedTickets()
    if not okW then
        tk.status = prev
        return false, "Ошибка записи: " .. tostring(err)
    end
    local stRu = STATUS_LABELS[tk.status] or tk.status
    return true, string.format("Тикет %s -> %s", tostring(tk.id), stRu)
end

function M.deleteTicketById(id)
    loadSavedTickets()
    local _, idx = M.getTicketById(id)
    if not idx then return false, "Тикет не найден." end
    local removed = table.remove(savedTickets, idx)
    local okW, err = writeSavedTickets()
    if not okW then
        table.insert(savedTickets, idx, removed)
        return false, "Ошибка обновления файла: " .. tostring(err)
    end
    if previewTicketId == id then
        previewTicketId = nil
        previewGeomCache = nil
    end
    return true, string.format("Удалён тикет %s (осталось %d)", tostring(id), #savedTickets)
end

function M.getTeleportTarget(id)
    local tk = M.getTicketById(id)
    if not tk then return nil end
    if tk.camera and tk.camera.world then
        local w = tk.camera.world
        local r = tk.camera.rot or {}
        return {
            loc = { X = tonumber(w.x) or 0, Y = tonumber(w.y) or 0, Z = tonumber(w.z) or 0 },
            rot = { Pitch = tonumber(r.pitch) or -35.0, Yaw = tonumber(r.yaw) or 0.0, Roll = 0.0 },
            label = tk.id,
        }
    elseif tk.area and tk.area.center_world then
        local w = tk.area.center_world
        return {
            loc = { X = tonumber(w.x) or 0, Y = tonumber(w.y) or 0, Z = (tonumber(w.z) or 0) + 1800.0 },
            rot = { Pitch = -45.0, Yaw = 0.0, Roll = 0.0 },
            label = tk.id,
        }
    elseif tk.objects and #tk.objects > 0 and tk.objects[1].world then
        local w = tk.objects[1].world
        return {
            loc = { X = tonumber(w.x) or 0, Y = tonumber(w.y) or 0, Z = (tonumber(w.z) or 0) + 1500.0 },
            rot = { Pitch = -45.0, Yaw = 0.0, Roll = 0.0 },
            label = tk.id,
        }
    end
    return nil
end

function M.setPreviewTicket(id)
    if id == nil then
        previewTicketId = nil
        previewGeomCache = nil
        return nil
    end
    previewTicketId = id
    previewGeomCache = nil
    return previewTicketId
end

function M.getPreviewTicketId()
    return previewTicketId
end

function M.hasOverlayActive()
    return (#draft.objects > 0) or (#draft.areaPoints > 0) or (previewTicketId ~= nil)
end

function M.deleteLastTicket()
    loadSavedTickets()
    local n = #savedTickets
    if n == 0 then
        return false, "Сохранённых тикетов нет."
    end
    local removed = table.remove(savedTickets, n)
    local okW, err = writeSavedTickets()
    if not okW then
        savedTickets[n] = removed
        return false, "Ошибка обновления файла: " .. tostring(err)
    end
    if previewTicketId == removed.id then
        previewTicketId = nil
        previewGeomCache = nil
    end
    return true, string.format("Удалён тикет %s (осталось %d)", tostring(removed.id), #savedTickets)
end

-- ============================================================================
-- Summary & HUD Strings
-- ============================================================================
function M.getSummaryText()
    local pn = #draft.areaPoints
    local areaStr = (pn == 0 and "нет")
        or (pn == 1 and string.format("круг R=%.0fм", draft.areaRadiusM))
        or (pn == 2 and string.format("линия R=%.0fм", draft.areaRadiusM))
        or string.format("контур %d т.", pn)

    local lines = {
        string.format("Объекты: %d  |  Область: %s  |  Тикетов: %d", #draft.objects, areaStr, #savedTickets),
    }

    if #draft.objects > 0 then
        local limit = math.min(#draft.objects, 4)
        for i = 1, limit do
            local o = draft.objects[i]
            local idStr = o.ra_id or o.ra_key or o.actor_fname
            local lm = o.local_m and string.format("dx=%.1f dy=%.1f", o.local_m.dx, o.local_m.dy) or "?"
            lines[#lines + 1] = string.format("  • %s (%s)", tostring(idStr), lm)
        end
        if #draft.objects > limit then
            lines[#lines + 1] = string.format("  ... и ещё %d", #draft.objects - limit)
        end
    end

    if pn > 0 then
        local ptsOut = {}
        local limit = math.min(pn, 6)
        for i = 1, limit do
            local p = draft.areaPoints[i]
            if p.local_m then
                ptsOut[#ptsOut + 1] = string.format("#%d (%.1f, %.1f)", i, p.local_m.dx, p.local_m.dy)
            else
                ptsOut[#ptsOut + 1] = string.format("#%d (%.0f, %.0f)", i, p.world.x, p.world.y)
            end
        end
        if pn > limit then ptsOut[#ptsOut + 1] = "..." end
        lines[#lines + 1] = "  Точки: " .. table.concat(ptsOut, ", ")
    end

    if #draft.objects == 0 and pn == 0 then
        lines[#lines + 1] = "Наведитесь в игре: F7 — объект, F8 — точка области"
    end

    return table.concat(lines, "\n")
end

function M.getHudBadgeText()
    local on, pn = #draft.objects, #draft.areaPoints
    if on > 0 or pn > 0 then
        local radTag = (pn == 1 or pn == 2) and string.format(" R=%.0fм (PgUp/PgDn)", draft.areaRadiusM) or ""
        return string.format("Тикет: О:%d | Т:%d%s (F9)", on, pn, radTag)
    elseif previewTicketId then
        return string.format("Просмотр тикета %s (F9 — статус)", tostring(previewTicketId))
    end
    return nil
end

-- ============================================================================
-- Cached 3D Overlay Geometry (Terrain-snapped, UMG-projected in Shipping build)
-- ============================================================================
local function snapZ(world, x, y, fallbackZ)
    if not world or not world:IsValid() then return fallbackZ + 45.0 end
    local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    if not ksl or not ksl:IsValid() then return fallbackZ + 45.0 end
    local hitRes = {}
    local zeroCol = { R = 0, G = 0, B = 0, A = 0 }
    local ok, wasHit = pcall(function()
        return ksl:LineTraceSingle(
            world,
            { X = x, Y = y, Z = fallbackZ + 6000.0 },
            { X = x, Y = y, Z = fallbackZ - 6000.0 },
            0,      -- TraceTypeQuery1
            true,   -- bTraceComplex
            {},
            0,      -- None
            hitRes,
            true,
            zeroCol,
            zeroCol,
            0.0
        )
    end)
    if ok and wasHit and hitRes then
        local imp = hitRes.ImpactPoint or hitRes.Location
        if imp and type(imp.Z) == "number" then
            return imp.Z + 45.0
        end
    end
    return fallbackZ + 45.0
end

local function addSubdividedEdge(world, outLines, p1, p2, kind, thick, maxSub)
    local dx = p2.X - p1.X
    local dy = p2.Y - p1.Y
    local dist = math.sqrt(dx * dx + dy * dy)
    local steps = math.max(1, math.min(maxSub or 3, math.ceil(dist / 1500.0)))
    local prev = { X = p1.X, Y = p1.Y, Z = snapZ(world, p1.X, p1.Y, p1.Z) }
    for s = 1, steps do
        local t = s / steps
        local nx = p1.X + dx * t
        local ny = p1.Y + dy * t
        local nz = snapZ(world, nx, ny, p1.Z + (p2.Z - p1.Z) * t)
        local cur = { X = nx, Y = ny, Z = nz }
        outLines[#outLines + 1] = { a = prev, b = cur, kind = kind, thick = thick }
        prev = cur
    end
end

local function extractDrawPos(item)
    if not item then return nil end
    if item._drawPos then return item._drawPos end
    local src = item.hit_world or item.world
    if src and src.x and src.y and src.z then
        return { X = tonumber(src.x), Y = tonumber(src.y), Z = tonumber(src.z) }
    end
    return nil
end

local function buildOverlayGeometry(world, objsList, ptsList, radiusM)
    local lines = {}
    local markers = {}

    -- 1. Pinned objects (Gold beacon + label)
    for i = 1, #objsList do
        local o = objsList[i]
        local pos = extractDrawPos(o)
        if pos then
            lines[#lines + 1] = {
                a = { X = pos.X, Y = pos.Y, Z = pos.Z },
                b = { X = pos.X, Y = pos.Y, Z = pos.Z + 450.0 },
                kind = "object",
                thick = 2.5,
            }
            local shortTag = o.ra_id or o.ra_key or o.actor_fname or "?"
            markers[#markers + 1] = {
                pos = { X = pos.X, Y = pos.Y, Z = pos.Z + 470.0 },
                label = string.format("O%d: %s", i, tostring(shortTag)),
                kind = "object",
            }
        end
    end

    -- 2. Area points & boundary (Cyan)
    local pn = #ptsList
    local radM = tonumber(radiusM) or 20.0
    if pn == 1 then
        local c = extractDrawPos(ptsList[1])
        if c then
            local rCm = radM * 100.0
            local segs = 24
            local ring = {}
            for s = 0, segs - 1 do
                local ang = (s / segs) * math.pi * 2.0
                local rx = c.X + math.cos(ang) * rCm
                local ry = c.Y + math.sin(ang) * rCm
                ring[s + 1] = { X = rx, Y = ry, Z = snapZ(world, rx, ry, c.Z) }
            end
            for s = 1, segs do
                local nxt = (s % segs) + 1
                lines[#lines + 1] = { a = ring[s], b = ring[nxt], kind = "area", thick = 2.8 }
            end
            local cTop = { X = c.X, Y = c.Y, Z = snapZ(world, c.X, c.Y, c.Z) }
            lines[#lines + 1] = { a = cTop, b = ring[1], kind = "area", thick = 2.0 }
            markers[#markers + 1] = {
                pos = { X = c.X, Y = c.Y, Z = cTop.Z + 80.0 },
                label = string.format("#1 (R=%.0fм)", radM),
                kind = "area",
            }
        end
    elseif pn == 2 then
        local p1, p2 = extractDrawPos(ptsList[1]), extractDrawPos(ptsList[2])
        if p1 and p2 then
            addSubdividedEdge(world, lines, p1, p2, "area", 3.2, 4)
            local dx, dy = p2.X - p1.X, p2.Y - p1.Y
            local len = math.sqrt(dx * dx + dy * dy)
            if len > 1.0 then
                local rCm = radM * 100.0
                local nx, ny = (-dy / len) * rCm, (dx / len) * rCm
                local l1 = { X = p1.X + nx, Y = p1.Y + ny, Z = snapZ(world, p1.X + nx, p1.Y + ny, p1.Z) }
                local l2 = { X = p2.X + nx, Y = p2.Y + ny, Z = snapZ(world, p2.X + nx, p2.Y + ny, p2.Z) }
                local r1 = { X = p1.X - nx, Y = p1.Y - ny, Z = snapZ(world, p1.X - nx, p1.Y - ny, p1.Z) }
                local r2 = { X = p2.X - nx, Y = p2.Y - ny, Z = snapZ(world, p2.X - nx, p2.Y - ny, p2.Z) }
                lines[#lines + 1] = { a = l1, b = l2, kind = "area", thick = 2.2 }
                lines[#lines + 1] = { a = r1, b = r2, kind = "area", thick = 2.2 }
                lines[#lines + 1] = { a = l1, b = r1, kind = "area", thick = 2.2 }
                lines[#lines + 1] = { a = l2, b = r2, kind = "area", thick = 2.2 }
            end
            markers[#markers + 1] = { pos = { X = p1.X, Y = p1.Y, Z = p1.Z + 80.0 }, label = "#1", kind = "area" }
            markers[#markers + 1] = { pos = { X = p2.X, Y = p2.Y, Z = p2.Z + 80.0 }, label = string.format("#2 (R=%.0fм)", radM), kind = "area" }
        end
    elseif pn >= 3 then
        local maxSub = (pn <= 10) and 3 or 1
        for i = 1, pn do
            local p1 = extractDrawPos(ptsList[i])
            local p2 = extractDrawPos(ptsList[(i % pn) + 1])
            if p1 and p2 then
                addSubdividedEdge(world, lines, p1, p2, "area", 3.0, maxSub)
            end
            if p1 then
                markers[#markers + 1] = {
                    pos = { X = p1.X, Y = p1.Y, Z = p1.Z + 80.0 },
                    label = string.format("#%d", i),
                    kind = "area",
                }
            end
        end
    end

    return { lines = lines, markers = markers }
end

function M.getOverlayGeometry(world)
    if #draft.objects > 0 or #draft.areaPoints > 0 then
        if not draft._geomCache then
            draft._geomCache = buildOverlayGeometry(world, draft.objects, draft.areaPoints, draft.areaRadiusM)
        end
        return draft._geomCache
    end
    draft._geomCache = nil

    if previewTicketId then
        if previewGeomCache then return previewGeomCache end
        local tk = M.getTicketById(previewTicketId)
        if not tk then
            previewTicketId = nil
            return nil
        end
        local objs = tk.objects or {}
        local area = tk.area or {}
        local pts  = area.points or {}
        if #objs == 0 and #pts == 0 then return nil end
        previewGeomCache = buildOverlayGeometry(world, objs, pts, area.radius_m or 20.0)
        return previewGeomCache
    end

    return nil
end

function M.drawMarkers() end

return M
