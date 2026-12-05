-- FiveM Project: /rings server-wide toggle
local function fpRingsOn()
    return GlobalState.fpRings ~= false
end

-- FiveM Project: fp_spoteditor client - builds the ox_target spots and the /spots editor menu
-- 1.2.0: + police car garages and helipads (take out / store vehicles)
local data
local zoneIds = {}
local showSpots = false

local function notify(msg, kind)
    lib.notify({ description = msg, type = kind or 'inform' })
end

local function clearZones()
    for _, id in ipairs(zoneIds) do
        exports.ox_target:removeZone(id)
    end
    zoneIds = {}
end

local function toggleDuty()
    TriggerServerEvent('QBCore:ToggleDuty')
    TriggerServerEvent('police:server:UpdateCurrentCops')
end

------------------------------------------------------------------------
-- FiveM Project: 1.2.0 - police garages and helipads
------------------------------------------------------------------------
local okCfg, policeCfg = pcall(require, '@qbx_police.config.client')
if not okCfg or type(policeCfg) ~= 'table' then policeCfg = {} end

local function setupVehicle(netId, model, isHeli)
    local veh = lib.waitFor(function()
        if NetworkDoesEntityExistWithNetworkId(netId) then
            local v = NetToVeh(netId)
            if v ~= 0 then return v end
        end
    end, nil, 10000)
    if not veh or veh == 0 then return end
    local settings = policeCfg.vehicleSettings and policeCfg.vehicleSettings[model]
    if settings then
        if settings.extras then qbx.setVehicleExtras(veh, settings.extras) end
        if settings.livery then SetVehicleLivery(veh, settings.livery) end
        -- FiveM Project: per-department livery (livery mod slot 48), e.g. ONX Scout
        local pd = exports.qbx_core:GetPlayerData()
        local jobName = pd and pd.job and pd.job.name
        if settings.liveryModByJob and jobName and settings.liveryModByJob[jobName] then
            SetVehicleModKit(veh, 0)
            SetVehicleMod(veh, 48, settings.liveryModByJob[jobName], false)
        end
        if settings.liveryByJob and jobName and settings.liveryByJob[jobName] then
            SetVehicleLivery(veh, settings.liveryByJob[jobName])
        end
    end
    if isHeli then
        SetVehicleLivery(veh, 0)
        SetVehicleMod(veh, 0, 48, false)
    end
    SetVehicleFuelLevel(veh, 100.0)
    SetVehicleEngineOn(veh, true, true, false)
end

local function takeOut(st, typeName, index)
    local list, minGrade = lib.callback.await('fp_spoteditor:vehicleList', false, typeName)
    if not list then return notify('Only police can use this garage', 'error') end
    local options = {}
    for model, label in pairs(list) do
        options[#options + 1] = {
            title = label,
            description = model,
            icon = typeName == 'heli' and 'helicopter' or 'car',
            onSelect = function()
                local netId, err = lib.callback.await('fp_spoteditor:takeVehicle', false, st.id, typeName, index, model)
                if not netId then return notify(err or 'Could not take out the vehicle', 'error') end
                setupVehicle(netId, model, typeName == 'heli')
            end,
        }
    end
    if #options == 0 then
        if minGrade then return notify(('The helicopter needs rank %d (Sergeant) or higher'):format(minGrade), 'error') end
        return notify('Your rank has no vehicles here', 'error')
    end
    table.sort(options, function(a, b) return a.title < b.title end)
    lib.registerContext({
        id = 'fp_garage_menu',
        title = ('%s - %s'):format(typeName == 'heli' and 'Police helicopter' or 'Police vehicles', st.label),
        options = options,
    })
    lib.showContext('fp_garage_menu')
end

local function storeVehicle(veh)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return notify('No police vehicle close enough to store', 'error') end
    local ok, err = lib.callback.await('fp_spoteditor:storeVehicle', false, VehToNet(veh))
    if ok then notify('Vehicle stored', 'success') else notify(err or 'Could not store the vehicle', 'error') end
end

-- nearest vehicle to a spot or its car spawn (the one you drove in or parked)
local function vehicleNearSpot(s)
    if cache.vehicle then return cache.vehicle end
    local best, bestDist
    local points = { vec3(s.x, s.y, s.z) }
    if s.spawn then points[2] = vec3(s.spawn.x, s.spawn.y, s.spawn.z) end
    for _, p in ipairs(points) do
        local v, c = lib.getClosestVehicle(p, Config.StoreRadius, true)
        if v and c then
            local d = #(c - p)
            if not bestDist or d < bestDist then best, bestDist = v, d end
        end
    end
    return best
