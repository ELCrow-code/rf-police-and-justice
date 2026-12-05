-- FiveM Project: fp_trafficstop - officer side (client)
--[[
    * The key (default END) / command /trafficstop: pull over the NPC car in
      front of you while driving your police car with the lights on.
    * Three short taps of R in a police car do the same thing. R is left
      alone so LVC can still use it as the manual siren / tone-cycle key.
    * Third eye (hold Left Alt) on a stopped car or its driver for the
      traffic stop menu: ID, plate, search, ticket, order out, release, arrest.
    * Live red chase blip during pursuits.
    The server double-checks everything this file asks for.
]]

local busy = false   -- true while a request / progress bar is running
local chaseBlips = {} -- [stopId] = blip

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function notify(msg, typ)
    lib.notify({ title = 'Traffic Stop', description = msg, type = typ or 'inform' })
end

local function isOnDutyCop()
    local job = QBX and QBX.PlayerData and QBX.PlayerData.job
    return job ~= nil and job.type == Config.PoliceJobType and job.onduty == true
end

local function streetAt(coords)
    local s1, s2 = GetStreetNameAtCoord(coords.x, coords.y, coords.z)
    local name = GetStreetNameFromHashKey(s1)
    if s2 and s2 ~= 0 then name = name .. ' & ' .. GetStreetNameFromHashKey(s2) end
    return name
end

local function modelLabel(veh)
    local display = GetDisplayNameFromVehicleModel(GetEntityModel(veh))
    local label = GetLabelText(display)
    if not label or label == 'NULL' then label = display end
    return label
end

-- The NPC driver of a car, or nil
local function npcDriver(veh)
    local ped = GetPedInVehicleSeat(veh, -1)
    if ped == 0 or IsPedAPlayer(ped) then return nil end
    return ped
end

-- Cars we never stop: boats, helicopters, planes, trains, emergency vehicles
local BlockedClasses = { [14] = true, [15] = true, [16] = true, [18] = true, [21] = true }

-- Returns a reason string if this car can't be stopped, else nil
local function whyNotStoppable(veh)
    if not DoesEntityExist(veh) then return 'No car there.' end
    if BlockedClasses[GetVehicleClass(veh)] then return 'You can\'t pull that vehicle over.' end
    local ped = npcDriver(veh)
    if not ped then return 'That car has no NPC driver.' end
    for seat = 0, GetVehicleMaxNumberOfPassengers(veh) - 1 do
        local p = GetPedInVehicleSeat(veh, seat)
        if p ~= 0 and IsPedAPlayer(p) then return 'A player is in that car.' end
    end
    -- 6 = permanent, 7 = mission: another script made it (jobs, heists, AI calls)
    local vp, pp = GetEntityPopulationType(veh), GetEntityPopulationType(ped)
    if vp == 6 or vp == 7 or pp == 6 or pp == 7 then return 'That car belongs to another call.' end
    local vs, ps = Entity(veh).state, Entity(ped).state
    if vs.fpAiVeh or vs.fpStop or ps.fpAi or ps.fpStop then return 'That car belongs to another call.' end
    if not NetworkGetEntityIsNetworked(veh) then return 'Try again in a second.' end
    return nil
end

-- Nearest NPC car in front of our car, within range
local function findCarAhead(myVeh)
    local myPos = GetEntityCoords(myVeh)
    local fwd = GetEntityForwardVector(myVeh)
    local best, bestDist = nil, Config.Start.MaxDistance
    for _, veh in ipairs(GetGamePool('CVehicle')) do
        if veh ~= myVeh and npcDriver(veh) then
            local diff = GetEntityCoords(veh) - myPos
            local d = #diff
            if d > 1.0 and d < bestDist then
                local dir = diff / d
                local dot = dir.x * fwd.x + dir.y * fwd.y + dir.z * fwd.z
                if dot >= Config.Start.ConeDot then best, bestDist = veh, d end
            end
        end
    end
    return best
end

