-- FiveM Project: AI EMS patient calls (server)
local enabled = Config.Enabled
local Calls = {} -- [id] = call
local nextId = 0
local nextCallAt = 0

local function debug(msg)
    if Config.Debug then
        print('[fp_aiems] ' .. msg)
    end
end

local function notify(src, msg, typ)
    if src and src > 0 then
        TriggerClientEvent('ox_lib:notify', src, { description = msg, type = typ or 'inform' })
    end
end

local function isAdmin(src)
    return src == 0 or IsPlayerAceAllowed(src, Config.Admin.Ace or 'admin')
end

local function getOnDutyEms()
    local ok, _, sources = pcall(function()
        return exports.qbx_core:GetDutyCountType(Config.EmsJobType)
    end)
    if ok and type(sources) == 'table' then return sources end
    -- Fallback: scan players
    local list = {}
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        local player = src and exports.qbx_core:GetPlayer(src)
        local job = player and player.PlayerData and player.PlayerData.job
        if job and job.type == Config.EmsJobType and job.onduty == true then
            list[#list + 1] = src
        end
    end
    return list
end

local function isOnDutyEms(src)
    local player = exports.qbx_core:GetPlayer(src)
    local job = player and player.PlayerData and player.PlayerData.job
    return job ~= nil and job.type == Config.EmsJobType and job.onduty == true
end

local function activeCount()
    local n = 0
    for _ in pairs(Calls) do n = n + 1 end
    return n
end

local function waitForEntity(entity)
    local tries = 0
    while entity and entity ~= 0 and not DoesEntityExist(entity) and tries < 50 do
        Wait(20)
        tries = tries + 1
    end
    return entity and entity ~= 0 and DoesEntityExist(entity)
end

local function keepEntity(entity)
    if SetEntityOrphanMode then SetEntityOrphanMode(entity, 2) end
end

local function deleteIfExists(entity)
    if entity and entity ~= 0 and DoesEntityExist(entity) then
        DeleteEntity(entity)
    end
end

local function sendDispatch(emsList, data)
    if #emsList == 0 then return end
    local alert = {
        message = data.message,
        code = data.code,
        codeName = data.codeName,
        icon = data.icon,
        priority = data.priority or 2,
        coords = vec3(data.coords.x, data.coords.y, data.coords.z),
        street = data.street,
        jobs = { Config.EmsJobType },
        addToList = true,
    }
    local ok, sent = pcall(function()
        return exports['ps-dispatch']:SendTargetedAlert(emsList, alert)
    end)
    if ok and sent then return end
    debug('SendTargetedAlert unavailable, using fp_dispatch_bridge fallback')
    pcall(function()
        exports.fp_dispatch_bridge:Custom(emsList[1], {
            message = alert.message,
            code = alert.code,
            dispatchCode = alert.codeName,
            icon = alert.icon,
            priority = alert.priority,
            coords = alert.coords,
            jobs = alert.jobs,
        })
    end)
end

local function cleanupCall(id, reason)
    local call = Calls[id]
    if not call then return end
    deleteIfExists(call.ped)
    Calls[id] = nil
    TriggerClientEvent('fp_aiems:client:remove', -1, id)
    debug(('cleared call %d (%s)'):format(id, reason or 'done'))
end

local function pickLocation(emsList)
    local players = {}
    for _, id in ipairs(GetPlayers()) do
        local ped = GetPlayerPed(id)
        if ped and ped ~= 0 then
            players[#players + 1] = GetEntityCoords(ped)
        end
    end
    local emsPos = {}
    for _, src in ipairs(emsList) do
        local ped = GetPlayerPed(src)
        if ped and ped ~= 0 then
            emsPos[#emsPos + 1] = GetEntityCoords(ped)
        end
    end

    local minPlayer = Config.Spawning.MinPlayerDistance
    local minInc = Config.Spawning.MinIncidentSpacing
    local prefer = Config.Spawning.PreferEmsRange
    local candidates = {}

    for i, loc in ipairs(Config.Locations) do
        local pos = vec3(loc.coords.x, loc.coords.y, loc.coords.z)
        local tooClose = false
        for _, p in ipairs(players) do
            if #(p - pos) < minPlayer then tooClose = true break end
        end
        if not tooClose then
            for _, call in pairs(Calls) do
                if #(call.origin - pos) < minInc then tooClose = true break end
            end
        end
        if not tooClose then
            local nearest = prefer
            for _, p in ipairs(emsPos) do
                local d = #(p - pos)
                if d < nearest then nearest = d end
            end
            candidates[#candidates + 1] = { loc = loc, score = nearest, index = i }
        end
    end

    if #candidates == 0 then return nil, 'no safe spot' end
    table.sort(candidates, function(a, b) return a.score < b.score end)
    -- Pick randomly from the closest few
    local pool = math.min(5, #candidates)
    return candidates[math.random(1, pool)].loc
end

local function startCall(forcedLoc)
    if activeCount() >= Config.Scheduler.MaxActive then
        return nil, 'too many active calls'
    end
    local emsList = getOnDutyEms()
    if #emsList < Config.Scheduler.MinEms and not forcedLoc then
        return nil, 'not enough on-duty EMS'
    end

    local loc = forcedLoc
    if not loc then
        local reason
        loc, reason = pickLocation(emsList)
        if not loc then return nil, reason end
    end

    local models = Config.PatientModels
    local modelName = models[math.random(1, #models)]
    local ped = CreatePed(4, GetHashKey(modelName), loc.coords.x, loc.coords.y, loc.coords.z, loc.coords.w or 0.0, true, true)
    if not waitForEntity(ped) then
        print(('^1[fp_aiems] Could not create patient ped %s^7'):format(modelName))
        return nil, 'spawn failed'
    end
    keepEntity(ped)

    nextId = nextId + 1
    local call = {
        id = nextId,
        loc = loc,
        origin = vec3(loc.coords.x, loc.coords.y, loc.coords.z),
        ped = ped,
        netId = NetworkGetNetworkIdFromEntity(ped),
        treated = false,
        loaded = false,
        owner = nil,
        startedAt = os.time(),
        deadline = os.time() + (Config.TimeoutMinutes or 15) * 60,
    }
    Calls[call.id] = call

    sendDispatch(#emsList > 0 and emsList or getOnDutyEms(), {
        message = Config.Dispatch.message,
        code = Config.Dispatch.code,
        codeName = Config.Dispatch.codeName,
        icon = Config.Dispatch.icon,
        priority = Config.Dispatch.priority,
        coords = call.origin,
        street = loc.street,
    })

    TriggerClientEvent('fp_aiems:client:add', -1, {
        id = call.id,
        netId = call.netId,
        coords = call.origin,
        street = loc.street,
        treated = false,
        loaded = false,
    })

    print(('[fp_aiems] Patient call #%d at %s'):format(call.id, loc.street))
    return call
end

local function scheduleNext()
    local minS = (Config.Scheduler.MinMinutes or 5) * 60
    local maxS = (Config.Scheduler.MaxMinutes or 10) * 60
    if maxS < minS then maxS = minS end
    nextCallAt = os.time() + math.random(minS, maxS)
end

CreateThread(function()
    scheduleNext()
    while true do
        Wait(5000)
        -- Time out stale calls
        local now = os.time()
        for id, call in pairs(Calls) do
            if now >= call.deadline then
                cleanupCall(id, 'timeout')
            end
        end
        if not enabled then goto continue end
        if os.time() < nextCallAt then goto continue end
        local emsList = getOnDutyEms()
        if #emsList >= Config.Scheduler.MinEms and activeCount() < Config.Scheduler.MaxActive then
            local call, reason = startCall()
            if not call then
                debug('scheduler skipped: ' .. tostring(reason))
                nextCallAt = os.time() + (Config.Scheduler.RetrySeconds or 60)
            else
                scheduleNext()
            end
        else
            nextCallAt = os.time() + (Config.Scheduler.RetrySeconds or 60)
        end
        ::continue::
    end
end)

lib.callback.register('fp_aiems:server:treat', function(source, id)
    if not isOnDutyEms(source) then return false, 'You are not on-duty EMS.' end
    local call = Calls[id]
    if not call then return false, 'That call is no longer active.' end
    if call.treated then return false, 'This patient has already been treated.' end
    local ped = GetPlayerPed(source)
    if not ped or ped == 0 then return false end
    if #(GetEntityCoords(ped) - call.origin) > 12.0 and (not DoesEntityExist(call.ped) or #(GetEntityCoords(ped) - GetEntityCoords(call.ped)) > 12.0) then
        return false, 'You are too far from the patient.'
    end
    call.treated = true
    call.owner = source
    TriggerClientEvent('fp_aiems:client:treated', -1, id)
    return true
end)

lib.callback.register('fp_aiems:server:load', function(source, id, vehNet)
    if not isOnDutyEms(source) then return false, 'You are not on-duty EMS.' end
    local call = Calls[id]
    if not call then return false, 'That call is no longer active.' end
    if not call.treated then return false, 'Treat the patient first.' end
    if call.loaded then return false, 'The patient is already loaded.' end
    vehNet = tonumber(vehNet)
    if not vehNet then return false, 'Get a vehicle close first.' end
    local veh = NetworkGetEntityFromNetworkId(vehNet)
    if not veh or veh == 0 or not DoesEntityExist(veh) then
        return false, 'Could not find that vehicle.'
    end
    if not DoesEntityExist(call.ped) then return false, 'The patient is gone.' end
    -- Find a free passenger seat
    local seat = nil
    for s = 0, 2 do
        if IsVehicleSeatFree(veh, s) then seat = s break end
    end
    if not seat then return false, 'That vehicle has no free seats.' end
    SetPedIntoVehicle(call.ped, veh, seat)
    call.loaded = true
    call.owner = source
    call.vehNet = vehNet
    TriggerClientEvent('fp_aiems:client:loaded', -1, id, vehNet)
    return true
end)

lib.callback.register('fp_aiems:server:dropoff', function(source, id)
    if not isOnDutyEms(source) then return false, 'You are not on-duty EMS.' end
    local call = Calls[id]
    if not call then return false, 'That call is no longer active.' end
    if not call.loaded then return false, 'Load the patient first.' end
    local ped = GetPlayerPed(source)
    if not ped or ped == 0 then return false end
    local drop = Config.Dropoff.coords
    if #(GetEntityCoords(ped) - drop) > (Config.Dropoff.radius + 8.0) then
        return false, 'Take the patient to ' .. (Config.Dropoff.label or 'Pillbox') .. '.'
    end
    local amount = math.random(Config.Rewards.Min, Config.Rewards.Max)
    local player = exports.qbx_core:GetPlayer(source)
    if not player then return false, 'Could not pay you.' end
    player.Functions.AddMoney(Config.Rewards.Account, amount, 'fp_aiems: patient dropoff')
    cleanupCall(id, 'dropoff')
    print(('[fp_aiems] %s dropped off a patient for $%d'):format(GetPlayerName(source) or source, amount))
    return true, amount
end)

-- Give late joiners the current calls
RegisterNetEvent('fp_aiems:server:requestSync', function()
    local src = source
    local list = {}
    for id, call in pairs(Calls) do
        list[#list + 1] = {
            id = id,
            netId = call.netId,
            coords = call.origin,
            street = call.loc.street,
            treated = call.treated,
            loaded = call.loaded,
        }
    end
    TriggerClientEvent('fp_aiems:client:sync', src, list, Config.Dropoff)
end)

RegisterCommand('emscall', function(source)
    if not isAdmin(source) then return end
    -- Admin can force a call even with no EMS on duty; pick nearest-ish location to them if possible
    local loc = nil
    if source > 0 then
        local ped = GetPlayerPed(source)
        if ped and ped ~= 0 then
            local pos = GetEntityCoords(ped)
            local best, bestD
            for _, l in ipairs(Config.Locations) do
                local d = #(pos - vec3(l.coords.x, l.coords.y, l.coords.z))
                if not bestD or d < bestD then best, bestD = l, d end
            end
            -- Prefer a spot at least 40m away so it doesn't pop in at their feet
            if best and bestD and bestD < 40.0 then
                -- pick a random other one
                loc = Config.Locations[math.random(1, #Config.Locations)]
            else
                loc = best
            end
        end
    end
    local call, reason = startCall(loc)
    if not call then
        notify(source, 'Could not start EMS call: ' .. tostring(reason), 'error')
        return
    end
    notify(source, ('Started an EMS call at %s.'):format(call.loc.street), 'success')
    if source > 0 and not isOnDutyEms(source) then
        notify(source, 'You are not on-duty EMS, so you will not get the dispatch alert.', 'inform')
    end
end, false)

RegisterCommand('emsclear', function(source)
    if not isAdmin(source) then return end
    local n = 0
    for id in pairs(Calls) do
        cleanupCall(id, 'admin')
        n = n + 1
    end
    notify(source, ('Cleared %d EMS call(s).'):format(n), 'success')
    print(('[fp_aiems] /emsclear removed %d call(s)'):format(n))
end, false)

RegisterCommand('aiems', function(source, args)
    if not isAdmin(source) then return end
    local arg = args[1] and args[1]:lower() or nil
    if arg == 'on' then
        enabled = true
        scheduleNext()
    elseif arg == 'off' then
        enabled = false
    end
    local msg = ('AI EMS calls are %s. Active calls: %d.'):format(enabled and 'ON' or 'OFF', activeCount())
    notify(source, msg, 'inform')
    print('[fp_aiems] ' .. msg)
end, false)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for id in pairs(Calls) do
        cleanupCall(id, 'stop')
    end
end)