end

local function makeGarageOptions(st, typeName, index, s)
    local t = Config.Types[typeName]
    local isHeli = typeName == 'heli'
    local options = {
        {
            name = ('fp_spot_%s_%s_take'):format(st.id, typeName),
            icon = t.icon,
            label = isHeli and 'Take out police helicopter' or 'Take out police vehicle',
            groups = Config.Groups,
            distance = 3.0,
            canInteract = function() return not cache.vehicle end,
            onSelect = function() takeOut(st, typeName, index) end,
        },
        {
            name = ('fp_spot_%s_%s_store'):format(st.id, typeName),
            icon = 'fa-solid fa-square-parking',
            label = isHeli and 'Store police helicopter' or 'Store police vehicle',
            groups = Config.Groups,
            distance = 4.0,
            onSelect = function() storeVehicle(vehicleNearSpot(s)) end,
        },
    }
    -- FiveM Project 2026-12-04: Police Fleet desk (fp_carvalue) on the Mission Row car garage spots - buy your own police car
    if not isHeli and st.id == 'mrpd' then
        options[#options + 1] = {
            name = ('fp_spot_%s_%s_fleet'):format(st.id, typeName),
            icon = 'fa-solid fa-id-card',
            label = 'Police Fleet desk (buy your own car)',
            groups = Config.Groups,
            distance = 3.0,
            canInteract = function() return not cache.vehicle and GetResourceState('fp_carvalue') == 'started' end,
            onSelect = function() TriggerEvent('fp_carvalue:client:openFleet', st.id) end,
        }
    end
    return options
end

local function makeOption(st, typeName)
    local t = Config.Types[typeName]
    local opt = {
        name = ('fp_spot_%s_%s'):format(st.id, typeName),
        icon = t.icon,
        label = t.label,
        groups = Config.Groups,
        distance = 2.0,
    }
    if typeName == 'duty' then
        opt.onSelect = toggleDuty
    elseif typeName == 'locker' then
        opt.onSelect = function()
            exports.ox_inventory:openInventory('stash', st.stash)
        end
    elseif typeName == 'armory' then
        -- FiveM Project: armory - same rank-gated PoliceArmoury shop at every station
        opt.label = 'Open police armory'
        opt.onSelect = function()
            exports.ox_inventory:openInventory('shop', { type = Config.ArmoryShop })
        end
    elseif typeName == 'clothing' then
        opt.label = 'Change clothes / uniform'
        opt.onSelect = function()
            TriggerEvent('illenium-appearance:client:fpOpenJobClothing')
        end
    end
    return opt
end

local function buildZones()
    clearZones()
    if not data then return end
    for _, st in ipairs(data.stations) do
        for _, typeName in ipairs(Config.TypeOrder) do
            for i, s in ipairs((st.spots and st.spots[typeName]) or {}) do
                zoneIds[#zoneIds + 1] = exports.ox_target:addBoxZone({
                    coords = vec3(s.x, s.y, s.z),
                    size = vec3(s.w, s.l, s.hgt),
                    rotation = s.h or 0.0,
                    debug = showSpots,
                    options = Config.Types[typeName].spawn and makeGarageOptions(st, typeName, i, s) or { makeOption(st, typeName) },
                })
            end
        end
    end
end

-- FiveM Project: map blips for the armory spots (cops only), rebuilt whenever spots change
local blips = {}

local function clearBlips()
    for _, b in ipairs(blips) do
        if DoesBlipExist(b) then RemoveBlip(b) end
    end
    blips = {}
end

local function isCop()
    local ok, res = pcall(function() return exports.qbx_core:HasGroup(Config.Groups) end)
    return ok and res == true
end

