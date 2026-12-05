-- FiveM Project: /rings server-wide toggle
local function fpRingsOn()
    return GlobalState.fpRings ~= false
end

-- FiveM Project: AI EMS patient calls (client)
local Calls = {} -- [id] = { id, netId, coords, street, treated, loaded, entity }
local dropoff = Config.Dropoff
local dropoffBlip = nil

local function isOnDutyEms()
    local job = QBX and QBX.PlayerData and QBX.PlayerData.job
    return job ~= nil and job.type == Config.EmsJobType and job.onduty == true
end

local function notify(msg, typ)
    lib.notify({ description = msg, type = typ or 'inform' })
end

local function removeTarget(id)
    pcall(function()
        exports.ox_target:removeLocalEntity(Calls[id] and Calls[id].entity, 'fp_aiems_treat_' .. id)
        exports.ox_target:removeLocalEntity(Calls[id] and Calls[id].entity, 'fp_aiems_load_' .. id)
    end)
end

local function resolveEntity(call)
    if call.entity and DoesEntityExist(call.entity) then return call.entity end
    if call.netId then
        local ent = NetworkGetEntityFromNetworkId(call.netId)
        if ent and ent ~= 0 and DoesEntityExist(ent) then
            call.entity = ent
            return ent
        end
    end
    return nil
end

local function applyPatientLook(entity)
    if not entity or not DoesEntityExist(entity) then return end
    SetBlockingOfNonTemporaryEvents(entity, true)
    SetPedCanRagdollFromPlayerImpact(entity, false)
    SetPedFleeAttributes(entity, 0, false)
    SetPedCombatAttributes(entity, 17, true)
    -- Sit / writhe on the ground so they look injured
    if not IsEntityPlayingAnim(entity, 'combat@damage@rb_writhe', 'rb_writhe_loop', 3) then
        lib.requestAnimDict('combat@damage@rb_writhe')
        TaskPlayAnim(entity, 'combat@damage@rb_writhe', 'rb_writhe_loop', 8.0, -8.0, -1, 1, 0, false, false, false)
    end
end

local function addTargets(call)
    local entity = resolveEntity(call)
    if not entity then return end
    applyPatientLook(entity)
    if call.loaded then return end

    if not call.treated then
        exports.ox_target:addLocalEntity(entity, {
            {
                name = 'fp_aiems_treat_' .. call.id,
                label = 'Treat patient',
                icon = 'fas fa-briefcase-medical',
                distance = 2.2,
                canInteract = function()
                    return isOnDutyEms() and not call.treated
                end,
                onSelect = function()
                    if lib.progressBar({
                        duration = Config.Treat.Duration,
                        label = Config.Treat.Label,
                        useWhileDead = false,
                        canCancel = true,
                        disable = { move = true, car = true, combat = true },
                        anim = { dict = 'mini@cpr@char_a@cpr_str', clip = 'cpr_pumpchest' },
                    }) then
                        local ok, err = lib.callback.await('fp_aiems:server:treat', false, call.id)
                        if not ok then
                            notify(err or 'Could not treat the patient.', 'error')
                        else
                            notify('Patient stabilized. Load them into your vehicle and take them to Pillbox.', 'success')
                        end
                    end
                end,
            },
        })
    else
        exports.ox_target:addLocalEntity(entity, {
            {
                name = 'fp_aiems_load_' .. call.id,
                label = 'Load patient into vehicle',
                icon = 'fas fa-ambulance',
                distance = 2.5,
                canInteract = function()
                    return isOnDutyEms() and call.treated and not call.loaded
                end,
                onSelect = function()
                    local veh = GetVehiclePedIsIn(PlayerPedId(), true)
                    if veh == 0 or not DoesEntityExist(veh) or #(GetEntityCoords(PlayerPedId()) - GetEntityCoords(veh)) > 12.0 then
                        -- closest vehicle
                        veh = GetClosestVehicle(GetEntityCoords(PlayerPedId()), 8.0, 0, 70)
                    end
                    if veh == 0 or not DoesEntityExist(veh) then
                        notify('Park a vehicle next to the patient first.', 'error')
                        return
                    end
                    if lib.progressBar({
                        duration = Config.Treat.LoadDuration,
                        label = Config.Treat.LoadLabel,
                        useWhileDead = false,
                        canCancel = true,
                        disable = { move = true, car = true, combat = true },
                    }) then
                        local ok, err = lib.callback.await('fp_aiems:server:load', false, call.id, NetworkGetNetworkIdFromEntity(veh))
                        if not ok then
                            notify(err or 'Could not load the patient.', 'error')
                        else
                            notify('Patient loaded. Drive to Pillbox Hospital.', 'success')
                        end
                    end
                end,
            },
        })
    end
