-- FiveM Project: fp_spoteditor server - stores the spots, checks admin rights, registers the lockers, guards the armory,
-- spawns/stores police vehicles at garage and helipad spots (1.2.0)
local RES = GetCurrentResourceName()
local FILE = 'data/spots.json'
local data

local function copy(t)
    if type(t) ~= 'table' then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = copy(v) end
    return out
end

-- FiveM Project: older spots.json files have no armory spots yet - give each known station its starting armory once
local function migrate(d)
    local changedAny = false
    local defaults = {}
    for _, st in ipairs(Config.DefaultStations) do defaults[st.id] = st end
    for _, st in ipairs(d.stations) do
        st.spots = st.spots or {}
        for _, typeName in ipairs(Config.TypeOrder) do
            if st.spots[typeName] == nil then
                local def = defaults[st.id]
                st.spots[typeName] = copy((def and def.spots and def.spots[typeName]) or {})
                changedAny = true
            end
        end
    end
    return changedAny
end

local function load()
    local raw = LoadResourceFile(RES, FILE)
    if raw and raw ~= '' then
        local ok, decoded = pcall(json.decode, raw)
        if ok and type(decoded) == 'table' and type(decoded.stations) == 'table' then
            return decoded, migrate(decoded)
        end
        print('^1[fp_spoteditor]^7 data/spots.json is broken, using the starting spots from config.lua')
    end
    return { stations = copy(Config.DefaultStations) }
end

local function save()
    local ok, out = pcall(json.encode, data, { indent = true })
    if not ok or type(out) ~= 'string' then out = json.encode(data) end
    if not SaveResourceFile(RES, FILE, out, -1) then
        print('^1[fp_spoteditor]^7 could not write data/spots.json')
    end
end

local function findStation(id)
    for i, st in ipairs(data.stations) do
        if st.id == id then return st, i end
    end
end