local function buildBlips()
    clearBlips()
    local cfg = Config.ArmoryBlip
    if not data or not cfg or not isCop() then return end
    for _, st in ipairs(data.stations) do
        for _, s in ipairs((st.spots and st.spots.armory) or {}) do
            local b = AddBlipForCoord(s.x, s.y, s.z)
            SetBlipSprite(b, cfg.sprite)
            SetBlipColour(b, cfg.colour)
            SetBlipScale(b, cfg.scale)
            SetBlipAsShortRange(b, true)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentSubstringPlayerName(cfg.label)
            EndTextCommandSetBlipName(b)
            blips[#blips + 1] = b
        end
    end
end

RegisterNetEvent('QBCore:Client:OnJobUpdate', function() SetTimeout(500, buildBlips) end)
RegisterNetEvent('QBCore:Client:OnPlayerLoaded', function() SetTimeout(1500, buildBlips) end)

RegisterNetEvent('fp_spoteditor:sync', function(newData)
    data = newData
    buildZones()
    buildBlips()
end)

local function fetch()
    data = lib.callback.await('fp_spoteditor:get', false)
    buildZones()
    buildBlips()
end

CreateThread(function()
    Wait(2000)
    fetch()
end)

-- FiveM Project: 1.2.0 - hold Left Alt on a police vehicle near any garage/helipad spot to store it
local function nearGarageSpot(pos)
    if not data then return false end
    for _, st in ipairs(data.stations) do
        for _, typeName in ipairs({ 'garage', 'heli' }) do
            for _, s in ipairs((st.spots and st.spots[typeName]) or {}) do
                if #(pos - vec3(s.x, s.y, s.z)) <= Config.StoreRadius then return true end
                if s.spawn and #(pos - vec3(s.spawn.x, s.spawn.y, s.spawn.z)) <= Config.StoreRadius then return true end
            end
        end
    end
    return false
end

exports.ox_target:addGlobalVehicle({
    {
        name = 'fp_garage_store_vehicle',
        icon = 'fa-solid fa-square-parking',
        label = 'Store police vehicle',
        groups = Config.Groups,
        distance = 3.0,
        canInteract = function(entity)
            local cls = GetVehicleClass(entity)
            if cls ~= 18 and not Entity(entity).state.fpPoliceVehicle then return false end
            return nearGarageSpot(GetEntityCoords(entity))
        end,
        onSelect = function(d) storeVehicle(d.entity) end,
    },
})

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then
        clearZones() clearBlips()
        exports.ox_target:removeGlobalVehicle('fp_garage_store_vehicle')
    end
end)

------------------------------------------------------------------------
-- Show spots: coloured markers + labels so you can see where they are
------------------------------------------------------------------------
local function draw3dText(x, y, z, text)
    SetDrawOrigin(x, y, z, 0)
    SetTextScale(0.32, 0.32)
    SetTextFont(4)
    SetTextCentre(true)
    SetTextOutline()
    SetTextColour(255, 255, 255, 230)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(0.0, 0.0)
    ClearDrawOrigin()
end

local function showLoop()
    CreateThread(function()
        while showSpots do
            local me = GetEntityCoords(cache.ped)
            if data then
                for _, st in ipairs(data.stations) do
                    for _, typeName in ipairs(Config.TypeOrder) do
                        local t = Config.Types[typeName]
                        for i, s in ipairs((st.spots and st.spots[typeName]) or {}) do
                            if #(me - vec3(s.x, s.y, s.z)) < 40.0 then
                                local c = t.color
                                if fpRingsOn() then DrawMarker(1, s.x, s.y, s.z - 0.98, 0, 0, 0, 0, 0, 0, 1.0, 1.0, 0.4, c[1], c[2], c[3], 140, false, false, 2, false, nil, nil, false) end
                                draw3dText(s.x, s.y, s.z + 0.6, ('%s #%d~n~%s'):format(t.label, i, st.label))
                            end
                            -- FiveM Project: 1.2.0 - garage/helipad: also show where the vehicle appears
                            local sp = t.spawn and s.spawn
                            if sp and #(me - vec3(sp.x, sp.y, sp.z)) < 60.0 then
                                local c = t.color
                                DrawMarker(typeName == 'heli' and 34 or 36, sp.x, sp.y, sp.z + 0.3, 0, 0, 0, 0, 0, (sp.h or 0.0) + 180.0, 1.5, 1.5, 1.5, c[1], c[2], c[3], 200, false, false, 2, false, nil, nil, false)
                                DrawLine(s.x, s.y, s.z, sp.x, sp.y, sp.z, c[1], c[2], c[3], 200)
                                draw3dText(sp.x, sp.y, sp.z + 1.4, ('%s spawn #%d~n~%s'):format(typeName == 'heli' and 'Heli' or 'Car', i, st.label))
                            end
                        end
                    end
                end
            end
            Wait(0)
        end
    end)
