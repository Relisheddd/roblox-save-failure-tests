-- Deliberately unsafe player-data code: a failed load enables a default-profile save.
local M = {}
function M.load(store, key, defaults)
    local ok, value = pcall(store.getAsync, store, key)
    if not ok then return {data=defaults, canSave=true} end
    return {data=value or defaults, canSave=true}
end
function M.save(store, key, state)
    if not state.canSave then return false end
    store:setAsync(key, state.data)
    return true
end
return M
