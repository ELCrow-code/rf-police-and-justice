-- FiveM Project: phase 4 - police armoury is on-duty only
-- ox_inventory already limits the shop to the police, bcso and sasp jobs and
-- checks the per-item rank. This hook adds the on-duty check, because the
-- shop's job check alone also lets off-duty cops in.

local function isOnDutyLeo(source)
    local player = exports.qbx_core:GetPlayer(source)
    if not player then return false end
    local job = player.PlayerData.job
    return job and job.type == 'leo' and job.onduty == true
end

local hookId = exports.ox_inventory:registerHook('openShop', function(payload)
    if isOnDutyLeo(payload.source) then return true end

    TriggerClientEvent('ox_lib:notify', payload.source, {
        type = 'error',
        description = 'Clock in at the front desk before using the armoury.',
    })
    return false
end, {
    typeFilter = { PoliceArmoury = true },
})

print(('^2[fp_policegear]^7 police armoury on-duty check active (%s)'):format(hookId or 'no hook id'))

-- ox_inventory removes this hook by itself when this resource stops.
