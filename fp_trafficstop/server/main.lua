-- FiveM Project: fp_trafficstop - server side
--[[
    HOW IT WORKS (the short version)
    --------------------------------
    1. An officer presses the key (or third-eyes a car). Their game finds the
       NPC car in front of them and asks this file to start a stop.
    2. The SERVER checks everything (on duty? close enough? a real NPC and
       not another script's car? cooldown?), rolls what the driver does
       (comply / flee / foot bail / hostile) and makes up the driver's ID
       and the car's registration.
    3. The driver's "orders" are written onto the ped and its car in a state
       bag called `fpStop` (same idea as fp_aicrime's `fpAi`). Whichever
       player's game owns the NPC applies them (client/ai.lua), so the AI
       keeps working when ownership moves to another player.
    4. Every second the server checks each stop: did the car stop, did the
       suspect get away, is anyone still nearby, has it timed out?
    5. When a stop is over the server either lets the NPC go back to normal
       traffic (released) or deletes the car and driver itself. Nothing is
       left behind as a "ghost car".

    Every reward is paid here, never on the client, and is capped per hour.
]]

local Stops = {}          -- [id] = stop table (see newStop)
local nextId = 0
local lastStart = {}      -- [src] = os.time() of the last stop they started
local lastCitation = {}   -- [src] = os.time() of their last citation
local earnings = {}       -- [citizenid] = { since = os.time(), amount = 0 }
local pending = {}        -- entities waiting to be deleted (bodies, towed cars)
local releasing = {}      -- [id] = pedNet, released drivers still driving off (20 s)

local TICK_MS = 1000

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function debug(...)
    if Config.Debug then print('^5[fp_trafficstop]^7', ...) end
end

local function notify(src, msg, typ)
    TriggerClientEvent('ox_lib:notify', src, {
        title = 'Traffic Stop', description = msg, type = typ or 'inform', duration = 6000,
    })
end

local function dist(a, b)
    return #(vec3(a.x, a.y, a.z) - vec3(b.x, b.y, b.z))
end

local function exists(e)
    return e and e ~= 0 and DoesEntityExist(e)
end

-- FiveM Project: true if a player is close enough to get stuck in leftover
-- collision when this entity is deleted (standing at the trunk, against the bumper).
local function playerCloseTo(entity, range)
    if not exists(entity) then return false end
    local pos = GetEntityCoords(entity)
    for _, id in ipairs(GetPlayers()) do
        local p = GetPlayerPed(id)
        if exists(p) and dist(GetEntityCoords(p), pos) < range then
            return true
        end
    end
    return false
end

local function chance(pct)
    return math.random(1, 100) <= (pct or 0)
end

-- Pick a key from a { key = weight } table, e.g. { comply = 70, flee = 20 }
local function weightedPick(weights)
    local keys, total = {}, 0
    for k, w in pairs(weights) do
        if (w or 0) > 0 then keys[#keys + 1] = k; total = total + w end
    end
    if total <= 0 then return nil end
    table.sort(keys) -- fixed order so it's easy to reason about
    local roll = math.random() * total
    for _, k in ipairs(keys) do
        roll = roll - weights[k]
        if roll <= 0 then return k end
    end
    return keys[#keys]
end

-- Short, safe text from the client (only used for display)
local function cleanText(text, max)
    if type(text) ~= 'string' then return nil end
    text = text:gsub('[<>]', ''):sub(1, max or 40)
    return text
end

---------------------------------------------------------------------------
-- Police helpers (same approach as fp_aicrime)
---------------------------------------------------------------------------
local function getOnDutyCops()
    local ok, _, sources = pcall(function()
        return exports.qbx_core:GetDutyCountType(Config.PoliceJobType)
    end)
    if ok and type(sources) == 'table' then return sources end
    return {}
end

local function isOnDutyCop(src)
    local player = exports.qbx_core:GetPlayer(src)
    local job = player and player.PlayerData and player.PlayerData.job
    return job ~= nil and job.type == Config.PoliceJobType and job.onduty == true
end

-- Nearest on-duty officer to a position: returns src, distance
local function nearestCop(coords, cops)
    local best, bestDist = nil, math.huge
    for _, src in ipairs(cops or getOnDutyCops()) do
        local ped = GetPlayerPed(src)
        if exists(ped) then
            local d = dist(GetEntityCoords(ped), coords)
            if d < bestDist then best, bestDist = src, d end
        end
    end
    return best, bestDist
end

-- Is officer `src` on foot within `range` of the stop's driver or car?
local function officerNear(src, stop, range)
    local cped = GetPlayerPed(src)
    if not exists(cped) then return false end
    local c = GetEntityCoords(cped)
    if exists(stop.ped) and dist(c, GetEntityCoords(stop.ped)) <= range then return true end
    if exists(stop.veh) and dist(c, GetEntityCoords(stop.veh)) <= range then return true end
    return false
end

---------------------------------------------------------------------------
-- Money (server only, capped per character per hour)
---------------------------------------------------------------------------
local function pay(src, amount, reason)
    if not Config.Rewards.Enabled or not amount or amount <= 0 then return 0 end
    if not isOnDutyCop(src) then return 0 end
    local player = exports.qbx_core:GetPlayer(src)
    if not player then return 0 end

    local cid = player.PlayerData.citizenid
    local now = os.time()
    local e = earnings[cid]
    if not e or now - e.since >= 3600 then
        e = { since = now, amount = 0 }
        earnings[cid] = e
    end
    local room = Config.Rewards.MaxPerHour - e.amount
    if room <= 0 then
        notify(src, 'You hit the hourly traffic stop pay cap, so this one is unpaid.', 'warning')
        return 0
    end
    amount = math.min(math.floor(amount), room)
    player.Functions.AddMoney(Config.Rewards.Account, amount, 'fp_trafficstop: ' .. reason)
    e.amount = e.amount + amount
    -- FiveM Project: progression XP (Lawman). The pay reason (citation, arrest...) picks the amount. [rf:trafficstop-pay]
    pcall(function() exports.fp_progression:Award(src, 'trafficstop', { key = reason }) end)
    notify(src, ('+$%d to your %s (%s)'):format(amount, Config.Rewards.Account, reason), 'success')
    return amount
end

local function payGroup(list, amount, reason)
    for src in pairs(list) do pay(src, amount, reason) end
end

---------------------------------------------------------------------------
-- Dispatch (ps-dispatch, same call fp_aicrime uses)
---------------------------------------------------------------------------
local function sendDispatch(kind, stop, info)
    if not Config.Dispatch.Enabled then return end
    local cfg = Config.Dispatch[kind]
    local cops = getOnDutyCops()
    if not cfg or #cops == 0 then return end
    local e = exists(stop.veh) and stop.veh or stop.ped
    if not exists(e) then return end
    local c = GetEntityCoords(e)

    local alert = {
        message = cfg.message,
        code = cfg.code,
        codeName = 'fp_trafficstop',
        icon = cfg.icon,
        priority = cfg.priority or 2,
        coords = vec3(c.x, c.y, c.z),
        street = stop.street,
        vehicle = stop.model,
        plate = stop.plate,
        color = stop.color,
        information = info,
        jobs = { Config.PoliceJobType },
        addToList = true,
        -- our own blip style (ps-dispatch has no preset for this code)
        alert = {
            sprite = Config.Pursuit.BlipSprite, color = Config.Pursuit.BlipColour, scale = 1.2,
            length = 2, radius = 0, sound = 'Lose_1st', sound2 = 'GTAO_FM_Events_Soundset',
            offset = false, flash = true,
        },
    }

    local ok, sent = pcall(function()
        return exports['ps-dispatch']:SendTargetedAlert(cops, alert)
    end)
    if ok and sent then return end
    debug('SendTargetedAlert unavailable, using fp_dispatch_bridge fallback')
    pcall(function()
        exports.fp_dispatch_bridge:Custom(cops[1], {
            message = alert.message, code = alert.code, dispatchCode = 'vehicletheft',
            icon = alert.icon, priority = alert.priority, coords = alert.coords,
            information = alert.information, model = alert.vehicle, plate = alert.plate,
            jobs = alert.jobs,
        })
    end)
end

-- Other resources can raise the same pursuit alert, e.g.
--   exports.fp_trafficstop:PursuitAlert(vec3(x, y, z), 'ABC123', 'Sultan', 'Stolen car')
exports('PursuitAlert', function(coords, plate, model, info)
    if not coords then return false end
    local cops = getOnDutyCops()
    if #cops == 0 then return false end
    local cfg = Config.Dispatch.Pursuit
    local ok = pcall(function()
        exports['ps-dispatch']:SendTargetedAlert(cops, {
            message = cfg.message, code = cfg.code, codeName = 'fp_trafficstop', icon = cfg.icon,
            priority = cfg.priority, coords = vec3(coords.x, coords.y, coords.z),
            vehicle = model, plate = plate, information = info,
            jobs = { Config.PoliceJobType }, addToList = true,
            alert = { sprite = Config.Pursuit.BlipSprite, color = Config.Pursuit.BlipColour, scale = 1.2,
                length = 2, radius = 0, sound = 'Lose_1st', sound2 = 'GTAO_FM_Events_Soundset',
                offset = false, flash = true },
        })
    end)
    return ok
end)

---------------------------------------------------------------------------
-- State bag (the NPC's orders) and the list of active stops for clients
---------------------------------------------------------------------------
local function publishList()
    local list = {}
    for id, stop in pairs(Stops) do list[tostring(id)] = stop.pedNet end
    for id, pedNet in pairs(releasing) do list[tostring(id)] = pedNet end
    GlobalState.fpTrafficStops = list
end

-- Write the orders onto the driver and the car. `changes` is merged in.
-- Use `false` (not nil) to switch something off.
local function pushState(stop, changes)
    for k, v in pairs(changes or {}) do stop.bag[k] = v end
    stop.bag.v = (stop.bag.v or 0) + 1 -- version: clients re-apply when it changes
    if exists(stop.ped) then Entity(stop.ped).state:set('fpStop', stop.bag, true) end
    if exists(stop.veh) then Entity(stop.veh).state:set('fpStop', stop.bag, true) end
end

local function setBehaviour(stop, b, extra)
    stop.state = b
    stop.stateSince = os.time()
    local changes = extra or {}
    changes.b = b
    pushState(stop, changes)
    debug(('stop %d -> %s'):format(stop.id, b))
end

---------------------------------------------------------------------------
-- Arrest causes (FiveM Project)
---------------------------------------------------------------------------
-- A recorded cause is required to cuff and book an NPC. Hidden records
-- (a warrant the officer never looked up) do not count until they are found.
local function causeText(stop)
    if not stop.causes then return nil end
    local keys = {}
    for k in pairs(stop.causes) do keys[#keys + 1] = k end
    if #keys == 0 then return nil end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = stop.causes[k] end
    return table.concat(parts, '; ')
end

local function addCause(stop, key, label, silent)
    if not key then return end
    stop.causes = stop.causes or {}
    local isNew = stop.causes[key] == nil
    stop.causes[key] = label or key
    if not isNew then return end
    pushState(stop, { hasCause = true, causeText = causeText(stop) })
    if not silent then
        notify(stop.officer, ('Recorded arrest cause: %s'):format(stop.causes[key]), 'success')
    end
end

local function recordClockedSpeed(stop, mph)
    if not mph or type(mph) ~= 'number' or mph <= 0 then return end
    mph = math.floor(math.min(mph, 200))
    if not stop.clockedSpeed or mph > stop.clockedSpeed then
        stop.clockedSpeed = mph
    end
    local limit = (Config.Cause and Config.Cause.SpeedLimitMph) or 70
    if stop.clockedSpeed >= limit then
        addCause(stop, 'speeding', ('Speeding (%d mph, limit %d mph)'):format(stop.clockedSpeed, limit))
    end
end

local function arrestAllowed(stop)
    if Config.Cause and Config.Cause.RequireForArrest == false then
        return true, causeText(stop)
    end
    local text = causeText(stop)
    if text then return true, text end
    local limit = (Config.Cause and Config.Cause.SpeedLimitMph) or 70
    return false, ('No recorded illegal cause to arrest this person. Check ID or the plate, search the car, or clock a speed at or above %d mph with the radar (F6).'):format(limit)
end

---------------------------------------------------------------------------
-- Cleanup (the "no ghost cars" part)
---------------------------------------------------------------------------
local function clearBag(e)
    if exists(e) then Entity(e).state:set('fpStop', nil, true) end
end

local function playerInVehicle(veh)
    for seat = -1, 6 do
        local p = GetPedInVehicleSeat(veh, seat)
        if p and p ~= 0 and IsPedAPlayer(p) then return true end
    end
    return false
end

local function deletePed(ped)
    if not exists(ped) or IsPedAPlayer(ped) then return end
    clearBag(ped)
    DeleteEntity(ped)
end

-- Deletes the car plus any NPCs riding in it. If a PLAYER is in it, or is
-- standing at it (trunk search, walking behind it), the car is handed back
-- to the game instead. Deleting a car on top of a player leaves them stuck
-- in leftover collision and they have to relog. -- FiveM Project
local function deleteVehicle(veh)
    if not exists(veh) then return true end
    clearBag(veh)
    if playerInVehicle(veh) or playerCloseTo(veh, 8.0) then
        if SetEntityOrphanMode then SetEntityOrphanMode(veh, 0) end
        return false
    end
    for seat = -1, 6 do
        local p = GetPedInVehicleSeat(veh, seat)
        if p and p ~= 0 and not IsPedAPlayer(p) then DeleteEntity(p) end
    end
    DeleteEntity(veh)
    return true
end

-- Delete later: at `deleteAt`, or sooner once no player is within `alone` m
local function deleteLater(entities, seconds, alone)
    pending[#pending + 1] = {
        entities = entities,
        deleteAt = os.time() + seconds,
        earliest = os.time() + 10,
        alone = alone or 80.0,
    }
end

-- FiveM Project: try to delete now; if a player is at the car, tow it once they leave.
local function removeVehicle(veh)
    if deleteVehicle(veh) == false and exists(veh) then
        deleteLater({ veh }, 30, 8.0)
    end
end

local function hideChaseBlip(stop)
    if stop.blipShown then
        TriggerClientEvent('fp_trafficstop:client:chaseBlip', -1, stop.id, nil)
        stop.blipShown = false
    end
end

-- how: 'release' (back to normal traffic), 'delete' (gone now), 'tow'
-- (driver gone now, car deleted once nobody is around), 'body' (dead driver)
local function endStop(stop, how)
    if not Stops[stop.id] then return end
    Stops[stop.id] = nil
    if how == 'release' then releasing[stop.id] = stop.pedNet end
    publishList()
    hideChaseBlip(stop)
    lastStart[stop.officer] = os.time()
    debug(('stop %d ended (%s)'):format(stop.id, how))

    if how == 'release' then
        -- the owning client drives off and hands the NPC back to the game
        stop.bag.b = 'release'
        stop.bag.v = (stop.bag.v or 0) + 1
        if exists(stop.ped) then Entity(stop.ped).state:set('fpStop', stop.bag, true) end
        if exists(stop.veh) then Entity(stop.veh).state:set('fpStop', stop.bag, true) end
        local ped, veh = stop.ped, stop.veh
        local id = stop.id
        SetTimeout(20000, function()
            releasing[id] = nil
            publishList()
            clearBag(ped); clearBag(veh)
            -- 0 = the game may delete them again once nobody is near
            if SetEntityOrphanMode then
                if exists(ped) then SetEntityOrphanMode(ped, 0) end
                if exists(veh) then SetEntityOrphanMode(veh, 0) end
            end
        end)
    elseif how == 'tow' then
        deletePed(stop.ped)
        clearBag(stop.veh)
        if exists(stop.veh) then deleteLater({ stop.veh }, Config.CleanupSeconds.Tow, 60.0) end
    elseif how == 'body' then
        clearBag(stop.ped); clearBag(stop.veh)
        deleteLater({ stop.ped, stop.veh }, Config.CleanupSeconds.Body, 80.0)
    else
        deletePed(stop.ped)
        removeVehicle(stop.veh)
    end
end

local function notifyAll(stop, msg, typ)
    local sent = {}
    sent[stop.officer] = true
    notify(stop.officer, msg, typ)
    for src in pairs(stop.participants) do
        if not sent[src] then sent[src] = true; notify(src, msg, typ) end
    end
end

---------------------------------------------------------------------------
-- Starting a stop
---------------------------------------------------------------------------
local function activeStopFor(src)
    for _, stop in pairs(Stops) do
        if stop.officer == src then return stop end
    end
end

local function stopCount()
    local n = 0
    for _ in pairs(Stops) do n = n + 1 end
    return n
end

-- True if another script already "owns" this NPC (fp_aicrime etc.)
local function claimedByOtherScript(e)
    local st = Entity(e).state
    if st.fpAi or st.fpAiVeh or st.fpAiLoot or st.fpStop then return true end
    local ok, pop = pcall(GetEntityPopulationType, e)
    if ok and pop == 7 then return true end -- 7 = mission entity (made by a script)
    return false
end

local function startPursuit(stop)
    stop.pursuit = { since = os.time(), lostSince = nil, stoppedSince = nil }
    sendDispatch('Pursuit', stop, ('Fled a traffic stop. Driver: %s'):format(stop.identity.name))
end

-- Apply an outcome (used at the start and for mid-stop escalation)
local function applyOutcome(stop, outcome)
    if outcome == 'flee' then
        -- FiveM Project: fleeing is a recorded arrest cause (silent; the chase message covers it)
        addCause(stop, 'flee', 'Fled a traffic stop', true)
        setBehaviour(stop, 'flee')
        startPursuit(stop)
        notifyAll(stop, 'The driver is running! Pursuit started, units have been alerted.', 'error')
    elseif outcome == 'footbail' then
        addCause(stop, 'flee', 'Fled on foot', true)
        stop.foot = { since = os.time(), lostSince = nil, closeSince = nil }
        setBehaviour(stop, 'footbail')
        sendDispatch('FootChase', stop, 'Driver bailed out of the car and is running')
        notifyAll(stop, 'The driver bailed out and is running on foot!', 'error')
    elseif outcome == 'hostile' then
        addCause(stop, 'hostile', 'Armed resistance', true)
        local w = Config.HostileWeapons
        stop.foot = { since = os.time(), lostSince = nil }
        setBehaviour(stop, 'hostile', { weapon = w[math.random(#w)], accuracy = Config.HostileAccuracy })
        sendDispatch('Hostile', stop, 'Driver drew a weapon on an officer')
        notifyAll(stop, 'The driver is getting out with a weapon. Take cover!', 'error')
    else
        setBehaviour(stop, 'comply')
        notify(stop.officer, 'The driver is pulling over.', 'success')
    end
end

lib.callback.register('fp_trafficstop:server:start', function(src, vehNet, info)
    info = type(info) == 'table' and info or {}
    if not isOnDutyCop(src) then return false, 'Only on-duty police can do traffic stops.' end
    if activeStopFor(src) then return false, 'You already have a stop going. Finish it or use /endstop.' end
    local now = os.time()
    if lastStart[src] and now - lastStart[src] < Config.Start.CooldownSeconds then
        return false, ('Wait %ds before starting another stop.'):format(Config.Start.CooldownSeconds - (now - lastStart[src]))
    end
    if stopCount() >= Config.Start.MaxActiveStops then return false, 'Too many stops on the server right now.' end

    local veh = tonumber(vehNet) and NetworkGetEntityFromNetworkId(vehNet) or 0
    if not exists(veh) or GetEntityType(veh) ~= 2 then return false, 'That car is gone.' end
    local ped = GetPedInVehicleSeat(veh, -1)
    if not exists(ped) or IsPedAPlayer(ped) then return false, 'That car has no NPC driver.' end
    if playerInVehicle(veh) then return false, 'A player is in that car.' end
    if claimedByOtherScript(veh) or claimedByOtherScript(ped) then
        return false, 'That car is part of another call. Deal with it there.'
    end

    local cped = GetPlayerPed(src)
    local range = info.onFoot and (Config.Start.OnFootDistance + 4.0) or (Config.Start.MaxDistance + 10.0)
    if not exists(cped) or dist(GetEntityCoords(cped), GetEntityCoords(veh)) > range then
        return false, 'You are too far away.'
    end
    if not info.onFoot and Config.Start.RequireLights and IsVehicleSirenOn then
        local cveh = GetVehiclePedIsIn(cped, false)
        local ok, on = pcall(IsVehicleSirenOn, cveh)
        if ok and on == false then return false, 'Turn your emergency lights on first.' end
    end

    nextId = nextId + 1
    local plate = (GetVehicleNumberPlateText(veh) or ''):gsub('^%s+', ''):gsub('%s+$', '')
    local stop = {
        id = nextId,
        officer = src,
        veh = veh, ped = ped,
        vehNet = NetworkGetNetworkIdFromEntity(veh),
        pedNet = NetworkGetNetworkIdFromEntity(ped),
        identity = MakeIdentity(),
        plate = plate ~= '' and plate or 'UNKNOWN',
        model = cleanText(info.model, 30) or 'Unknown vehicle',
        street = cleanText(info.street, 60),
        color = cleanText(info.color, 20),
        startedAt = now,
        participants = { [src] = true },
        finds = 0,
        bag = {},
    }
    stop.bag = { id = stop.id, officer = src, veh = stop.vehNet, ped = stop.pedNet, follow = false }

    -- keep the game from despawning them while the stop runs
    if SetEntityOrphanMode then
        SetEntityOrphanMode(veh, 2)
        SetEntityOrphanMode(ped, 2)
    end

    Stops[stop.id] = stop
    lastStart[src] = now
    publishList()

    -- FiveM Project: clocked speed from the server, the officer's client, and a recent radar peak
    local serverMph = 0
    local okSpeed, spd = pcall(GetEntitySpeed, veh)
    if okSpeed and type(spd) == 'number' then
        serverMph = math.floor(spd * 2.236936 + 0.5)
    end
    local clientMph = tonumber(info.speedMph) or 0
    local radarMph = tonumber(info.radarMph) or 0
    if clientMph < 0 or clientMph > 200 then clientMph = 0 end
    if radarMph < 0 or radarMph > 200 then radarMph = 0 end
    if serverMph < 0 or serverMph > 200 then serverMph = 0 end
    recordClockedSpeed(stop, math.max(serverMph, clientMph, radarMph))

    -- roll what the driver does
    local weights = {}
    for k, w in pairs(Config.Outcomes) do weights[k] = w end
    if IsGuilty(stop.identity) then weights.flee = (weights.flee or 0) + (Config.GuiltyFleeBonus or 0) end
    applyOutcome(stop, weightedPick(weights) or 'comply')
    return true, stop.id
end)

---------------------------------------------------------------------------
-- Officer actions (third-eye options). Everything is re-checked here.
---------------------------------------------------------------------------
local Allowed = {
    id     = { stopped = true, outside = true, surrender = true, arrested = true },
    plate  = { stopped = true, outside = true, surrender = true, arrested = true },
    out    = { stopped = true },
    cite   = { stopped = true, outside = true },
    search = { stopped = true, outside = true, surrender = true, arrested = true },
    release = { stopped = true, outside = true },
    cuff   = { stopped = true, outside = true, surrender = true },
    follow = { arrested = true },
    seat   = { arrested = true },
    canarrest = { stopped = true, outside = true, surrender = true, arrested = true },
}

local function licenseText(id)
    if id.license == 'Valid' then return 'Valid' end
    if id.license == 'None' then return 'NO LICENCE ON FILE' end
    return 'SUSPENDED'
end

local Actions = {}

-- FiveM Project: return true, data so the client can show the ID / plate dialog
function Actions.id(src, stop)
    stop.idChecked = true
    local id = stop.identity
    -- FiveM Project: a warrant or bad licence only counts once the officer has seen the ID
    if id.warrant then
        addCause(stop, 'warrant', 'Active warrant: ' .. id.warrant)
    end
    if id.license == 'None' then
        addCause(stop, 'license', 'No licence on file')
    elseif id.license == 'Suspended' then
        addCause(stop, 'license', 'Suspended licence')
    end
    return true, {
        name = id.name, dob = id.dob, license = licenseText(id),
        warrant = id.warrant or false,
    }
end

function Actions.plate(src, stop)
    local id = stop.identity
    -- FiveM Project: a stolen car only counts once the officer has run the plate
    if id.stolen then
        addCause(stop, 'stolen', 'Stolen vehicle')
    end
    return true, {
        plate = stop.plate, model = stop.model, owner = id.owner,
        registration = id.registration, stolen = id.stolen,
    }
end

function Actions.out(src, stop)
    setBehaviour(stop, 'outside')
    return true
end

function Actions.cite(src, stop, extra)
    if stop.cited then return false, 'You already wrote this driver a ticket.' end
    local now = os.time()
    if lastCitation[src] and now - lastCitation[src] < Config.Stop.CitationCooldown then
        return false, ('Wait %ds before writing another ticket.'):format(Config.Stop.CitationCooldown - (now - lastCitation[src]))
    end
    lastCitation[src] = now
    stop.cited = true
    pushState(stop, { cited = true })
    local r = Config.Rewards.Citation
    local reason = type(extra) == 'table' and cleanText(extra.reason, 40) or 'Traffic violation'
    pay(src, math.random(r.min, r.max), 'citation')
    return true, reason
end

function Actions.search(src, stop)
    if stop.searched then return false, 'This car was already searched.' end
    local cped = GetPlayerPed(src)
    if not exists(stop.veh) or dist(GetEntityCoords(cped), GetEntityCoords(stop.veh)) > Config.Stop.ActionDistance then
        return false, 'Get closer to the car.'
    end
    stop.searched = true
    pushState(stop, { searched = true })

    local found = {}
    local cfg = Config.Search
    for _, find in ipairs(cfg.Finds) do
        local def = exports.ox_inventory:Items(find.item)
        if def and chance(find.chance) then
            local count = math.random(find.min or 1, find.max or 1)
            local label = find.label or def.label or find.item
            local text = ('%s x%d'):format(label, count)
            local given
            if cfg.AsEvidenceBag and exports.ox_inventory:Items(cfg.EvidenceItem) then
                local meta = {
                    label = 'Evidence: ' .. label,
                    type = 'Contraband',
                    description = ('%s. Seized in a traffic stop. Plate %s, driver %s.'):format(text, stop.plate, stop.identity.name),
                    evidence = find.item, count = count, plate = stop.plate,
                }
                given = exports.ox_inventory:AddItem(src, cfg.EvidenceItem, 1, meta)
            else
                given = exports.ox_inventory:AddItem(src, find.item, count)
            end
            if not given then text = text .. ' (no room, left in the car)' end
            found[#found + 1] = text
        end
    end
    stop.finds = #found
    if #found > 0 then
        addCause(stop, 'contraband', 'Contraband found in search')
        pay(src, Config.Rewards.ContrabandPerFind * #found, 'contraband seized')
    end
    return true, found
end

function Actions.release(src, stop)
    endStop(stop, 'release')
    return true
end

function Actions.canarrest(src, stop)
    return arrestAllowed(stop)
end

function Actions.cuff(src, stop)
    local allowed, err = arrestAllowed(stop)
    if not allowed then return false, err end
    setBehaviour(stop, 'arrested', { follow = false })
    stop.arrestedBy = src
    return true, causeText(stop)
end

function Actions.follow(src, stop)
    local on = stop.bag.follow ~= src
    pushState(stop, { follow = on and src or false })
    return true, on
end

function Actions.seat(src, stop, extra)
    local allowed, err = arrestAllowed(stop)
    if not allowed then return false, err end
    if type(extra) ~= 'table' then return false, 'No car.' end
    local cveh = tonumber(extra.veh) and NetworkGetEntityFromNetworkId(extra.veh) or 0
    local seat = tonumber(extra.seat)
    if not exists(cveh) or cveh == stop.veh or GetEntityType(cveh) ~= 2 then return false, 'No police car nearby.' end
    if seat ~= 1 and seat ~= 2 then return false, 'No free back seat.' end
    if dist(GetEntityCoords(cveh), GetEntityCoords(stop.ped)) > 15.0 then
        return false, 'Bring your car closer (within 15 m).'
    end
    stop.arrestedBy = src
    setBehaviour(stop, 'seat', { follow = false, seatVeh = NetworkGetNetworkIdFromEntity(cveh), seat = seat })
    return true
end

lib.callback.register('fp_trafficstop:server:action', function(src, stopId, action, extra)
    local stop = Stops[tonumber(stopId) or -1]
    if not stop then return false, 'This stop is over.' end
    if not isOnDutyCop(src) then return false, 'You are not on duty.' end
    local fn = Actions[action]
    if not fn or not (Allowed[action] and Allowed[action][stop.state]) then
        return false, 'You can\'t do that right now.'
    end
    if not officerNear(src, stop, Config.Stop.ActionDistance) then return false, 'Get closer.' end
    stop.participants[src] = true
    return fn(src, stop, extra)
end)

---------------------------------------------------------------------------
-- Reports from the client that owns the NPC (client/ai.lua)
---------------------------------------------------------------------------
local function transport(stop)
    if stop.transported then return end
    stop.transported = true
    local src = stop.arrestedBy or stop.officer
    local allowed, causes = arrestAllowed(stop)
    if not allowed then
        -- FiveM Project: still clean up the seated NPC so they are not left in the cruiser unpaid
        notify(src, 'No recorded illegal cause, so this booking pays nothing.', 'error')
        SetTimeout(2500, function() endStop(stop, 'tow') end)
        return
    end
    local amount = Config.Rewards.Arrest
    local c = stop.causes
    if c and (c.warrant or c.stolen or c.license or c.contraband or c.hostile) then
        amount = amount + Config.Rewards.ArrestBonus
    end
    if causes then
        notify(src, ('%s is on the way to booking. Cause: %s'):format(stop.identity.name, causes), 'success')
    else
        notify(src, ('%s is on the way to booking.'):format(stop.identity.name), 'success')
    end
    pay(src, amount, 'arrest')
    SetTimeout(2500, function() endStop(stop, 'tow') end)
end

-- Suspect gives up: pays any chase reward that was waiting
local function surrender(stop, why)
    if stop.pendingReward then
        payGroup(stop.participants, stop.pendingReward.amount, stop.pendingReward.reason)
        stop.pendingReward = nil
    end
    stop.pursuit, stop.foot = nil, nil
    hideChaseBlip(stop)
    setBehaviour(stop, 'surrender', { weapon = false })
    notifyAll(stop, why or 'The suspect gave up. Cuff them (third eye).', 'success')
end

RegisterNetEvent('fp_trafficstop:server:report', function(stopId, what)
    local src = source
    local stop = Stops[tonumber(stopId) or -1]
    if not stop or not exists(stop.ped) then return end
    if NetworkGetEntityOwner(stop.ped) ~= src then return end -- only the NPC's owner may report

    if what == 'pulled' and stop.state == 'comply' then
        setBehaviour(stop, 'stopped')
        notify(stop.officer, 'The driver has stopped. Walk up and use your third eye on the car.', 'inform')
    elseif what == 'stunned' and (stop.state == 'footbail' or stop.state == 'hostile' or stop.state == 'flee') then
        stop.pendingReward = stop.pendingReward or {
            amount = stop.state == 'hostile' and Config.Rewards.HostileDown or Config.Rewards.FootChaseCaught,
            reason = stop.state == 'hostile' and 'armed suspect subdued' or 'foot chase',
        }
        surrender(stop, 'Suspect subdued. Cuff them (third eye).')
    elseif what == 'giveup' and (stop.state == 'footbail' or (stop.state == 'flee' and GetVehiclePedIsIn(stop.ped, false) == 0)) then
        -- FiveM Project: officer aimed at the runner long enough, or they
        -- covered FootGiveUpDistance on foot
        stop.pendingReward = stop.pendingReward or { amount = Config.Rewards.FootChaseCaught, reason = 'foot chase' }
        surrender(stop, 'The suspect is giving up! Cuff them (third eye).')
    elseif what == 'seated' and stop.state == 'seat' then
        transport(stop)
    elseif what == 'dead' then
        stop.deadReported = true
    end
end)

---------------------------------------------------------------------------
-- The watcher: runs every second for every stop
---------------------------------------------------------------------------
local function updateParticipants(stop, coords, cops)
    for _, src in ipairs(cops) do
        local p = GetPlayerPed(src)
        if exists(p) and dist(GetEntityCoords(p), coords) <= Config.Pursuit.ParticipantDistance then
            stop.participants[src] = true
        end
    end
end

-- true when the suspect got away (nobody near for long enough)
local function checkLost(stop, track, coords, cops, range)
    local _, d = nearestCop(coords, cops)
    local now = os.time()
    if d > range then
        track.lostSince = track.lostSince or now
        if now - track.lostSince >= Config.Pursuit.LostSeconds then return true end
    else
        track.lostSince = nil
    end
    return now - track.since >= Config.Pursuit.MaxMinutes * 60
end

local function sendChaseBlip(stop, coords, cops)
    if not Config.Pursuit.Blip then return end
    stop.blipShown = true
    local label = ('Pursuit: %s [%s]'):format(stop.model, stop.plate)
    for _, src in ipairs(cops) do
        TriggerClientEvent('fp_trafficstop:client:chaseBlip', src, stop.id, coords, label)
    end
end

local function isDead(ped)
    -- FiveM Project: a taser must not count as a kill (client also restores health)
    if GetEntityHealth(ped) > 0 then return false end
    local ok, cause = pcall(GetPedCauseOfDeath, ped)
    if ok and (cause == GetHashKey('WEAPON_STUNGUN') or cause == GetHashKey('WEAPON_STUNGUN_MP')) then
        return false
    end
    local stunned
    ok, stunned = pcall(IsPedBeingStunned, ped, 0)
    if ok and stunned then return false end
    return true
end

-- FiveM Project: path distance a runner has covered on foot since they
-- started fleeing (not distance from the officer). Returns true if they
-- reached FootGiveUpDistance and have already been put into surrender.
local function addFootTravel(stop, coords, inVehicle)
    local limit = Config.FootGiveUpDistance or 200.0
    if not limit or limit <= 0 then return false end
    if inVehicle then
        if stop.footTravel then stop.footTravel.last = nil end
        return false
    end
    local ft = stop.footTravel
    if not ft then
        stop.footTravel = { last = coords, dist = 0.0 }
        return false
    end
    if ft.last then
        local step = dist(coords, ft.last)
        -- ignore teleports; a ped can't cover this much in one 1s tick
        if step > 0.05 and step < 25.0 then
            ft.dist = (ft.dist or 0.0) + step
        end
    end
    ft.last = coords
    if (ft.dist or 0.0) >= limit then
        stop.pendingReward = stop.pendingReward or { amount = Config.Rewards.FootChaseCaught, reason = 'foot chase' }
        surrender(stop, 'The suspect is giving up! Cuff them (third eye).')
        return true
    end
    return false
end

local function tickStop(stop, cops, now)
    -- driver despawned or was deleted by something else
    if not exists(stop.ped) then
        notifyAll(stop, 'The driver is gone. Stop ended.', 'inform')
        return endStop(stop, 'delete')
    end

    -- dead driver
    if stop.deadReported or isDead(stop.ped) then
        if stop.state == 'hostile' then
            local near = {}
            local c = GetEntityCoords(stop.ped)
            for _, src in ipairs(cops) do
                local p = GetPlayerPed(src)
                if exists(p) and dist(GetEntityCoords(p), c) <= Config.Pursuit.ParticipantDistance then near[src] = true end
            end
            payGroup(near, Config.Rewards.HostileDown, 'armed suspect down')
        else
            notifyAll(stop, 'The suspect died. No reward for this stop.', 'warning')
        end
        return endStop(stop, 'body')
    end

    local pedCoords = GetEntityCoords(stop.ped)
    local s = stop.state

    -- lead officer gone off duty: hand the stop to someone close, or end it
    if not isOnDutyCop(stop.officer) then
        local nextCop, d = nearestCop(pedCoords, cops)
        if nextCop and d < 300.0 then
            stop.officer = nextCop
            stop.participants[nextCop] = true
            pushState(stop, { officer = nextCop })
            notify(nextCop, 'You are now the lead officer on this traffic stop.', 'inform')
        elseif s == 'comply' or s == 'stopped' or s == 'outside' then
            return endStop(stop, 'release')
        else
            return endStop(stop, 'delete')
        end
    end

    if s == 'comply' then
        -- the owner normally reports 'pulled'; don't wait forever
        if now - stop.stateSince >= 20 then setBehaviour(stop, 'stopped') end

    elseif s == 'stopped' or s == 'outside' then
        -- walked up to the car: maybe they change their mind
        if not stop.escRolled then
            for _, src in ipairs(cops) do
                local p = GetPlayerPed(src)
                if exists(p) and GetVehiclePedIsIn(p, false) == 0
                    and dist(GetEntityCoords(p), pedCoords) <= Config.Escalation.ApproachDistance then
                    stop.escRolled = true
                    if chance(Config.Escalation.Chance) then
                        local outcome = weightedPick(Config.Escalation.Outcomes) or 'flee'
                        local inCar = exists(stop.veh) and GetVehiclePedIsIn(stop.ped, false) == stop.veh
                        if outcome == 'flee' and not inCar then outcome = 'footbail' end
                        stop.participants[src] = true
                        return applyOutcome(stop, outcome)
                    end
                    break
                end
            end
        end
        -- left alone too long
        local _, d = nearestCop(pedCoords, cops)
        if d > Config.Stop.WalkAwayDistance then
            stop.awaySince = stop.awaySince or now
            if now - stop.awaySince >= 30 then
                notify(stop.officer, 'You left the traffic stop, so the driver drove off.', 'inform')
                return endStop(stop, 'release')
            end
        else
            stop.awaySince = nil
        end
        if now - stop.startedAt >= Config.Stop.MaxMinutes * 60 then
            notify(stop.officer, 'The traffic stop timed out and the driver left.', 'inform')
            return endStop(stop, 'release')
        end

    elseif s == 'flee' then
        local p = stop.pursuit
        if not exists(stop.veh) then return endStop(stop, 'delete') end
        local vc = GetEntityCoords(stop.veh)
        updateParticipants(stop, vc, cops)
        if now % 2 == 0 then sendChaseBlip(stop, vc, cops) end

        -- FiveM Project: if they already jumped out, start counting foot
        -- distance immediately (even during the 3s before footbail)
        local stillInCar = GetVehiclePedIsIn(stop.ped, false) == stop.veh
        if not stillInCar then
            if addFootTravel(stop, pedCoords, false) then return end
        end

        -- jumped out of the car on their own (crash, stuck): foot chase
        if now - p.since > 3 and not stillInCar then
            stop.pursuit = nil
            stop.pendingReward = { amount = Config.Rewards.PursuitCaught, reason = 'pursuit' }
            stop.foot = { since = now }
            setBehaviour(stop, 'footbail')
            notifyAll(stop, 'The suspect ditched the car and is running on foot!', 'error')
            return
        end

        if checkLost(stop, p, vc, cops, Config.Pursuit.LostDistance) then
            notifyAll(stop, 'The suspect got away. Pursuit called off.', 'inform')
            return endStop(stop, 'delete')
        end

        -- car stopped next to an officer, or the engine is wrecked = caught
        local v = GetEntityVelocity(stop.veh)
        local speed = #vec3(v.x, v.y, v.z)
        local _, d = nearestCop(vc, cops)
        local wrecked = GetVehicleEngineHealth(stop.veh) <= Config.Pursuit.DisabledEngineHealth
        if wrecked or (speed < Config.Pursuit.StoppedSpeed and d <= Config.Pursuit.StoppedOfficerDistance) then
            p.stoppedSince = p.stoppedSince or now
            if wrecked or now - p.stoppedSince >= Config.Pursuit.StoppedSeconds then
                stop.pendingReward = { amount = Config.Rewards.PursuitCaught, reason = 'pursuit' }
                if chance(Config.Pursuit.GiveUpSurrenderChance) then
                    return surrender(stop, 'The suspect is giving up! Cuff them (third eye).')
                end
                stop.pursuit = nil
                stop.foot = { since = now }
                setBehaviour(stop, 'footbail')
                notifyAll(stop, 'The car is stopped but the suspect is running on foot!', 'error')
                return
            end
        else
            p.stoppedSince = nil
        end

    elseif s == 'footbail' or s == 'hostile' then
        local f = stop.foot or { since = now }
        stop.foot = f
        updateParticipants(stop, pedCoords, cops)
        if now % 2 == 0 then sendChaseBlip(stop, pedCoords, cops) end
        if checkLost(stop, f, pedCoords, cops, Config.Pursuit.LostDistance * 0.5) then
            notifyAll(stop, 'The suspect got away on foot.', 'inform')
            return endStop(stop, 'delete')
        end
        if s == 'footbail' then
            -- FiveM Project: give up after covering FootGiveUpDistance on foot
            if addFootTravel(stop, pedCoords, GetVehiclePedIsIn(stop.ped, false) ~= 0) then
                return
            end
            -- an officer stays right on top of them = tackled / gives up
            local _, d = nearestCop(pedCoords, cops)
            if d <= Config.Pursuit.TackleDistance then
                f.closeSince = f.closeSince or now
                if now - f.closeSince >= Config.Pursuit.TackleSeconds then
                    stop.pendingReward = stop.pendingReward or { amount = Config.Rewards.FootChaseCaught, reason = 'foot chase' }
                    return surrender(stop, 'You caught the suspect! Cuff them (third eye).')
                end
            else
                f.closeSince = nil
            end
        end

    elseif s == 'surrender' or s == 'arrested' then
        local _, d = nearestCop(pedCoords, cops)
        if d > 200.0 then
            stop.awaySince = stop.awaySince or now
            if now - stop.awaySince >= 60 then
                notify(stop.officer, 'Your suspect was left behind and picked up by county units.', 'inform')
                return endStop(stop, 'delete')
            end
        else
            stop.awaySince = nil
        end
        if now - stop.stateSince >= 15 * 60 then return endStop(stop, 'delete') end

    elseif s == 'seat' then
        -- the owner normally reports 'seated'; book them anyway after 15 s
        if now - stop.stateSince >= 15 then transport(stop) end
    end
end

local function tickPending(now)
    for i = #pending, 1, -1 do
        local job = pending[i]
        local due = now >= job.deleteAt
        if not due and now >= job.earliest then
            -- early delete once nobody is close enough to see it vanish
            local anyNear = false
            for _, e in ipairs(job.entities) do
                if exists(e) then
                    for _, id in ipairs(GetPlayers()) do
                        local p = GetPlayerPed(id)
                        if exists(p) and dist(GetEntityCoords(p), GetEntityCoords(e)) < job.alone then
                            anyNear = true; break
                        end
                    end
                end
                if anyNear then break end
            end
            due = not anyNear
        end
        if due then
            -- FiveM Project: never delete a car a player is standing at or
            -- searching. Doing that leaves them stuck and they have to relog.
            local leftover = {}
            for _, e in ipairs(job.entities) do
                if exists(e) then
                    if GetEntityType(e) == 2 then
                        if deleteVehicle(e) == false then leftover[#leftover + 1] = e end
                    elseif playerCloseTo(e, 8.0) then
                        leftover[#leftover + 1] = e
                    else
                        deletePed(e)
                    end
                end
            end
            if #leftover > 0 then
                job.entities = leftover
                job.deleteAt = now + 15
            else
                table.remove(pending, i)
            end
        end
    end
end

CreateThread(function()
    math.randomseed(os.time())
    GlobalState.fpTrafficStops = {}
    while true do
        Wait(TICK_MS)
        local now = os.time()
        if next(Stops) then
            local cops = getOnDutyCops()
            for _, stop in pairs(Stops) do
                local ok, err = pcall(tickStop, stop, cops, now)
                if not ok then
                    print(('^1[fp_trafficstop] stop %d error: %s^7'):format(stop.id, err))
                    endStop(stop, 'delete')
                end
            end
        end
        if #pending > 0 then tickPending(now) end
    end
end)

---------------------------------------------------------------------------
-- Player leaves / resource stops: never leave anything behind
---------------------------------------------------------------------------
AddEventHandler('playerDropped', function()
    local src = source
    for _, stop in pairs(Stops) do
        stop.participants[src] = nil
        if stop.officer == src then
            -- hand it to a backup officer who is close, otherwise remove it
            local c = exists(stop.ped) and GetEntityCoords(stop.ped)
            local others = {}
            for _, id in ipairs(getOnDutyCops()) do
                if tonumber(id) ~= src then others[#others + 1] = id end
            end
            local nextCop, d = nil, math.huge
            if c then nextCop, d = nearestCop(c, others) end
            if nextCop and d < 300.0 then
                stop.officer = nextCop
                pushState(stop, { officer = nextCop })
                notify(nextCop, 'The lead officer left. You now lead this traffic stop.', 'inform')
            else
                endStop(stop, 'delete')
            end
        end
    end
    lastStart[src], lastCitation[src] = nil, nil
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for _, stop in pairs(Stops) do
        deletePed(stop.ped)
        deleteVehicle(stop.veh)
    end
    for _, job in ipairs(pending) do
        for _, e in ipairs(job.entities) do
            if exists(e) then
                if GetEntityType(e) == 2 then deleteVehicle(e) else deletePed(e) end
            end
        end
    end
    for _, pedNet in pairs(releasing) do
        local e = NetworkGetEntityFromNetworkId(pedNet)
        if exists(e) then clearBag(e) end
    end
    Stops, pending, releasing = {}, {}, {}
    GlobalState.fpTrafficStops = nil
end)

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
lib.addCommand('endstop', { help = 'End the traffic stop you are leading' }, function(source)
    local stop = activeStopFor(source)
    if not stop then return notify(source, 'You are not leading a traffic stop.', 'inform') end
    if stop.state == 'comply' or stop.state == 'stopped' or stop.state == 'outside' then
        endStop(stop, 'release')
        notify(source, 'Stop ended. The driver drives off.', 'inform')
    else
        endStop(stop, 'delete')
        notify(source, 'Stop called off.', 'inform')
    end
end)

lib.addCommand('tsclear', { help = 'Admin: remove every traffic stop car and driver', restricted = 'group.admin' }, function(source)
    local n = 0
    for _, stop in pairs(Stops) do
        endStop(stop, 'delete')
        n = n + 1
    end
    if source > 0 then notify(source, ('Cleared %d traffic stop(s).'):format(n), 'success') end
end)

---------------------------------------------------------------------------
-- FiveM Project: hook for server/dui.lua (drunk / nervous checks)
---------------------------------------------------------------------------
-- Added at the very end so no existing function is touched. server/dui.lua
-- loads after this file and uses these to find a stop and record a cause.
FPStopAPI = {
    get = function(id) return Stops[id] end,
    addCause = addCause,
    officerNear = officerNear,
    isOnDutyCop = isOnDutyCop,
}