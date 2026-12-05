-- FiveM Project: fp_aicops client
-- AI OFF: wanted level 0, max wanted 0, police dispatch off (same as before).
-- AI ON:  police dispatch on, but max wanted stays 0 until the server gives
--         stars for a reported crime, so bumping a car or a stray punch
--         doesn't make you wanted. Once wanted, normal GTA rules apply
--         (shooting cops raises it) until you lose them or go down.
--
-- FiveM Project: pause wanted + dispatch the instant a player is downed or
-- dead. Laststand/dead peds are resurrected (and death makes them invincible),
-- so GTA cops would otherwise keep "responding to the threat" until the
-- netGameEvent pool overflows (NETWORK_RESPONDED_TO_THREAT_EVENT) and the
-- client crashes. Wanted natives are only called when the value actually
-- changes, so we don't spam ALTER_WANTED_LEVEL_EVENT either.

local POLICE_SERVICES = { 1, 2, 4, 6, 7, 12, 13 } -- cars, heli, SWAT cars, riders, vehicle request, SWAT heli, boats
local applied = nil
local granted = false
local grantedAt = 0
local lastServiceSync = 0
local lastMaxWanted = nil
local ignoring = false
local lastPedClear = 0

local function playerData()
    local ok, pd = pcall(function() return exports.qbx_core:GetPlayerData() end)
    return ok and pd or nil
end

local function isOnDutyCop(pd)
    local job = pd and pd.job
    return job ~= nil and job.type == Config.PoliceJobType and job.onduty == true
end

-- Laststand/dead peds are often resurrected, so IsEntityDead is false.
-- Trust qbx_medical first (set the instant they go down), then metadata.
local function isDown(pd)
    local ok, dead = pcall(function() return exports.qbx_medical:IsDead() end)
    if ok and dead then return true end
    local ok2, laststand = pcall(function() return exports.qbx_medical:IsLaststand() end)
    if ok2 and laststand then return true end

    local ds = LocalPlayer.state['qbx_medical:deathState']
    if ds == 2 or ds == 3 then return true end -- LAST_STAND = 2, DEAD = 3
    if LocalPlayer.state.isDead == true then return true end

    local ped = PlayerPedId()
    if ped ~= 0 and (IsEntityDead(ped) or IsPedFatallyInjured(ped)) then return true end

    local meta = pd and pd.metadata
    return meta ~= nil and (meta.isdead == true or meta.inlaststand == true)
end

local function setMaxWanted(level)
    if lastMaxWanted == level then return end
    SetMaxWantedLevel(level)
    lastMaxWanted = level
end

local function setServices(on)
    for _, id in ipairs(POLICE_SERVICES) do EnableDispatchService(id, on) end
    SetDispatchCopsForPlayer(PlayerId(), on)
end

-- Stop peds already in combat with this player so they don't keep emitting
-- NETWORK_RESPONDED_TO_THREAT_EVENT after wanted is cleared.
local function stopPedsAttackingPlayer()
    local now = GetGameTimer()
    if now - lastPedClear < 2000 then return end
    lastPedClear = now
    local playerPed = PlayerPedId()
    if playerPed == 0 then return end
    local pool = GetGamePool('CPed')
    for i = 1, #pool do
        local ped = pool[i]
        if ped ~= playerPed and DoesEntityExist(ped) and not IsPedAPlayer(ped) then
            if IsPedInCombat(ped, playerPed) then
                ClearPedTasksImmediately(ped)
            end
        end
    end
end

local function clearWanted()
    local pid = PlayerId()
    if GetPlayerWantedLevel(pid) > 0 then
        ClearPlayerWantedLevel(pid)
        SetPlayerWantedLevel(pid, 0, false)
        SetPlayerWantedLevelNow(pid, false)
    end
    setMaxWanted(0)
    granted = false
end

local function pauseWhileDown()
    local pid = PlayerId()
    clearWanted()
    if applied ~= false then
        setServices(false)
        applied = false
        lastServiceSync = GetGameTimer()
    end
    if not ignoring then
        SetEveryoneIgnorePlayer(pid, true)
        SetPoliceIgnorePlayer(pid, true)
        SetPlayerCanBeHassledByGangs(pid, false)
        ignoring = true
    end
    stopPedsAttackingPlayer()
end

local function resumeAfterRevive()
    if not ignoring then return end
    local pid = PlayerId()
    SetEveryoneIgnorePlayer(pid, false)
    SetPoliceIgnorePlayer(pid, false)
    SetPlayerCanBeHassledByGangs(pid, true)
    ignoring = false
end

RegisterNetEvent('fp_aicops:client:wanted', function(stars)
    local pd = playerData()
    if GlobalState.fp_aicops_active ~= true or isOnDutyCop(pd) or isDown(pd) then return end
    stars = math.max(1, math.min(5, math.floor(tonumber(stars) or 1)))
    local pid = PlayerId()
    local current = GetPlayerWantedLevel(pid)
    local level = math.max(current, stars)
    setServices(true)
    applied = true
    lastServiceSync = GetGameTimer()
    setMaxWanted(5)
    if current ~= level then
        SetPlayerWantedLevel(pid, level, false)
        SetPlayerWantedLevelNow(pid, false)
    end
    granted = true
    grantedAt = GetGameTimer()
    if Config.Notify and current ~= level then
        lib.notify({ title = 'Wanted', description = ('The police are after you (%d stars)'):format(level), type = 'error' })
    end
end)

-- FiveM Project: clear stars immediately on laststand/death, don't wait for the loop.
AddEventHandler('qbx_medical:client:onPlayerLaststand', pauseWhileDown)
AddEventHandler('qbx_medical:client:onPlayerDied', pauseWhileDown)
AddEventHandler('qbx_medical:client:playerRevived', resumeAfterRevive)

CreateThread(function()
    while true do
        local pd = playerData()
        local down = isDown(pd)
        local now = GetGameTimer()

        if down then
            pauseWhileDown()
            Wait(500)
        else
            if ignoring then resumeAfterRevive() end

            local on = GlobalState.fp_aicops_active == true and not isOnDutyCop(pd)

            -- re-assert every 10s too, in case another resource (qbx_disableservices) set them after us
            if on ~= applied or now - lastServiceSync > 10000 then
                setServices(on)
                applied = on
                lastServiceSync = now
            end

            if not on then
                if granted or GetPlayerWantedLevel(PlayerId()) > 0 then clearWanted() end
                setMaxWanted(0)
            elseif granted then
                if GetPlayerWantedLevel(PlayerId()) == 0 and now - grantedAt > 3000 then
                    -- lost the cops: back to no random wanted
                    granted = false
                    setMaxWanted(0)
                end
            else
                -- AI on but no reported crime: block vanilla wanted from minor things
                if GetPlayerWantedLevel(PlayerId()) > 0 then ClearPlayerWantedLevel(PlayerId()) end
                setMaxWanted(0)
            end

            Wait(500)
        end
    end
end)
