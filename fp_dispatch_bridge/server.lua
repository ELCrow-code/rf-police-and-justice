-- FiveM Project: dispatch hook
-- Server helpers so other resources can do:
--   exports.fp_dispatch_bridge:Alert(src, 'StoreRobbery')
--   exports.fp_dispatch_bridge:Custom(src, { message = '...', dispatchCode = 'vanrobbery', coords = vec3(...) })
-- Both return false if ps-dispatch is not running, so callers can fall back.

local function ready()
    return GetResourceState('ps-dispatch') == 'started'
end

exports('IsReady', ready)

exports('Alert', function(src, name, ...)
    if not ready() or not src or tonumber(src) == nil or tonumber(src) <= 0 then return false end
    TriggerClientEvent('fp_dispatch:client:alert', src, name, ...)
    return true
end)

exports('Custom', function(src, data)
    if not ready() or not src or tonumber(src) == nil or tonumber(src) <= 0 then return false end
    TriggerClientEvent('fp_dispatch:client:custom', src, data)
    return true
end)
