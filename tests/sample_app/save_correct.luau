-- Corrected player-data seam: a failed read never creates a saveable default profile.
local M = {}
function M.load(store, key, defaults)
    local ok, value = pcall(store.getAsync, store, key)
    if not ok then return {data=nil, canSave=false, loadFailed=true} end
    return {data=value or defaults, canSave=true, loadFailed=false}
end
function M.save(store, key, state)
    if not state.canSave or state.data == nil then return false end
    store:setAsync(key, state.data)
    return true
end
return M