---------------------------------------------------------------------------
-- Starting a stop
---------------------------------------------------------------------------
local function startStop(veh, onFoot)
    if busy then return end
    local reason = whyNotStoppable(veh)
    if reason then return notify(reason, 'error') end
    busy = true
    -- FiveM Project: send the live speed and any recent radar peak for this car
    local speedMph = math.floor(GetEntitySpeed(veh) * 2.236936 + 0.5)
    local radarMph = 0
    if GetResourceState('sd-policeradar') == 'started' then
        local okRadar, reading = pcall(function()
            return exports['sd-policeradar']:getClockedSpeed(veh)
        end)
        if okRadar and type(reading) == 'number' then radarMph = reading end
    end
    local ok, result = lib.callback.await('fp_trafficstop:server:start', false, VehToNet(veh), {
        onFoot = onFoot == true,
        model = modelLabel(veh),
        street = streetAt(GetEntityCoords(veh)),
        speedMph = speedMph,
        radarMph = radarMph,
    })
    busy = false
    if not ok then notify(result or 'Could not start the stop.', 'error') end
end

local function keyPressed()
    if not isOnDutyCop() then return end -- silent for everyone else
    local ped = cache.ped
    local myVeh = GetVehiclePedIsIn(ped, false)
    -- boats, helicopters and planes: stay silent (don't nag pilots)
    if myVeh ~= 0 and BlockedClasses[GetVehicleClass(myVeh)] and GetVehicleClass(myVeh) ~= 18 then return end
    if myVeh == 0 or GetPedInVehicleSeat(myVeh, -1) ~= ped then
        return notify('Drive your police car to pull someone over (or third-eye the car on foot).', 'error')
    end
    if Config.Start.RequireEmergencyVehicle and GetVehicleClass(myVeh) ~= 18 then
        return notify('You need to be in an emergency vehicle.', 'error')
    end
    if Config.Start.RequireLights and not IsVehicleSirenOn(myVeh) then
        return notify('Turn your emergency lights on first.', 'error')
    end
    local target = findCarAhead(myVeh)
    if not target then
        return notify(('No NPC car right in front of you (within %d m).'):format(math.floor(Config.Start.MaxDistance)), 'error')
    end
    startStop(target, false)
end

-- /trafficstop can be typed; the key is bound to its own command name
-- (fp_pullover), so the default key in config.lua applies to everyone
RegisterCommand('trafficstop', function() CreateThread(keyPressed) end, false)
RegisterCommand('fp_pullover', function() CreateThread(keyPressed) end, false)
RegisterKeyMapping('fp_pullover', 'Traffic stop: pull over the car ahead', 'keyboard', Config.Start.Key)

-- FiveM Project: three short taps of R (GTA control 80, INPUT_VEH_CIN_CAM)
-- start the same pull-over as END. LVC already disables this control in
-- emergency vehicles so the cinematic camera does not fire, and uses R
-- as the manual siren (when the siren is off) or to cycle tones (when it
-- is on). We only listen; we do not RegisterKeyMapping R and we do not
-- DisableControlAction, so LVC keeps working. In a car without LVC, R
-- is still the cinematic camera and we still only count the taps.
local rTapTimes = {}

local function rJustTapped()
    -- LVC disables 80, so the disabled check is the one that fires in a
    -- police car. The enabled check covers a vehicle without LVC.
    return IsDisabledControlJustPressed(0, 80) or IsControlJustPressed(0, 80)
end

CreateThread(function()
    local rtap = Config.Start.RTap or {}
    if rtap.Enabled == false then return end
    local tapsNeeded = rtap.Taps or 3
    local windowMs = math.floor((rtap.WindowSeconds or 2.0) * 1000)
    while true do
        local sleep = 400
        if isOnDutyCop() then
            local ped = cache.ped
            local myVeh = GetVehiclePedIsIn(ped, false)
            if myVeh ~= 0 and GetPedInVehicleSeat(myVeh, -1) == ped then
                local cls = GetVehicleClass(myVeh)
                local policeCar = (cls == 18)
                if not Config.Start.RequireEmergencyVehicle or policeCar then
                    if not (BlockedClasses[cls] and cls ~= 18) then
                        sleep = 0
                        if rJustTapped() and not IsPauseMenuActive() then
                            local now = GetGameTimer()
                            local kept = { now }
                            for i = 1, #rTapTimes do
                                if (now - rTapTimes[i]) <= windowMs then
                                    kept[#kept + 1] = rTapTimes[i]
                                end
                            end
                            -- kept[1] is the newest tap; earlier taps follow
                            rTapTimes = kept
                            if #rTapTimes >= tapsNeeded then
                                rTapTimes = {}
                                CreateThread(keyPressed)
                            end
                        end
                    else
                        rTapTimes = {}
                    end
                else
                    rTapTimes = {}
                end
            else
                rTapTimes = {}
            end
        else
            rTapTimes = {}
        end
        Wait(sleep)
    end
end)

---------------------------------------------------------------------------
-- Third-eye menu
---------------------------------------------------------------------------
-- Stop info for a car or a driver standing outside it
local function stopOf(entity)
    if not DoesEntityExist(entity) then return nil end
    return Entity(entity).state.fpStop
end

-- the driver of a stop (works when you target the car or the ped)
local function driverOf(st)
    if not st or not st.ped or not NetworkDoesEntityExistWithNetworkId(st.ped) then return 0 end
    return NetToPed(st.ped)
end

local function canUse(entity, states)
    if not isOnDutyCop() or busy or IsPedInAnyVehicle(cache.ped, false) then return false end
    local st = stopOf(entity)
    if not st or not states[st.b] then return false end
    -- a ped still sitting in the car is handled through the car's options
    if GetEntityType(entity) == 1 and IsPedInAnyVehicle(entity, false) then return false end
    return true
end

local function set(...)
    local t = {}
    for _, v in ipairs({ ... }) do t[v] = true end
    return t
end

local S = {
    talk = set('stopped', 'outside', 'surrender', 'arrested'),
    out = set('stopped'),
    cite = set('stopped', 'outside'),
    release = set('stopped', 'outside'),
    cuff = set('stopped', 'outside', 'surrender'),
    arrested = set('arrested'),
}

local function act(entity, action, extra)
    local st = stopOf(entity)
    if not st then return nil, 'This stop is over.' end
    busy = true
    local ok, result = lib.callback.await('fp_trafficstop:server:action', false, st.id, action, extra)
    busy = false
    if not ok then notify(result or 'You can\'t do that right now.', 'error') end
    return ok, result
end

local function progress(label, duration, anim)
    busy = true
    local done = lib.progressBar({
        duration = duration,
        label = label,
        useWhileDead = false,
        canCancel = true,
        disable = { move = true, car = true, combat = true },
        anim = anim,
    })
    busy = false
    return done
end

local function askId(entity)
    local ok, id = act(entity, 'id')
    if not ok then return end
    local warrant = id.warrant and ('**ACTIVE WARRANT:** %s'):format(id.warrant) or 'No warrants'
    lib.alertDialog({
        header = 'Driver Licence',
        content = ('**Name:** %s  \n**Date of birth:** %s  \n**Licence:** %s  \n%s'):format(
            id.name, id.dob, id.license, warrant),
        centered = true,
    })
end

local function runPlate(entity)
    if not progress('Running the plate...', 2500, { dict = 'random@arrests', clip = 'generic_radio_chatter', flag = 49 }) then return end
    local ok, r = act(entity, 'plate')
    if not ok then return end
    lib.alertDialog({
        header = 'Plate ' .. r.plate,
        content = ('**Vehicle:** %s  \n**Registered owner:** %s  \n**Registration:** %s  \n%s'):format(
            r.model, r.owner, r.registration, r.stolen and '**REPORTED STOLEN**' or 'Not reported stolen'),
        centered = true,
    })
end

local function searchCar(entity)
    if not progress('Searching the vehicle...', Config.Search.Duration,
        { dict = 'anim@gangops@facility@servers@bodysearch@', clip = 'player_search', flag = 1 }) then return end
    local ok, found = act(entity, 'search')
    if not ok then return end
    if #found == 0 then return notify('Nothing illegal in the car.', 'inform') end
    lib.alertDialog({
        header = 'Search results',
        content = 'Seized and bagged as evidence:  \n- ' .. table.concat(found, '  \n- '),
        centered = true,
    })
end

local function citation(entity)
    local options = {}
    for _, r in ipairs(Config.CitationReasons) do options[#options + 1] = { value = r, label = r } end
    local input = lib.inputDialog('Issue citation', {
        { type = 'select', label = 'Reason', options = options, required = true },
    })
    if not input or not input[1] then return end
    if not progress('Writing the ticket...', 4000, { scenario = 'CODE_HUMAN_MEDIC_TIME_OF_DEATH' }) then return end
    local ok = act(entity, 'cite', { reason = input[1] })
    if ok then notify(('Citation issued: %s.'):format(input[1]), 'success') end
end

local function cuff(entity)
    -- FiveM Project: confirm a recorded cause before the cuff animation
    local ok, causes = act(entity, 'canarrest')
    if not ok then return end
    if not progress('Cuffing the suspect...', 3000, { dict = 'mp_arresting', clip = 'a_uncuff', flag = 49 }) then return end
    local ok2, result = act(entity, 'cuff')
    if ok2 then
        local text = (type(result) == 'string' and result) or (type(causes) == 'string' and causes) or 'recorded cause'
        notify(('Suspect cuffed. Cause: %s. Use the third eye on them to escort or put them in your car.'):format(text), 'success')
    end
end

-- nearest emergency car with a free back seat
local function findCruiser()
    local pos = GetEntityCoords(cache.ped)
    local best, bestDist, bestSeat = nil, 15.0, nil
    for _, veh in ipairs(GetGamePool('CVehicle')) do
        if GetVehicleClass(veh) == 18 then
            local d = #(GetEntityCoords(veh) - pos)
            if d < bestDist then
                for _, seat in ipairs({ 1, 2 }) do
                    if IsVehicleSeatFree(veh, seat) then best, bestDist, bestSeat = veh, d, seat break end
                end
            end
        end
    end
    return best, bestSeat
end

local function putInCar(entity)
    local car, seat = findCruiser()
    if not car then return notify('No police car with a free back seat within 15 m.', 'error') end
    local ok = act(entity, 'seat', { veh = VehToNet(car), seat = seat })
    if ok then notify('Putting the suspect in the back...', 'inform') end
end

local function run(fn)
    return function(data) CreateThread(function() fn(data.entity) end) end
end

-- Same list for cars and peds; canInteract decides what shows
local function stopOptions(prefix)
    return {
        {
            name = prefix .. 'id', icon = 'fas fa-id-card', label = 'Ask for ID', distance = 3.0,
            canInteract = function(e) return canUse(e, S.talk) end, onSelect = run(askId),
        },
        {
            name = prefix .. 'plate', icon = 'fas fa-car', label = 'Run plate', distance = 4.0,
            canInteract = function(e) return canUse(e, S.talk) end, onSelect = run(runPlate),
        },
        {
            name = prefix .. 'search', icon = 'fas fa-magnifying-glass', label = 'Search vehicle', distance = 3.0,
            canInteract = function(e)
                local st = stopOf(e)
                return GetEntityType(e) == 2 and canUse(e, S.talk) and st and not st.searched
            end,
            onSelect = run(searchCar),
        },
        {
            name = prefix .. 'cite', icon = 'fas fa-file-pen', label = 'Issue citation', distance = 3.0,
            canInteract = function(e)
                local st = stopOf(e)
                return canUse(e, S.cite) and st and not st.cited
            end,
            onSelect = run(citation),
        },
        {
            name = prefix .. 'out', icon = 'fas fa-door-open', label = 'Order out of vehicle', distance = 3.0,
            canInteract = function(e) return canUse(e, S.out) end,
            onSelect = run(function(e) act(e, 'out') end),
        },
        {
            name = prefix .. 'release', icon = 'fas fa-hand', label = 'Release (let them go)', distance = 3.0,
            canInteract = function(e) return canUse(e, S.release) end,
            onSelect = run(function(e)
                if act(e, 'release') then notify('You let the driver go.', 'inform') end
            end),
        },
        {
            name = prefix .. 'cuff', icon = 'fas fa-handcuffs', label = 'Arrest / cuff', distance = 2.5,
            canInteract = function(e) return canUse(e, S.cuff) end, onSelect = run(cuff),
        },
        {
            name = prefix .. 'follow', icon = 'fas fa-person-walking', label = 'Escort (follow me / stop)', distance = 2.5,
            canInteract = function(e) return GetEntityType(e) == 1 and canUse(e, S.arrested) end,
            onSelect = run(function(e) act(e, 'follow') end),
        },
        {
            name = prefix .. 'seat', icon = 'fas fa-car-side', label = 'Put in my police car (book them)', distance = 2.5,
            canInteract = function(e) return GetEntityType(e) == 1 and canUse(e, S.arrested) end,
            onSelect = run(putInCar),
        },
    }
end

local vehicleOptions = stopOptions('fp_ts_veh_')
-- on foot: start a stop on a car that's stopped / creeping in traffic
table.insert(vehicleOptions, 1, {
    name = 'fp_ts_veh_start', icon = 'fas fa-car-on', label = 'Initiate traffic stop', distance = Config.Start.OnFootDistance,
    canInteract = function(e)
        if not Config.Start.AllowOnFoot or busy or not isOnDutyCop() then return false end
        if IsPedInAnyVehicle(cache.ped, false) or stopOf(e) then return false end
        return npcDriver(e) ~= nil and not BlockedClasses[GetVehicleClass(e)]
    end,
    onSelect = function(data) CreateThread(function() startStop(data.entity, true) end) end,
})

local pedOptions = stopOptions('fp_ts_ped_')

local vehicleNames, pedNames = {}, {}
for _, o in ipairs(vehicleOptions) do vehicleNames[#vehicleNames + 1] = o.name end
for _, o in ipairs(pedOptions) do pedNames[#pedNames + 1] = o.name end

exports.ox_target:addGlobalVehicle(vehicleOptions)
exports.ox_target:addGlobalPed(pedOptions)

---------------------------------------------------------------------------
-- Server helpers
---------------------------------------------------------------------------
lib.callback.register('fp_trafficstop:client:street', function(coords)
    return coords and streetAt(coords) or nil
end)

-- Live chase blip (coords = nil removes it)
RegisterNetEvent('fp_trafficstop:client:chaseBlip', function(id, coords, label)
    local blip = chaseBlips[id]
    if not coords then
        if blip then RemoveBlip(blip) end
        chaseBlips[id] = nil
        return
    end
    if not isOnDutyCop() then return end
    if not blip then
        blip = AddBlipForCoord(coords.x, coords.y, coords.z)
        SetBlipSprite(blip, Config.Pursuit.BlipSprite)
        SetBlipColour(blip, Config.Pursuit.BlipColour)
        SetBlipScale(blip, 1.0)
        SetBlipFlashes(blip, true)
        SetBlipAsShortRange(blip, false)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentSubstringPlayerName(label or 'Pursuit')
        EndTextCommandSetBlipName(blip)
        chaseBlips[id] = blip
    else
        SetBlipCoords(blip, coords.x, coords.y, coords.z)
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    exports.ox_target:removeGlobalVehicle(vehicleNames)
    exports.ox_target:removeGlobalPed(pedNames)
    for _, blip in pairs(chaseBlips) do RemoveBlip(blip) end
    chaseBlips = {}
end)
