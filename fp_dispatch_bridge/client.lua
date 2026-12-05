-- FiveM Project: dispatch hook
-- ps-dispatch's preset alerts are client exports (they read the caller's
-- position, street and vehicle). Server scripts trigger these events on the
-- offending player's client so the alert is raised from the right spot.

local presets = {
    StoreRobbery = true, FleecaBankRobbery = true, PaletoBankRobbery = true,
    PacificBankRobbery = true, VangelicoRobbery = true, HouseRobbery = true,
    DrugSale = true, VanRobbery = true, CarJacking = true, VehicleTheft = true,
    SuspiciousActivity = true, OfficerDown = true, OfficerInDistress = true,
}

local function ready()
    return GetResourceState('ps-dispatch') == 'started'
end

-- Preset alert, e.g. TriggerClientEvent('fp_dispatch:client:alert', src, 'VangelicoRobbery')
RegisterNetEvent('fp_dispatch:client:alert', function(name, ...)
    if not ready() or not presets[name] then return end
    local dispatch = exports['ps-dispatch']
    dispatch[name](dispatch, ...)
end)

-- Custom alert at a given position (used when the alert should not be at the
-- player's own position, e.g. the armored truck spawn or a house exterior).
RegisterNetEvent('fp_dispatch:client:custom', function(data)
    if not ready() or type(data) ~= 'table' then return end
    if data.coords then data.coords = vec3(data.coords.x, data.coords.y, data.coords.z) end
    data.jobs = data.jobs or { 'leo' }
    exports['ps-dispatch']:CustomAlert(data)
end)