local function registerLockers()
    for _, st in ipairs(data.stations) do
        if st.stash then
            local coords = {}
            for _, s in ipairs((st.spots and st.spots.locker) or {}) do
                coords[#coords + 1] = vec3(s.x, s.y, s.z)
            end
            exports.ox_inventory:RegisterStash(st.stash, ('Personal locker (%s)'):format(st.label),
                Config.LockerSlots, Config.LockerWeight, true, Config.Groups, #coords > 0 and coords or nil)
        end
    end
end

local function sync(target)
    TriggerClientEvent('fp_spoteditor:sync', target or -1, data)
end

local function changed()
    save()
    registerLockers()
    sync()
end

local function isAdmin(src)
    return IsPlayerAceAllowed(src, Config.AdminAce) or IsPlayerAceAllowed(src, 'admin')
end

local function num(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= v then return nil end
    if lo and v < lo then v = lo end
    if hi and v > hi then v = hi end
    return v
end

local function cleanSpot(s, typeName)
    if type(s) ~= 'table' then return nil end
    local def = Config.Types[typeName].size
    local x, y, z = num(s.x, -10000, 10000), num(s.y, -10000, 10000), num(s.z, -1000, 3000)
    if not x or not y or not z then return nil end
    local out = {
        x = x, y = y, z = z,
        h = num(s.h, -360, 720) or 0.0,
        w = num(s.w, 0.3, 20) or def[1],
        l = num(s.l, 0.3, 20) or def[2],
        hgt = num(s.hgt, 0.3, 20) or def[3],
    }
    -- FiveM Project: 1.2.0 - garage/helipad spots also keep where the vehicle appears (defaults to the spot itself)
    if Config.Types[typeName].spawn then
        local sp = type(s.spawn) == 'table' and s.spawn or {}
        local sx, sy, sz = num(sp.x, -10000, 10000), num(sp.y, -10000, 10000), num(sp.z, -1000, 3000)
        if sx and sy and sz then
            out.spawn = { x = sx, y = sy, z = sz, h = num(sp.h, -360, 720) or out.h }
        else
            out.spawn = { x = x, y = y, z = z, h = out.h }
        end
    end
    return out
end

CreateThread(function()
    local migrated
    data, migrated = load()
    if migrated or not LoadResourceFile(RES, FILE) then save() end
    -- wait one tick so qbx_police's own 'policelocker' registration does not overwrite ours
    Wait(1000)
    registerLockers()
    local count = 0
    for _, st in ipairs(data.stations) do
        for _, list in pairs(st.spots or {}) do count = count + #list end
    end
    print(('^2[fp_spoteditor]^7 loaded %d stations, %d spots. Admins: /%s'):format(#data.stations, count, Config.Command))
end)

lib.callback.register('fp_spoteditor:get', function()
    while not data do Wait(100) end
    return data
end)

lib.addCommand(Config.Command, {
    help = 'Move police clock-in, locker, changing room, armory, garage and helipad spots (admin)',
    restricted = 'group.admin',
}, function(source)
    TriggerClientEvent('fp_spoteditor:openMenu', source)
end)

-- action = 'add' | 'move' | 'resize' | 'delete' | 'addStation' | 'renameStation' | 'deleteStation'
RegisterNetEvent('fp_spoteditor:edit', function(action, p)
    local src = source
    if not isAdmin(src) then return end
    if type(p) ~= 'table' or not data then return end

    if action == 'addStation' then
        local label = type(p.label) == 'string' and p.label:sub(1, 60) or nil
        if not label or label == '' then return end
        local id = ('st%d'):format(os.time())
        data.stations[#data.stations + 1] = {
            id = id, label = label, stash = 'policelocker_' .. id,
            spots = { duty = {}, locker = {}, clothing = {}, armory = {}, garage = {}, heli = {} },
        }
        changed()
        return TriggerClientEvent('ox_lib:notify', src, { type = 'success', description = ('Station "%s" added'):format(label) })
    end

    local st, idx = findStation(p.station)
    if not st then return end

    if action == 'renameStation' then
        local label = type(p.label) == 'string' and p.label:sub(1, 60) or nil
        if not label or label == '' then return end
        st.label = label
        return changed()
    elseif action == 'deleteStation' then
        table.remove(data.stations, idx)
        changed()
        return TriggerClientEvent('ox_lib:notify', src, { type = 'inform', description = ('Station "%s" deleted (locker items are kept in the database)'):format(st.label) })
    end

    local typeName = p.type
    if not Config.Types[typeName] then return end
    st.spots = st.spots or {}
    st.spots[typeName] = st.spots[typeName] or {}
    local list = st.spots[typeName]

    if action == 'add' then
        local spot = cleanSpot(p.spot, typeName)
        if not spot then return end
        list[#list + 1] = spot
    elseif action == 'move' or action == 'resize' then
        local i = math.tointeger(tonumber(p.index))
        if not i or not list[i] then return end
        local merged = copy(list[i])
        for k, v in pairs(p.spot or {}) do merged[k] = v end
        local spot = cleanSpot(merged, typeName)
        if not spot then return end
        list[i] = spot
    elseif action == 'setSpawn' then -- FiveM Project: 1.2.0 - move only the vehicle spawn point of a garage/helipad
        if not Config.Types[typeName].spawn then return end
        local i = math.tointeger(tonumber(p.index))
        if not i or not list[i] or type(p.spawn) ~= 'table' then return end
        local merged = copy(list[i])
        merged.spawn = p.spawn
        local spot = cleanSpot(merged, typeName)
        if not spot then return end
        list[i] = spot
    elseif action == 'delete' then
        local i = math.tointeger(tonumber(p.index))
        if not i or not list[i] then return end
        table.remove(list, i)
    else
        return
    end

    changed()
    TriggerClientEvent('ox_lib:notify', src, { type = 'success', description = ('%s at %s saved'):format(Config.Types[typeName].label, st.label) })
end)

------------------------------------------------------------------------
-- FiveM Project: police armory. The PoliceArmoury shop has no fixed places any more;
-- it only opens while you stand at an Armory spot from /spots, so moving a spot works
-- straight away for everyone. On duty = fp_policegear hook, job = shop groups,
-- rank per item = 'grade' in ox_inventory data/shops.lua.
------------------------------------------------------------------------
local function nearArmory(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or not data then return false end
    local pos = GetEntityCoords(ped)
    for _, st in ipairs(data.stations) do
        for _, s in ipairs((st.spots and st.spots.armory) or {}) do
            local reach = math.max(s.w or 2.0, s.l or 2.0, s.hgt or 2.0) / 2 + (Config.ArmoryReach or 3.0)
            if #(pos - vec3(s.x, s.y, s.z)) <= reach then return true end
        end
    end
    return false
end

local armoryHook = exports.ox_inventory:registerHook('openShop', function(payload)
    if nearArmory(payload.source) then return true end
    TriggerClientEvent('ox_lib:notify', payload.source, {
        type = 'error',
        description = 'Use the armory at a police station.',
    })
    return false
end, {
    typeFilter = { [Config.ArmoryShop] = true },
})

print(('^2[fp_spoteditor]^7 armory spots guard active (%s)'):format(armoryHook or 'no hook id'))

------------------------------------------------------------------------
-- FiveM Project: 1.2.0 - police garages and helipads.
-- Take out: on-duty cop of police/bcso/sasp, standing at a Car garage / Helipad spot, picks a
-- vehicle allowed for their job + rank in qbx_police config/client.lua. It spawns at the spot's
-- car spawn point with keys (qbx_vehiclekeys) and a full ox_fuel tank, same as phase 4.
-- Store: any police vehicle close to a garage/helipad spot is put away (deleted).
------------------------------------------------------------------------
local okCfg, policeCfg = pcall(require, '@qbx_police.config.client')
if not okCfg or type(policeCfg) ~= 'table' then
    print('^1[fp_spoteditor]^7 could not read qbx_police config/client.lua - garages have no vehicles: ' .. tostring(policeCfg))
    policeCfg = {}
end

local function vehicleListFor(jobName, grade)
    local lists = (policeCfg.jobAuthorizedVehicles and policeCfg.jobAuthorizedVehicles[jobName]) or policeCfg.authorizedVehicles or {}
    local out = {}
    for model, label in pairs(lists[grade] or {}) do out[model] = label end
    for model, label in pairs(policeCfg.whitelistedVehicles or {}) do out[model] = label end
    return out
end

local function heliModel()
    return policeCfg.policeHelicopter or 'polmav'
end

-- every model any police garage can hand out (used to recognise police vehicles when storing)
local policeModels = {}
local function addModels(lists)
    for _, byGrade in pairs(lists or {}) do
        for model in pairs(byGrade) do policeModels[joaat(model)] = true end
    end
end
addModels(policeCfg.authorizedVehicles)
for _, lists in pairs(policeCfg.jobAuthorizedVehicles or {}) do addModels(lists) end
for model in pairs(policeCfg.whitelistedVehicles or {}) do policeModels[joaat(model)] = true end
policeModels[joaat(heliModel())] = true

local function getCop(src)
    local player = exports.qbx_core:GetPlayer(src)
    if not player then return nil end
    local job = player.PlayerData.job
    if not job or Config.Groups[job.name] == nil then return nil end
    return job
end

local function nearBox(pos, s, extra)
    local reach = math.max(s.w or 2.0, s.l or 2.0, s.hgt or 2.0) / 2 + (extra or 0.0)
    return #(pos - vec3(s.x, s.y, s.z)) <= reach
end

local function getSpot(stationId, typeName, index)
    if not data or (typeName ~= 'garage' and typeName ~= 'heli') then return nil end
    local st = findStation(stationId)
    local list = st and st.spots and st.spots[typeName]
    return list and list[math.tointeger(tonumber(index)) or -1], st
end

-- FiveM Project 2026-12-04: fp_carvalue (Police Fleet desk) checks the player stands at one of a station's garage spots
exports('IsNearSpot', function(src, stationId, typeName, extra)
    if not data or (typeName ~= 'garage' and typeName ~= 'heli') then return false end
    local st = findStation(stationId)
    local ped = GetPlayerPed(src)
    if not st or not ped or ped == 0 then return false end
    local pos = GetEntityCoords(ped)
    for _, s in ipairs((st.spots and st.spots[typeName]) or {}) do
        if nearBox(pos, s, extra) then return true end
    end
    return false
end)

local function spawnBlocked(sp)
    local p = vec3(sp.x, sp.y, sp.z)
    for _, veh in ipairs(GetAllVehicles()) do
        if DoesEntityExist(veh) and #(GetEntityCoords(veh) - p) <= Config.SpawnClearRadius then return true end
    end
    return false
end

local function randomDigits(n)
    local t = {}
    for i = 1, n do t[i] = tostring(math.random(0, 9)) end
    return table.concat(t)
end

lib.callback.register('fp_spoteditor:vehicleList', function(src, typeName)
    local job = getCop(src)
    if not job then return nil end
    if typeName == 'heli' then
        local minGrade = policeCfg.helicopterMinGrade or 0
        if job.grade.level < minGrade then return {}, minGrade end
        return { [heliModel()] = 'Police Maverick' }
    end
    return vehicleListFor(job.name, job.grade.level)
end)

local busy = {}

lib.callback.register('fp_spoteditor:takeVehicle', function(src, stationId, typeName, index, model)
    if busy[src] then return false, 'Please wait a moment' end
    local job = getCop(src)
    if not job or job.type ~= 'leo' then return false, 'Only police can use this garage' end
    if not job.onduty then return false, 'Clock in at the front desk first' end
    local s = getSpot(stationId, typeName, index)
    if not s then return false, 'This garage spot does not exist any more' end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or not nearBox(GetEntityCoords(ped), s, Config.GarageReach) then
        return false, 'Stand at the garage spot to take out a vehicle'
    end
    if type(model) ~= 'string' then return false, 'Pick a vehicle' end

    local plate
    if typeName == 'heli' then
        if job.grade.level < (policeCfg.helicopterMinGrade or 0) then return false, 'Your rank cannot fly the helicopter yet' end
        if model ~= heliModel() then return false, 'That helicopter is not allowed' end
        plate = (Config.HeliPlatePrefix or 'ZULU') .. randomDigits(4)
    else
        if not vehicleListFor(job.name, job.grade.level)[model] then return false, 'Your rank cannot take that vehicle' end
        plate = ((Config.PlatePrefix and Config.PlatePrefix[job.name]) or 'LSPD'):sub(1, 4) .. randomDigits(4)
    end

    local sp = s.spawn or s
    if spawnBlocked(sp) then return false, 'Something is parked on the spawn spot. Store or move it first.' end

    busy[src] = true
    local ok, netId, veh = pcall(qbx.spawnVehicle, {
        model = model,
        spawnSource = vec4(sp.x, sp.y, sp.z, sp.h or s.h or 0.0),
        warp = ped,
    })
    busy[src] = nil
    if not ok or not netId or netId == 0 or not veh or veh == 0 then
        print(('^1[fp_spoteditor]^7 could not spawn %s for %s: %s'):format(model, src, tostring(netId)))
        return false, 'The vehicle could not be spawned, try again'
    end

    SetVehicleNumberPlateText(veh, plate)
    exports.qbx_vehiclekeys:GiveKeys(src, veh)
    Entity(veh).state:set('fuel', 100.0, true) -- full ox_fuel tank, same as phase 4
    Entity(veh).state:set('fpPoliceVehicle', true, true)
    return netId
end)

local function isPoliceVehicle(veh)
    if Entity(veh).state.fpPoliceVehicle then return true end
    return policeModels[GetEntityModel(veh)] == true
end

local function nearAnyGarage(pos)
    for _, st in ipairs(data and data.stations or {}) do
        for _, typeName in ipairs({ 'garage', 'heli' }) do
            for _, s in ipairs((st.spots and st.spots[typeName]) or {}) do
                if #(pos - vec3(s.x, s.y, s.z)) <= Config.StoreRadius then return true end
                local sp = s.spawn
                if sp and #(pos - vec3(sp.x, sp.y, sp.z)) <= Config.StoreRadius then return true end
            end
        end
    end
    return false
end

lib.callback.register('fp_spoteditor:storeVehicle', function(src, netId)
    local job = getCop(src)
    if not job or job.type ~= 'leo' then return false, 'Only police can store vehicles here' end
    local veh = NetworkGetEntityFromNetworkId(tonumber(netId) or 0)
    if not veh or veh == 0 or not DoesEntityExist(veh) or GetEntityType(veh) ~= 2 then return false, 'No vehicle found' end
    -- FiveM Project 2026-12-04: personal (owned) police cars are parked in the Police garage, never deleted here
    local ownedId = Entity(veh).state.vehicleid
    if not ownedId then
        local okId, id = pcall(function() return exports.qbx_vehicles:GetVehicleIdByPlate(GetVehicleNumberPlateText(veh)) end)
        ownedId = okId and id or nil
    end
    if ownedId then return false, 'This is a personal car. Park it at the Police garage (Mission Row back lot).' end
    if not isPoliceVehicle(veh) then return false, 'Only police vehicles can be stored here' end
    local ped = GetPlayerPed(src)
    local vpos = GetEntityCoords(veh)
    if #(GetEntityCoords(ped) - vpos) > 10.0 then return false, 'Get closer to the vehicle' end
    if not nearAnyGarage(vpos) then return false, 'Bring the vehicle to a police garage or helipad first' end
    for seat = -1, 6 do
        local occupant = GetPedInVehicleSeat(veh, seat)
        if occupant and occupant ~= 0 and occupant ~= ped and IsPedAPlayer(occupant) then
            return false, 'Everyone else has to get out first'
        end
    end
    DeleteEntity(veh)
    return true
end)

AddEventHandler('playerDropped', function() busy[source] = nil end)
