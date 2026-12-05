-- FiveM Project: heist scene lockout (server)
-- Stored by citizenid with an expiry so relogging does not bypass it.
-- No money is taken here. The usual hospital fee still applies on a respawn.

local active = {} -- heistId -> { label, coords, endAt }
local pending = {} -- citizenid -> { [heistId] = true }
local lockouts = {} -- citizenid -> { [heistId] = expires }
local fallbacks = {} -- heistId -> token
local recentlyConverted = {} -- src -> gameTimer, debounce revive hooks
local endHeist

local function isOnDutyLeo(player)
    if not player then return false end
    local job = player.PlayerData.job
    return job and job.type == 'leo' and job.onduty == true
end

local function getCitizenId(player)
    return player and player.PlayerData and player.PlayerData.citizenid or nil
end

local function getHeist(heistId)
    for i = 1, #Config.Heists do
        local heist = Config.Heists[i]
        if heist.id == heistId then
            return heist
        end
    end
end

local function heistsByGroup(group)
    local list = {}
    for i = 1, #Config.Heists do
        local heist = Config.Heists[i]
        if heist.group == group then
            list[#list + 1] = heist
        end
    end
    return list
end

local function findHeistByBankId(bankId)
    for i = 1, #Config.Heists do
        local heist = Config.Heists[i]
        if heist.bankId == bankId then
            return heist
        end
    end
end

local function serializeCoords(coords)
    local out = {}
    for i = 1, #coords do
        local c = coords[i]
        out[i] = { x = c.x, y = c.y, z = c.z }
    end
    return out
end

local function nearestDist(coords, pos)
    local best
    for i = 1, #coords do
        local c = coords[i]
        local dist = #(pos - vec3(c.x, c.y, c.z))
        if not best or dist < best then
            best = dist
        end
    end
    return best
end

local function notifyPlayer(src, text, kind)
    exports.qbx_core:Notify(src, text, kind or 'inform')
end

local function pushLockoutToPlayer(src, heist, expires)
    TriggerClientEvent('fp_copheist:client:lockout', src, {
        heistId = heist.id,
        label = heist.label,
        coords = serializeCoords(heist.coords),
        radius = Config.Radius,
        expires = expires,
    })
end

local function clearLockoutOnPlayer(src, heistId)
    TriggerClientEvent('fp_copheist:client:clearLockout', src, heistId)
end

local function eachOnlineByCitizen(citizenid, fn)
    local players = exports.qbx_core:GetQBPlayers()
    for _, player in pairs(players) do
        if getCitizenId(player) == citizenid then
            fn(player.PlayerData.source, player)
        end
    end
end

local function cancelFallback(heistId)
    fallbacks[heistId] = (fallbacks[heistId] or 0) + 1
end

local function scheduleFallback(heistId, minutes)
    cancelFallback(heistId)
    local token = fallbacks[heistId]
    SetTimeout(math.floor((minutes or Config.MaxActiveMinutes) * 60000), function()
        if fallbacks[heistId] ~= token then return end
        if active[heistId] then
            endHeist(heistId)
        end
    end)
end

local function startHeist(heist, fallbackMinutes)
    if not heist then return end
    active[heist.id] = {
        label = heist.label,
        coords = heist.coords,
        startedAt = os.time(),
    }
    scheduleFallback(heist.id, fallbackMinutes or Config.MaxActiveMinutes)
end

local function endLockoutsForHeist(heistId)
    local heist = getHeist(heistId)
    local label = heist and heist.label or 'the heist'

    for citizenid, flags in pairs(pending) do
        if flags[heistId] then
            flags[heistId] = nil
            if not next(flags) then
                pending[citizenid] = nil
            end
        end
    end

    for citizenid, list in pairs(lockouts) do
        if list[heistId] then
            list[heistId] = nil
            eachOnlineByCitizen(citizenid, function(src)
                clearLockoutOnPlayer(src, heistId)
                notifyPlayer(src, ('The %s heist has ended. You can return to the scene.'):format(label), 'success')
            end)
            if not next(list) then
                lockouts[citizenid] = nil
            end
        end
    end
end

endHeist = function(heistId)
    if not active[heistId] then
        endLockoutsForHeist(heistId)
        return
    end
    cancelFallback(heistId)
    active[heistId] = nil
    endLockoutsForHeist(heistId)
end

local function endHeistsByGroup(group)
    local list = heistsByGroup(group)
    for i = 1, #list do
        endHeist(list[i].id)
    end
end

local function findActiveHeistAt(pos)
    local radius = Config.Radius
    local best, bestDist
    for heistId, state in pairs(active) do
        local dist = nearestDist(state.coords, pos)
        if dist and dist <= radius then
            if not bestDist or dist < bestDist then
                best, bestDist = heistId, dist
            end
        end
    end
    return best and getHeist(best) or nil
end

local function markPending(src)
    local player = exports.qbx_core:GetPlayer(src)
    if not isOnDutyLeo(player) then return end
    local citizenid = getCitizenId(player)
    if not citizenid then return end

    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return end
    local pos = GetEntityCoords(ped)
    local heist = findActiveHeistAt(pos)
    if not heist then return end

    pending[citizenid] = pending[citizenid] or {}
    pending[citizenid][heist.id] = true
end

local function startLockoutsForPlayer(src)
    local player = exports.qbx_core:GetPlayer(src)
    if not player then return end
    local citizenid = getCitizenId(player)
    if not citizenid then return end

    local flags = pending[citizenid]
    if not flags then return end
    pending[citizenid] = nil

    local now = os.time()
    local expires = now + Config.LockoutSeconds
    lockouts[citizenid] = lockouts[citizenid] or {}

    local started = 0
    for heistId in pairs(flags) do
        if active[heistId] then
            local heist = getHeist(heistId)
            if heist then
                lockouts[citizenid][heistId] = expires
                pushLockoutToPlayer(src, heist, expires)
                notifyPlayer(src, ('You cannot return to %s for 3 minutes. The lockout ends early if the heist ends.'):format(heist.label), 'error')
                started = started + 1
            end
        end
    end

    if started == 0 and not next(lockouts[citizenid]) then
        lockouts[citizenid] = nil
    end
end

local function syncPlayer(src)
    local player = exports.qbx_core:GetPlayer(src)
    if not player then return end
    local citizenid = getCitizenId(player)
    if not citizenid then return end
    local list = lockouts[citizenid]
    if not list then return end
    local now = os.time()
    for heistId, expires in pairs(list) do
        if expires <= now or not active[heistId] then
            list[heistId] = nil
            clearLockoutOnPlayer(src, heistId)
        else
            local heist = getHeist(heistId)
            if heist then
                pushLockoutToPlayer(src, heist, expires)
            end
        end
    end
    if not next(list) then
        lockouts[citizenid] = nil
    end
end

-- Bank alarm: qbx_bankrobbery:server:callCops(alertType, bankId)
AddEventHandler('qbx_bankrobbery:server:callCops', function(alertType, bankId)
    local heist
    if alertType == 'small' or type(bankId) == 'number' then
        heist = findHeistByBankId(bankId)
    else
        heist = findHeistByBankId(alertType) or findHeistByBankId(bankId)
    end
    if heist then
        startHeist(heist, Config.AlarmOnlyMinutes)
    end
end)

-- Vault opened: qbx_bankrobbery:server:setBankState(bankId)
AddEventHandler('qbx_bankrobbery:server:setBankState', function(bankId)
    local heist = findHeistByBankId(bankId)
    if heist then
        startHeist(heist, Config.MaxActiveMinutes)
    end
end)

-- Official start/end, including jewelry (qbx_jewelery uses 'jewellery').
AddEventHandler('qb-scoreboard:server:SetActivityBusy', function(name, state)
    if name == 'jewellery' or name == 'jewelry' then
        local heist = getHeist('jewelry')
        if not heist then return end
        if state then
            startHeist(heist, Config.MaxActiveMinutes)
        else
            endHeist('jewelry')
        end
        return
    end
    if not state then
        if name == 'bankrobbery' then
            endHeistsByGroup('fleeca')
        elseif name == 'paleto' then
            endHeist('paleto')
        elseif name == 'pacific' then
            endHeist('pacific')
        end
    end
end)

RegisterNetEvent('qbx_medical:server:onPlayerLaststand', function()
    markPending(source)
end)

RegisterNetEvent('qbx_medical:server:playerDied', function()
    markPending(source)
end)

local function onRevivedOrRespawned(src)
    if type(src) ~= 'number' or src <= 0 then return end
    local now = GetGameTimer()
    if recentlyConverted[src] and (now - recentlyConverted[src]) < 2000 then
        return
    end
    recentlyConverted[src] = now
    startLockoutsForPlayer(src)
end

AddEventHandler('qbx_medical:server:playerRespawned', function(src)
    onRevivedOrRespawned(src or source)
end)

AddStateBagChangeHandler('qbx_medical:deathState', nil, function(bagName, _, value)
    if value ~= 1 then return end -- ALIVE
    local playerId = GetPlayerFromStateBagName(bagName)
    if not playerId or playerId <= 0 then return end
    onRevivedOrRespawned(playerId)
end)

RegisterNetEvent('QBCore:Server:OnPlayerLoaded', function()
    local src = source
    SetTimeout(1000, function()
        syncPlayer(src)
    end)
end)

AddEventHandler('playerDropped', function()
    recentlyConverted[source] = nil
end)

-- Clean expired lockouts occasionally.
CreateThread(function()
    while true do
        Wait(30000)
        local now = os.time()
        for citizenid, list in pairs(lockouts) do
            for heistId, expires in pairs(list) do
                if expires <= now then
                    list[heistId] = nil
                    eachOnlineByCitizen(citizenid, function(src)
                        clearLockoutOnPlayer(src, heistId)
                    end)
                end
            end
            if not next(list) then
                lockouts[citizenid] = nil
            end
        end
    end
end)

print('^2[fp_copheist]^7 on-duty cop heist scene lockout ready (3 min, 100 m, no money penalty)')
