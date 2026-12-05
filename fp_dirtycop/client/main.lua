-- FiveM Project: classify police killers/arrests for off-duty dirty-cop firings.
local function classifyKiller(attacker)
    if not attacker or attacker == 0 or not DoesEntityExist(attacker) then
        return nil
    end
    if not IsEntityAPed(attacker) then
        return nil
    end
    if IsPedAPlayer(attacker) then
        local idx = NetworkGetPlayerIndexFromPed(attacker)
        if idx ~= -1 then
            local sid = GetPlayerServerId(idx)
            if sid and sid > 0 then
                return 'player', sid
            end
        end
        return nil
    end
    -- Vanilla / fp_aicops dispatch cops are ped type 6.
    if GetPedType(attacker) == 6 then
        return 'aicop'
    end
    return nil
end

local function reportKill(attacker)
    local kind, id = classifyKiller(attacker)
    if not kind then return end
    TriggerServerEvent('fp_dirtycop:server:killedByPolice', kind, id)
end

AddEventHandler('qbx_medical:client:onPlayerLaststand', function(attacker, _)
    reportKill(attacker)
end)

AddEventHandler('qbx_medical:client:onPlayerDied', function(attacker, _)
    reportKill(attacker)
end)

AddEventHandler('police:client:GetCuffed', function(cufferId, _)
    cufferId = tonumber(cufferId)
    if not cufferId or cufferId <= 0 then return end
    TriggerServerEvent('fp_dirtycop:server:cuffedBy', cufferId)
end)

CreateThread(function()
    local last = 0
    while true do
        Wait(1000)
        local ped = PlayerPedId()
        if ped ~= 0 then
            local arrested = IsPedBeingArrested(ped) or IsPlayerBeingArrested(PlayerId(), true)
            if arrested and (GetGameTimer() - last) > 10000 then
                last = GetGameTimer()
                TriggerServerEvent('fp_dirtycop:server:caughtByAi')
            end
        end
    end
end)

-- FiveM Project: report NPC kills made by this player (major-crime exception for off-duty LEOs).
-- "NPC" = a non-player, human ped (animals are ignored). Counts shots, melee and running them over.
local lastNpcKill = 0
AddEventHandler('gameEventTriggered', function(name, args)
    if name ~= 'CEventNetworkEntityDamage' then return end
    local victim, attacker, fatal = args[1], args[2], args[6]
    if not victim or victim == 0 or not DoesEntityExist(victim) or not IsEntityAPed(victim) then return end
    if not (fatal == 1 or fatal == true) then return end
    if IsPedAPlayer(victim) or not IsPedHuman(victim) then return end
    local me = PlayerPedId()
    if victim == me then return end
    local byMe = attacker == me
    if not byMe and attacker and attacker ~= 0 and DoesEntityExist(attacker) and IsEntityAVehicle(attacker) then
        byMe = GetPedInVehicleSeat(attacker, -1) == me
    end
    if not byMe then return end
    if (GetGameTimer() - lastNpcKill) < 2000 then return end
    lastNpcKill = GetGameTimer()
    TriggerServerEvent('fp_dirtycop:server:npcKill')
end)