end

local function setDropoffBlip(show)
    if dropoffBlip and DoesBlipExist(dropoffBlip) then
        RemoveBlip(dropoffBlip)
        dropoffBlip = nil
    end
    if not show then return end
    local c = dropoff.coords
    dropoffBlip = AddBlipForCoord(c.x, c.y, c.z)
    SetBlipSprite(dropoffBlip, 61)
    SetBlipColour(dropoffBlip, 2)
    SetBlipScale(dropoffBlip, 0.9)
    SetBlipRoute(dropoffBlip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName('Pillbox drop-off')
    EndTextCommandSetBlipName(dropoffBlip)
end

local function anyLoadedOwned()
    for _, call in pairs(Calls) do
        if call.loaded then return true end
    end
    return false
end

RegisterNetEvent('fp_aiems:client:add', function(data)
    Calls[data.id] = data
    CreateThread(function()
        local tries = 0
        while tries < 50 do
            if resolveEntity(Calls[data.id]) then
                addTargets(Calls[data.id])
                return
            end
            tries = tries + 1
            Wait(200)
        end
    end)
end)

RegisterNetEvent('fp_aiems:client:treated', function(id)
    local call = Calls[id]
    if not call then return end
    removeTarget(id)
    call.treated = true
    addTargets(call)
end)

RegisterNetEvent('fp_aiems:client:loaded', function(id)
    local call = Calls[id]
    if not call then return end
    removeTarget(id)
    call.loaded = true
    if isOnDutyEms() then setDropoffBlip(true) end
end)

RegisterNetEvent('fp_aiems:client:remove', function(id)
    local call = Calls[id]
    if call then removeTarget(id) end
    Calls[id] = nil
    if not anyLoadedOwned() then setDropoffBlip(false) end
end)

RegisterNetEvent('fp_aiems:client:sync', function(list, drop)
    if drop then dropoff = drop end
    for id, call in pairs(Calls) do
        removeTarget(id)
    end
    Calls = {}
    for _, data in ipairs(list or {}) do
        Calls[data.id] = data
        CreateThread(function()
            local tries = 0
            while tries < 50 do
                if resolveEntity(Calls[data.id]) then
                    addTargets(Calls[data.id])
                    return
                end
                tries = tries + 1
                Wait(200)
            end
        end)
        if data.loaded and isOnDutyEms() then setDropoffBlip(true) end
    end
end)

-- Drop-off prompt when an EMS driver with a loaded patient is at Pillbox
CreateThread(function()
    TriggerServerEvent('fp_aiems:server:requestSync')
    while true do
        local sleep = 1000
        if isOnDutyEms() then
            local hasLoaded = false
            local loadedId = nil
            for id, call in pairs(Calls) do
                if call.loaded then hasLoaded = true loadedId = id break end
            end
            if hasLoaded then
                local pos = GetEntityCoords(PlayerPedId())
                local dist = #(pos - dropoff.coords)
                if dist < (dropoff.radius + 20.0) then
                    sleep = 0
                    if fpRingsOn() then DrawMarker(1, dropoff.coords.x, dropoff.coords.y, dropoff.coords.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 6.0, 1.0, 50, 200, 80, 120, false, false, 2, false, nil, nil, false) end
                    if dist <= dropoff.radius then
                        lib.showTextUI('[E] Drop off patient at Pillbox')
                        if IsControlJustReleased(0, 38) then
                            lib.hideTextUI()
                            local ok, amount = lib.callback.await('fp_aiems:server:dropoff', false, loadedId)
                            if ok then
                                notify(('Patient admitted. You were paid $%s.'):format(tostring(amount)), 'success')
                                setDropoffBlip(false)
                            else
                                notify(amount or 'Could not drop off the patient.', 'error')
                            end
                        end
                    else
                        lib.hideTextUI()
                    end
                else
                    lib.hideTextUI()
                end
            end
        end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for id in pairs(Calls) do removeTarget(id) end
    setDropoffBlip(false)
    lib.hideTextUI()
end)