end

------------------------------------------------------------------------
-- Editor menu (/spots)
------------------------------------------------------------------------
local openMain, openStation, openType, openSpot

local function here()
    local c = GetEntityCoords(cache.ped)
    return { x = c.x, y = c.y, z = c.z, h = GetEntityHeading(cache.ped) }
end

-- FiveM Project: 1.2.0 - car spawn = the car you sit in (if any), otherwise where you stand
local function spawnHere()
    local ent = cache.vehicle or cache.ped
    local c = GetEntityCoords(ent)
    return { x = c.x, y = c.y, z = c.z, h = GetEntityHeading(ent) }
end

local function edit(action, payload)
    TriggerServerEvent('fp_spoteditor:edit', action, payload)
end

local function getStation(id)
    for _, st in ipairs(data.stations) do
        if st.id == id then return st end
    end
end

openSpot = function(stId, typeName, index)
    local st = getStation(stId)
    local s = st and st.spots[typeName] and st.spots[typeName][index]
    if not s then return openType(stId, typeName) end
    local t = Config.Types[typeName]
    local back = function() Wait(400) openSpot(stId, typeName, index) end
    local options = {
            {
                title = 'Move it to where I am standing',
                description = 'Walk to the new place first, face the way it should face, then pick this',
                icon = 'location-crosshairs',
                onSelect = function()
                    edit('move', { station = stId, type = typeName, index = index, spot = here() })
                    back()
                end,
            },
            {
                title = 'Teleport me to it',
                icon = 'person-walking-arrow-right',
                onSelect = function()
                    SetEntityCoords(cache.ped, s.x, s.y, s.z - 0.9, false, false, false, false)
                end,
            },
            {
                title = 'Change its size',
                description = ('Now %.1f wide x %.1f long x %.1f high (metres)'):format(s.w, s.l, s.hgt),
                icon = 'up-right-and-down-left-from-center',
                onSelect = function()
                    local input = lib.inputDialog('Spot size (metres)', {
                        { type = 'number', label = 'Width', default = s.w, min = 0.3, max = 20, precision = 1, step = 0.1 },
                        { type = 'number', label = 'Length', default = s.l, min = 0.3, max = 20, precision = 1, step = 0.1 },
                        { type = 'number', label = 'Height', default = s.hgt, min = 0.3, max = 20, precision = 1, step = 0.1 },
                    })
                    if input then
                        edit('resize', { station = stId, type = typeName, index = index, spot = { w = input[1], l = input[2], hgt = input[3] } })
                    end
                    back()
                end,
            },
            {
                title = 'Delete this spot',
                icon = 'trash',
                iconColor = '#ef4444',
                onSelect = function()
                    local ok = lib.alertDialog({ header = 'Delete spot?', content = ('Delete %s #%d at %s?'):format(t.label, index, st.label), centered = true, cancel = true })
                    if ok == 'confirm' then
                        edit('delete', { station = stId, type = typeName, index = index })
                        Wait(400)
                        return openType(stId, typeName)
                    end
                    back()
                end,
            },
    }
    -- FiveM Project: 1.2.0 - garages/helipads have a second point: where the vehicle appears
    if t.spawn then
        local sp = s.spawn or s
        local what = typeName == 'heli' and 'helicopter' or 'car'
        table.insert(options, 2, {
            title = ('Set %s spawn to where I am standing'):format(what),
            description = ('Stand (or sit in a car) where the %s should appear, facing the way it should point. Now %.1f m from you'):format(what, #(GetEntityCoords(cache.ped) - vec3(sp.x, sp.y, sp.z))),
            icon = typeName == 'heli' and 'helicopter' or 'car',
            onSelect = function()
                edit('setSpawn', { station = stId, type = typeName, index = index, spawn = spawnHere() })
                back()
            end,
        })
        table.insert(options, 4, {
            title = ('Teleport me to the %s spawn'):format(what),
            icon = 'person-walking-arrow-right',
            onSelect = function()
                SetEntityCoords(cache.ped, sp.x, sp.y, sp.z - 0.9, false, false, false, false)
            end,
        })
    end
    lib.registerContext({
        id = 'fp_spot_one',
        title = ('%s #%d - %s'):format(t.label, index, st.label),
        menu = 'fp_spot_type',
        options = options,
    })
    lib.showContext('fp_spot_one')
end

openType = function(stId, typeName)
    local st = getStation(stId)
    if not st then return openMain() end
    local t = Config.Types[typeName]
    local list = (st.spots and st.spots[typeName]) or {}
    local me = GetEntityCoords(cache.ped)
    local options = {
        {
            title = 'Add a new one where I am standing',
            icon = 'plus',
            onSelect = function()
                local spot = here()
                spot.w, spot.l, spot.hgt = t.size[1], t.size[2], t.size[3]
                if t.spawn then
                    spot.spawn = spawnHere() -- FiveM Project: 1.2.0 - starts on top of you; set it with 'Set car spawn'
                    notify('Now open the new spot and use "Set spawn to where I am standing" where the vehicle should appear')
                end
                edit('add', { station = stId, type = typeName, spot = spot })
                Wait(400)
                openType(stId, typeName)
            end,
        },
    }
    for i, s in ipairs(list) do
        options[#options + 1] = {
            title = ('%s #%d'):format(t.label, i),
            description = ('%.1f m from you  |  %.2f, %.2f, %.2f'):format(#(me - vec3(s.x, s.y, s.z)), s.x, s.y, s.z),
            icon = 'location-dot',
            arrow = true,
            onSelect = function() openSpot(stId, typeName, i) end,
        }
    end
    lib.registerContext({ id = 'fp_spot_type', title = ('%s - %s'):format(t.label, st.label), menu = 'fp_spot_station', options = options })
    lib.showContext('fp_spot_type')
end

openStation = function(stId)
    local st = getStation(stId)
    if not st then return openMain() end
    local options = {}
    for _, typeName in ipairs(Config.TypeOrder) do
        local t = Config.Types[typeName]
        local n = #((st.spots and st.spots[typeName]) or {})
        options[#options + 1] = {
            title = t.label,
            description = ('%d spot(s)'):format(n),
            icon = t.icon:gsub('^fa%-solid fa%-', ''),
            arrow = true,
            onSelect = function() openType(stId, typeName) end,
        }
    end
    options[#options + 1] = {
        title = 'Rename station',
        icon = 'pen',
        onSelect = function()
            local input = lib.inputDialog('Rename station', { { type = 'input', label = 'Name', default = st.label, required = true, max = 60 } })
            if input then edit('renameStation', { station = stId, label = input[1] }) end
            Wait(400)
            openStation(stId)
        end,
    }
    options[#options + 1] = {
        title = 'Delete station',
        description = 'Removes all its spots. Locker items stay saved.',
        icon = 'trash',
        iconColor = '#ef4444',
        onSelect = function()
            local ok = lib.alertDialog({ header = 'Delete station?', content = ('Delete %s and all of its spots?'):format(st.label), centered = true, cancel = true })
            if ok == 'confirm' then edit('deleteStation', { station = stId }) end
            Wait(400)
            openMain()
        end,
    }
    lib.registerContext({ id = 'fp_spot_station', title = st.label, menu = 'fp_spot_main', options = options })
    lib.showContext('fp_spot_station')
end

openMain = function()
    if not data then fetch() end
    if not data then return notify('Spots are still loading, try again', 'error') end
    local options = {
        {
            title = showSpots and 'Hide spots' or 'Show spots',
            description = 'Coloured circles + labels on every spot near you (blue = clock-in, green = locker, yellow = changing room, purple = armory, orange = car garage, cyan = helipad; the car/heli icon is where the vehicle appears)',
            icon = showSpots and 'eye-slash' or 'eye',
            onSelect = function()
                showSpots = not showSpots
                if showSpots then showLoop() end
                buildZones()
                openMain()
            end,
        },
    }
    for _, st in ipairs(data.stations) do
        options[#options + 1] = {
            title = st.label,
            icon = 'building-shield',
            arrow = true,
            onSelect = function() openStation(st.id) end,
        }
    end
    options[#options + 1] = {
        title = 'Add a new station',
        icon = 'plus',
        onSelect = function()
            local input = lib.inputDialog('New station', { { type = 'input', label = 'Name (e.g. Vespucci PD)', required = true, max = 60 } })
            if input then edit('addStation', { label = input[1] }) end
            Wait(400)
            openMain()
        end,
    }
    lib.registerContext({ id = 'fp_spot_main', title = 'Police spot editor', options = options })
    lib.showContext('fp_spot_main')
end

RegisterNetEvent('fp_spoteditor:openMenu', function()
    openMain()
end)
