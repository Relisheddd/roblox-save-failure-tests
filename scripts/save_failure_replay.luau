local M = {}

local MAX_SAFE_INTEGER = 9007199254740991

local function isRevision(value)
    return type(value) == "number" and value == value and value >= 0 and value <= MAX_SAFE_INTEGER and value % 1 == 0
end

local function copy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then error("cyclic profile data is not supported by this test helper") end
    seen[value] = true
    local result = {}
    for key, item in pairs(value) do result[copy(key, seen)] = copy(item, seen) end
    seen[value] = nil
    return result
end

function M.loadProfile(store, key, defaultData)
    if type(store) ~= "table" or type(store.getAsync) ~= "function" or type(key) ~= "string" or key == "" or type(defaultData) ~= "table" then
        return { status = "invalid", data = nil, canSave = false, error = "invalid_load_arguments" }
    end
    local ok, value = pcall(store.getAsync, store, key, true)
    if not ok then
        return { status = "load_failed", data = nil, canSave = false, error = "load_failed" }
    end
    if value ~= nil and type(value) ~= "table" then
        return { status = "load_failed", data = nil, canSave = false, error = "invalid_stored_value" }
    end
    local copyOk, copied = pcall(copy, value == nil and defaultData or value)
    if not copyOk then
        return { status = "load_failed", data = nil, canSave = false, error = "invalid_profile_data" }
    end
    return { status = "loaded", data = copied, canSave = true, isNew = value == nil }
end

function M.saveProfile(state, store, key, snapshot, options)
    if options ~= nil and type(options) ~= "table" then
        return false, "invalid_save_options"
    end
    options = options or {}
    local attempts = options.maxAttempts or 3
    if type(state) ~= "table" or state.status ~= "loaded" or state.canSave ~= true then
        return false, "profile_not_safely_loaded"
    end
    if type(store) ~= "table" or type(store.updateAsync) ~= "function" or type(key) ~= "string" or key == "" or type(snapshot) ~= "table" or not isRevision(snapshot.revision) or snapshot.revision == 0 then
        return false, "invalid_save_arguments"
    end
    if type(attempts) ~= "number" or attempts % 1 ~= 0 or attempts < 1 or attempts > 10 then
        return false, "invalid_attempt_limit"
    end
    local snapshotOk, safeSnapshot = pcall(copy, snapshot)
    if not snapshotOk then return false, "invalid_snapshot_data" end
    for _ = 1, attempts do
        local ok, result = pcall(store.updateAsync, store, key, function(current)
            if current ~= nil and type(current) ~= "table" then return nil end
            if current ~= nil and not isRevision(current.revision) then return nil end
            if current and current.sessionId ~= nil and state.sessionId ~= current.sessionId then return nil end
            if current and current.revision >= safeSnapshot.revision then
                return current
            end
            return copy(safeSnapshot)
        end)
        if ok then
            if type(result) == "table" and isRevision(result.revision) and result.revision >= snapshot.revision then
                return true, result.revision == snapshot.revision and "saved" or "already_newer"
            end
            return false, "session_conflict_or_aborted"
        end
        -- A failed response can follow a committed write. Reconcile with a fresh adapter read.
        local readOk, current = pcall(store.getAsync, store, key, true)
        if readOk and type(current) == "table" and isRevision(current.revision) and current.revision >= snapshot.revision then
            return true, "reconciled_after_unknown_outcome"
        end
    end
    return false, "attempts_exhausted"
end

-- This synchronous harness preserves request order per key and never releases a newer save past a failed older one.
function M.replayInOrder(state, store, key, snapshots, options)
    if type(snapshots) ~= "table" then return false, { index = 0, reason = "invalid_snapshots" } end
    local count, length = 0, 0
    for index in pairs(snapshots) do
        if type(index) ~= "number" or index % 1 ~= 0 or index < 1 then
            return false, { index = 0, reason = "invalid_snapshots" }
        end
        count += 1
        if index > length then length = index end
    end
    if count ~= length then return false, { index = 0, reason = "sparse_snapshots" } end
    for index = 1, length do
        local ok, reason = M.saveProfile(state, store, key, snapshots[index], options)
        if not ok then return false, { index = index, reason = reason } end
    end
    return true, { count = length }
end

return M
