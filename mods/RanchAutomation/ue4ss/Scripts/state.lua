-- RanchAutomation v0.1 — Persistent State & Minimal JSON Serializer (Seed-Only *_state.json)

local M = {}

local function getScriptDir()
    local info = debug.getinfo(1, "S")
    local src = info and info.source or ""
    if src:sub(1, 1) == "@" then src = src:sub(2) end
    return src:match("^(.*[/\\])") or ""
end

local STATE_FILE = getScriptDir() .. "ranch_automation_state.json"
local ZERO_GUID  = "00000000-00000000-00000000-00000000"

M.data = {
    locations = {},      -- [locId] = { X=..., Y=..., Z=... }
    depletedNodes = {},  -- [nodeId] = true
    lastRespawnDay = -1,
    toolTier = 0,        -- 0=hands, 1=steel pickaxe, 2=heavy, 3=drill
    crates = {},         -- [guidStr] = { [resId] = count }
    worldChunks = {},    -- [guidStr] = resId
}

-- Minimal clean JSON encoder for our state table
local function escapeStr(s)
    return (tostring(s):gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n'):gsub('\r', ''))
end

local function isArray(t)
    local n = #t
    if n == 0 then return false end
    for k, _ in pairs(t) do
        if type(k) ~= "number" or k < 1 or k > n or math.floor(k) ~= k then
            return false
        end
    end
    return true
end

local function encodeJson(val, indent)
    indent = indent or 0
    local pad = string.rep("  ", indent)
    local tv = type(val)
    if tv == "nil" then return "null"
    elseif tv == "boolean" then return val and "true" or "false"
    elseif tv == "number" then
        if math.floor(val) == val then return string.format("%d", val) end
        return string.format("%.2f", val)
    elseif tv == "string" then
        return '"' .. escapeStr(val) .. '"'
    elseif tv == "table" then
        if next(val) == nil then return "{}" end
        if isArray(val) then
            local parts = {}
            for i = 1, #val do parts[#parts + 1] = encodeJson(val[i], indent + 1) end
            return "[" .. table.concat(parts, ", ") .. "]"
        else
            local keys = {}
            for k, v in pairs(val) do
                if v ~= nil then keys[#keys + 1] = k end
            end
            table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
            local lines = { "{" }
            for i, k in ipairs(keys) do
                local comma = (i < #keys) and "," or ""
                lines[#lines + 1] = string.rep("  ", indent + 1) .. '"' .. escapeStr(k) .. '": ' .. encodeJson(val[k], indent + 1) .. comma
            end
            lines[#lines + 1] = pad .. "}"
            return table.concat(lines, "\n")
        end
    end
    return "null"
end

-- Recursive-descent JSON parser for Lua tables
local function parseJson(str)
    if not str or str == "" then return nil end
    local pos = 1
    local len = #str

    local function skipWs()
        while pos <= len do
            local c = str:sub(pos, pos)
            if c == " " or c == "\t" or c == "\r" or c == "\n" then
                pos = pos + 1
            else
                break
            end
        end
    end

    local parseValue

    local function parseString()
        pos = pos + 1 -- skip opening quote
        local out = {}
        while pos <= len do
            local c = str:sub(pos, pos)
            if c == '"' then
                pos = pos + 1
                return table.concat(out)
            elseif c == "\\" then
                local nxt = str:sub(pos + 1, pos + 1)
                if nxt == "n" then out[#out + 1] = "\n"
                elseif nxt == "r" then out[#out + 1] = "\r"
                elseif nxt == "t" then out[#out + 1] = "\t"
                else out[#out + 1] = nxt end
                pos = pos + 2
            else
                out[#out + 1] = c
                pos = pos + 1
            end
        end
        return table.concat(out)
    end

    local function parseNumber()
        local s = str:match("^%-?%d+%.?%d*", pos)
        if not s or s == "" then return 0 end
        pos = pos + #s
        return tonumber(s) or 0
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
            local v = parseValue()
            obj[k] = v
            skipWs()
            local c = str:sub(pos, pos)
            if c == "," then
                pos = pos + 1
            elseif c == "}" then
                pos = pos + 1
                break
            else
                break
            end
        end
        return obj
    end

    local function parseArray()
        pos = pos + 1
        local arr = {}
        skipWs()
        if str:sub(pos, pos) == "]" then
            pos = pos + 1
            return arr
        end
        while pos <= len do
            arr[#arr + 1] = parseValue()
            skipWs()
            local c = str:sub(pos, pos)
            if c == "," then
                pos = pos + 1
            elseif c == "]" then
                pos = pos + 1
                break
            else
                break
            end
        end
        return arr
    end

    parseValue = function()
        skipWs()
        if pos > len then return nil end
        local c = str:sub(pos, pos)
        if c == "{" then return parseObject()
        elseif c == "[" then return parseArray()
        elseif c == '"' then return parseString()
        elseif c == "t" and str:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif c == "f" and str:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif c == "n" and str:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
        else return parseNumber() end
    end

    return parseValue()
end

function M.load()
    local f = io.open(STATE_FILE, "r")
    if not f then return end
    local raw = f:read("*a")
    f:close()
    local ok, parsed = pcall(parseJson, raw)
    if ok and type(parsed) == "table" then
        M.data.locations      = type(parsed.locations) == "table" and parsed.locations or {}
        M.data.depletedNodes  = type(parsed.depletedNodes) == "table" and parsed.depletedNodes or {}
        M.data.lastRespawnDay = type(parsed.lastRespawnDay) == "number" and parsed.lastRespawnDay or -1
        M.data.toolTier       = type(parsed.toolTier) == "number" and parsed.toolTier or 0
        M.data.crates         = type(parsed.crates) == "table" and parsed.crates or {}
        M.data.worldChunks    = type(parsed.worldChunks) == "table" and parsed.worldChunks or {}
        local dirty = false
        if M.data.worldChunks[ZERO_GUID] ~= nil then
            M.data.worldChunks[ZERO_GUID] = nil
            dirty = true
        end
        if M.data.crates[ZERO_GUID] ~= nil then
            M.data.crates[ZERO_GUID] = nil
            dirty = true
        end
        if dirty then
            M.save()
        end
    end
end

function M.save()
    local ok, encoded = pcall(encodeJson, M.data, 0)
    if not ok or not encoded then return end
    local f = io.open(STATE_FILE, "w")
    if f then
        f:write(encoded .. "\n")
        f:close()
    end
end

function M.unlockToolTier(tier)
    if tier > (M.data.toolTier or 0) then
        M.data.toolTier = tier
        M.save()
        return true
    end
    return false
end

function M.getCrateTotal(guidStr)
    local bag = M.data.crates[guidStr]
    if not bag then return 0 end
    local tot = 0
    for _, amt in pairs(bag) do
        tot = tot + (amt or 0)
    end
    return tot
end

function M.ensureCrate(guidStr)
    if not guidStr or guidStr == "" then return end
    if not M.data.crates[guidStr] then
        M.data.crates[guidStr] = {}
        M.save()
    end
end

function M.addCrate(guidStr, resId, amount, maxCap)
    if not guidStr or guidStr == "" then return 0 end
    M.ensureCrate(guidStr)
    local curTot = M.getCrateTotal(guidStr)
    local space = math.max(0, (maxCap or 30) - curTot)
    local added = math.min(amount, space)
    if added > 0 then
        M.data.crates[guidStr][resId] = (M.data.crates[guidStr][resId] or 0) + added
        M.save()
    end
    return added
end

function M.removeOneFromCrate(guidStr)
    if not guidStr or guidStr == "" then return nil end
    local bag = M.data.crates[guidStr]
    if not bag then return nil end
    local keys = {}
    for resId, amt in pairs(bag) do
        if (amt or 0) > 0 then
            keys[#keys + 1] = resId
        end
    end
    if #keys == 0 then return nil end
    table.sort(keys)
    local chosen = keys[1]
    bag[chosen] = bag[chosen] - 1
    if bag[chosen] <= 0 then
        bag[chosen] = nil
    end
    M.save()
    return chosen
end

function M.setWorldChunk(guidStr, resId)
    if not guidStr or guidStr == "" or guidStr == ZERO_GUID or not resId then return end
    if M.data.worldChunks[guidStr] == resId then return end
    M.data.worldChunks[guidStr] = resId
    M.save()
end

function M.getWorldChunk(guidStr)
    if not guidStr or guidStr == "" or guidStr == ZERO_GUID then return nil end
    return M.data.worldChunks[guidStr]
end

function M.removeWorldChunk(guidStr)
    if not guidStr or guidStr == "" or guidStr == ZERO_GUID then return end
    if M.data.worldChunks[guidStr] ~= nil then
        M.data.worldChunks[guidStr] = nil
        M.save()
    end
end

M.load()

return M
