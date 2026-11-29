-- RanchAutomation Stage 2 — Physical Resource Storage Crate/Rack Logic (Autonomous Handoff Module)
-- Works like Ranch Simulator's vanilla food/supply storage rack: players deposit ores/ingots/parts
-- into SM_ResourceStorage placed near SM_EngineeringDesk, and Research consumes directly from it.

local M = {}

local items = {} -- { [itemId] = count }

function M.exportState()
    local copy = {}
    for k, v in pairs(items) do
        if type(v) == "number" and v > 0 then
            copy[k] = math.floor(v)
        end
    end
    return { items = copy }
end

function M.importState(tbl)
    items = {}
    if type(tbl) ~= "table" then return end
    local src = type(tbl.items) == "table" and tbl.items or tbl
    for k, v in pairs(src) do
        if type(v) == "number" and v > 0 then
            items[k] = math.floor(v)
        end
    end
end

function M.clear()
    items = {}
end

function M.getAll()
    return items
end

function M.getCount(itemId)
    return tonumber(items[itemId]) or 0
end

function M.addItem(itemId, count)
    local n = math.floor(tonumber(count) or 0)
    if not itemId or n <= 0 then return false end
    items[itemId] = (items[itemId] or 0) + n
    return true
end

function M.removeItem(itemId, count)
    local n = math.floor(tonumber(count) or 0)
    if not itemId or n <= 0 then return false end
    local cur = items[itemId] or 0
    if cur < n then return false end
    local left = cur - n
    items[itemId] = (left > 0) and left or nil
    return true
end

function M.hasItems(costItems)
    local missing = {}
    for _, req in ipairs(costItems or {}) do
        local have = M.getCount(req.id)
        if have < req.count then
            missing[#missing + 1] = { id = req.id, have = have, need = req.count }
        end
    end
    return (#missing == 0), missing
end

function M.consumeItems(costItems)
    local ok, missing = M.hasItems(costItems)
    if not ok then
        return false, "Не хватает ресурсов на складе", missing
    end
    for _, req in ipairs(costItems or {}) do
        M.removeItem(req.id, req.count)
    end
    return true, "OK"
end

function M.getTotalCount()
    local sum = 0
    for _, v in pairs(items) do
        sum = sum + (tonumber(v) or 0)
    end
    return sum
end

function M.formatSummary(recipesMod)
    local parts = {}
    for id, cnt in pairs(items) do
        if cnt > 0 then
            local name = (recipesMod and recipesMod.getItemName) and recipesMod.getItemName(id) or id
            parts[#parts + 1] = string.format("%s: %d", name, cnt)
        end
    end
    table.sort(parts)
    if #parts == 0 then return "Склад пуст (положите ресурсы)" end
    return table.concat(parts, "  •  ")
end

return M
