-- FiveM Project: fp_trafficstop - NPC behaviour (client)
--[[
    The server writes each stopped driver's orders into a state bag called
    `fpStop` on the ped, e.g. { b = 'comply', v = 3, officer = 12 }.
      b = behaviour (what to do), v = version (goes up on every change)

    GTA only lets the game that OWNS an NPC give it tasks. So twice a second
    this file looks at the drivers in a stop, and for the ones THIS game owns
    it applies the orders. If ownership moves to another player, their game
    sees the same orders and carries on (same pattern as fp_aicrime).

    Behaviours: comply, stopped, outside, flee, footbail, hostile,
                surrender, arrested, seat, release
]]

local LOOP_MS = 500

local applied = {}   -- [ped] = version last applied by this game
local managed = {}   -- [ped] = vehicle handle, NPCs this game has touched
local lastTask = {}  -- [ped] = GetGameTimer() of the last (re)task
local reported = {}  -- [ped .. what] = true, so each report is sent once
local pullInfo = {}  -- [ped] = { target = vec3, started = ms }
local exitAt = {}    -- [ped] = GetGameTimer() when we told them to get out
local aimSince = {}  -- FiveM Project: [ped] = when an officer started aiming at a runner

local HOSTILE_GROUP = 'FP_TS_HOSTILE'
local CALM_GROUP = 'FP_TS_CALM'
local hostileHash, calmHash

local function setupRelationships()
    AddRelationshipGroup(HOSTILE_GROUP)
    AddRelationshipGroup(CALM_GROUP)
    hostileHash, calmHash = GetHashKey(HOSTILE_GROUP), GetHashKey(CALM_GROUP)
    local PLAYER, COP = GetHashKey('PLAYER'), GetHashKey('COP')
    SetRelationshipBetweenGroups(5, hostileHash, PLAYER) -- 5 = hate
    SetRelationshipBetweenGroups(5, hostileHash, COP)
    SetRelationshipBetweenGroups(3, calmHash, PLAYER)    -- 3 = neutral
    SetRelationshipBetweenGroups(3, calmHash, COP)
end

CreateThread(function()
    while true do
        setupRelationships() -- other scripts sometimes reset these
        Wait(30000)
    end
end)

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function report(ped, st, what)
    local key = ped .. what .. (st.id or 0)
    if reported[key] then return end
    reported[key] = true
    TriggerServerEvent('fp_trafficstop:server:report', st.id, what)
end

local function netToEntity(netId)
    if not netId or not NetworkDoesEntityExistWithNetworkId(netId) then return 0 end
    return NetworkGetEntityFromNetworkId(netId)
end

-- The officer's ped (server id -> ped on this game)
local function officerPed(st)
    local player = st.officer and GetPlayerFromServerId(st.officer) or -1
    if player == -1 then return 0 end
    return GetPlayerPed(player)
end

local function playLoopAnim(ped, dict, clip, flag)
    lib.requestAnimDict(dict)
    TaskPlayAnim(ped, dict, clip, 8.0, -8.0, -1, flag, 0.0, false, false, false)
    RemoveAnimDict(dict)
end

-- Make sure we can drive the car too (needed for engine / handbrake)
local function controlVehicle(veh)
    if veh ~= 0 and DoesEntityExist(veh) and not NetworkHasControlOfEntity(veh) then
        NetworkRequestControlOfEntity(veh)
    end
end

-- FiveM Project: let pulled-over / fleeing NPC cars take collision, engine
-- and tyre damage like player cars so officers can PIT them.
local function enableVehicleDamage(veh)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return end
    SetEntityInvincible(veh, false)
    SetEntityCanBeDamaged(veh, true)
    SetVehicleCanBeVisiblyDamaged(veh, true)
    SetVehicleEngineCanDegrade(veh, true)
    SetVehicleTyresCanBurst(veh, true)
    SetVehicleWheelsCanBreak(veh, true)
    SetVehicleCanBreak(veh, true)
    SetVehicleStrong(veh, false)
    SetVehicleHasStrongAxles(veh, false)
    SetDisableVehiclePetrolTankDamage(veh, false)
end

local function inOwnCar(ped, veh)
    return veh ~= 0 and DoesEntityExist(veh) and GetVehiclePedIsIn(ped, false) == veh
end

-- FiveM Project: foot-chase stamina. Fleeing NPCs sprint for a short time,
-- then drop to a jog so officers can catch up. They do not surrender from
-- this; tackle and aim surrender stay as they were.
local footStamina = {} -- [ped] = { sprintMs, limit, tired, lastGasp, gaspingUntil }
local tireLoopRunning = false

local function footStaminaConfig()
    local cfg = Config.FootStamina
    if not cfg or cfg.Enabled == false then return nil end
    return cfg
end

local function resetFootMove(ped)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return end
    SetPedMoveRateOverride(ped, 1.0)
    SetPedMaxMoveBlendRatio(ped, 3.0)
end

local function clearFootStamina(ped)
    if not ped then return end
    if footStamina[ped] then
        resetFootMove(ped)
        footStamina[ped] = nil
    end
end

local function applyTiredRates(ped, info, now)
    local cfg = footStaminaConfig()
    if not cfg then return end
    local blend = cfg.TiredBlend or 1.8
    local rate = cfg.TiredRate or 0.75
    if info.gaspingUntil and now < info.gaspingUntil then
        blend = cfg.GaspBlend or 1.15
        rate = cfg.GaspRate or 0.55
    end
    SetPedMaxMoveBlendRatio(ped, blend)
    SetPedDesiredMoveBlendRatio(ped, blend)
    SetPedMoveRateOverride(ped, rate)
end

local function ensureTireLoop()
    if tireLoopRunning then return end
    tireLoopRunning = true
    CreateThread(function()
        while true do
            local any = false
            local now = GetGameTimer()
            for ped, info in pairs(footStamina) do
                if not DoesEntityExist(ped) then
                    footStamina[ped] = nil
                elseif info.tired and not IsPedInAnyVehicle(ped, false) then
                    any = true
                    applyTiredRates(ped, info, now)
                end
            end
            if not any then
                tireLoopRunning = false
                return
            end
            Wait(0)
        end
    end)
end

local function maybeGasp(info, cfg, now)
    if not info.tired then return end
    if info.gaspingUntil and now < info.gaspingUntil then return end
    if info.gaspingUntil and now >= info.gaspingUntil then
        info.gaspingUntil = 0
        info.lastGasp = now
    end
    local cooldown = (cfg.GaspCooldownSeconds or 8) * 1000
    if now - (info.lastGasp or 0) < cooldown then return end
    if math.random(1, 100) <= (cfg.GaspChance or 25) then
        info.gaspingUntil = now + (cfg.GaspSeconds or 2.5) * 1000
    else
        info.lastGasp = now
    end
end

local function updateFootStamina(ped, now)
    local cfg = footStaminaConfig()
    if not cfg then return end
    if not DoesEntityExist(ped) or IsPedInAnyVehicle(ped, false) then return end

    local info = footStamina[ped]
    if not info then
        local minS = cfg.SprintMinSeconds or 15
        local maxS = cfg.SprintMaxSeconds or 25
        if maxS < minS then maxS = minS end
        local span = maxS - minS
        local limit = (minS + (span > 0 and math.random() * span or 0)) * 1000
        info = { sprintMs = 0, limit = limit, tired = false, lastGasp = now, gaspingUntil = 0 }
        footStamina[ped] = info
    end

    local stunned = IsPedRagdoll(ped) or IsPedBeingStunned(ped, 0)
    if not info.tired and not stunned then
        info.sprintMs = (info.sprintMs or 0) + LOOP_MS
        if info.sprintMs >= info.limit then
            info.tired = true
            info.lastGasp = now
            ensureTireLoop()
        end
    end

    if info.tired then
        maybeGasp(info, cfg, now)
        applyTiredRates(ped, info, now)
        ensureTireLoop()
    end
end

-- FiveM Project: path distance a runner has covered on foot since they
-- started fleeing (not distance from the officer).
local footTravel = {} -- [ped] = { last = vec3, dist = number }

local function clearFootTravel(ped)
    if ped and footTravel[ped] then
        footTravel[ped] = nil
    end
end

local function updateFootTravel(ped)
    if not DoesEntityExist(ped) or IsPedInAnyVehicle(ped, false) then return 0.0 end
    local pos = GetEntityCoords(ped)
    local info = footTravel[ped]
    if not info then
        footTravel[ped] = { last = pos, dist = 0.0 }
        return 0.0
    end
    local step = #(pos - info.last)
    -- ignore teleports / ownership pops; a ped can't cover this in one tick
    if step > 0.05 and step < 20.0 then
        info.dist = (info.dist or 0.0) + step
    end
    info.last = pos
    return info.dist
end

local function shouldGiveUpOnFoot(ped)
    local limit = Config.FootGiveUpDistance or 200.0
    if not limit or limit <= 0 then return false end
    return updateFootTravel(ped) >= limit
end


-- Hand the NPC and its car back to the game (normal traffic, normal despawn)
local function releaseLocal(ped, veh)
    if DoesEntityExist(ped) then
        SetBlockingOfNonTemporaryEvents(ped, false)
        SetEnableHandcuffs(ped, false)
        SetPedKeepTask(ped, true)
        SetEntityAsNoLongerNeeded(ped)
    end
    if veh and veh ~= 0 and DoesEntityExist(veh) then
        SetEntityAsNoLongerNeeded(veh)
    end
    clearFootStamina(ped)
    clearFootTravel(ped)
end


-- FiveM Project: a taser must never kill traffic-stop NPCs (headshots and
-- sprint-ragdoll falls can be lethal). Players are not changed.
local STUN_GUNS = {
    [GetHashKey('WEAPON_STUNGUN')] = true,
    [GetHashKey('WEAPON_STUNGUN_MP')] = true,
}
local TASER_GUARD_MS = 5000
local TASER_MIN_HEALTH = 150
local taserGuardUntil = {}
local taserGuarding = {}

local function isStunGunHash(hash)
    return hash and STUN_GUNS[hash] == true
end

local function damageEventIsStun(data)
    if not data then return false end
    for i = 1, #data do
        if STUN_GUNS[data[i]] then return true end
    end
    return false
end

local function hardenPedAgainstTaser(ped)
    SetPedSuffersCriticalHits(ped, false)
    SetPedDiesWhenInjured(ped, false)
    SetPedConfigFlag(ped, 33, false) -- DieWhenRagdoll
end

local function keepAliveFromTaser(ped)
    if not DoesEntityExist(ped) or IsPedAPlayer(ped) then return end
    hardenPedAgainstTaser(ped)
    local maxh = GetEntityMaxHealth(ped)
    if maxh < 200 then
        SetEntityMaxHealth(ped, 200)
        maxh = 200
    end
    local down = IsPedFatallyInjured(ped) or IsEntityDead(ped) or IsPedDeadOrDying(ped, true)
        or GetEntityHealth(ped) <= 100
    if down then
        local inVeh = IsPedInAnyVehicle(ped, false)
        ResurrectPed(ped)
        ClearPedBloodDamage(ped)
        SetEntityHealth(ped, math.min(maxh, TASER_MIN_HEALTH))
        -- Keep the stun look: ragdoll on foot after a lethal dart / fall
        if not inVeh then
            SetPedCanRagdoll(ped, true)
            SetPedToRagdoll(ped, 4000, 4000, 0, false, false, false)
        end
    elseif GetEntityHealth(ped) < TASER_MIN_HEALTH then
        SetEntityHealth(ped, math.min(maxh, TASER_MIN_HEALTH))
    end
end

local function startTaserGuard(ped)
    local now = GetGameTimer()
    if (taserGuardUntil[ped] or 0) < now then
        taserGuardUntil[ped] = now + TASER_GUARD_MS
    end
    if taserGuarding[ped] then return end
    taserGuarding[ped] = true
    CreateThread(function()
        while DoesEntityExist(ped) and GetGameTimer() < (taserGuardUntil[ped] or 0) do
            keepAliveFromTaser(ped)
            Wait(0)
        end
        taserGuarding[ped] = nil
        if DoesEntityExist(ped) then
            ClearPedLastWeaponDamage(ped)
        end
    end)
end

local function isTaserProtected(ped)
    if (taserGuardUntil[ped] or 0) > GetGameTimer() then return true end
    if IsPedBeingStunned(ped, 0) then return true end
    if IsPedDeadOrDying(ped, true) or IsEntityDead(ped) or IsPedFatallyInjured(ped) then
        if isStunGunHash(GetPedCauseOfDeath(ped)) then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- One-time setup every time this game becomes the owner
---------------------------------------------------------------------------
local function baseSetup(ped, veh, st)
    SetEntityAsMissionEntity(ped, true, true) -- don't let the game despawn them mid-stop
    if veh ~= 0 and DoesEntityExist(veh) then
        controlVehicle(veh)
        SetEntityAsMissionEntity(veh, true, true)
        enableVehicleDamage(veh) -- FiveM Project: PIT / collision damage like a player car
    end
    SetBlockingOfNonTemporaryEvents(ped, true) -- ignore honking, gunshots etc.
    SetPedKeepTask(ped, true)
    SetPedFleeAttributes(ped, 0, false)
    SetPedDropsWeaponsWhenDead(ped, false)
    SetPedRelationshipGroupHash(ped, st.b == 'hostile' and hostileHash or calmHash)
    -- FiveM Project: taser must never kill these NPCs
    hardenPedAgainstTaser(ped)
end

local function stopCar(ped, veh)
    controlVehicle(veh)
    SetVehicleEngineOn(veh, false, true, true) -- off, instantly, don't auto-start
    SetVehicleHandbrake(veh, true)
    SetVehicleIndicatorLights(veh, 0, true)    -- hazards: both indicators
    SetVehicleIndicatorLights(veh, 1, true)
end

-- Brake first, then jump out (nobody bails out at 60 mph)
local function getOut(ped)
    local car = GetVehiclePedIsIn(ped, false)
    if car == 0 then return end
    lastTask[ped] = 0 -- let maintain() start the next step right away
    if GetEntitySpeed(car) > 2.0 then
        TaskVehicleTempAction(ped, car, 1, 3000) -- 1 = brake
        return
    end
    TaskLeaveVehicle(ped, car, 256) -- 256 = jump out fast, leave the door open
    exitAt[ped] = GetGameTimer()
end

---------------------------------------------------------------------------
-- Behaviours: what to do when new orders arrive
---------------------------------------------------------------------------
local Behaviours = {}

-- Ease over to the right and stop
function Behaviours.comply(ped, veh, st)
    if not inOwnCar(ped, veh) then return end
    local d = Config.Driving
    controlVehicle(veh)
    SetVehicleIndicatorLights(veh, 0, true) -- 0 = right indicator
    local t = GetOffsetFromEntityInWorldCoords(veh, d.PullOverRight, d.PullOverAhead, 0.0)
    pullInfo[ped] = { target = t, started = GetGameTimer() }
    TaskVehicleDriveToCoord(ped, veh, t.x, t.y, t.z, d.PullOverSpeed, 0, GetEntityModel(veh), d.PullOverStyle, 3.0, 0.0)
end

function Behaviours.stopped(ped, veh, st)
    if inOwnCar(ped, veh) then
        TaskVehicleTempAction(ped, veh, 1, 2000) -- 1 = brake
        stopCar(ped, veh)
    end
end

-- Ordered out: get out and wait next to the car
function Behaviours.outside(ped, veh, st)
    if IsPedInAnyVehicle(ped, false) then
        if veh ~= 0 then stopCar(ped, veh) end
        TaskLeaveVehicle(ped, GetVehiclePedIsIn(ped, false), 0)
    end
end

function Behaviours.flee(ped, veh, st)
    if not inOwnCar(ped, veh) then
        local cop = officerPed(st)
        if cop ~= 0 then TaskSmartFleePed(ped, cop, 500.0, -1, false, false) end
        return
    end
    local d = Config.Driving
    controlVehicle(veh)
    SetVehicleHandbrake(veh, false)
    SetVehicleIndicatorLights(veh, 0, false)
    SetVehicleIndicatorLights(veh, 1, false)
    SetVehicleEngineOn(veh, true, true, false)
    SetPedCombatAttributes(ped, 3, false) -- don't get out of the car on their own
    SetDriverAbility(ped, 1.0)
    SetDriverAggressiveness(ped, 1.0)
    TaskVehicleDriveWander(ped, veh, d.FleeSpeed, d.FleeStyle)
end

function Behaviours.footbail(ped, veh, st)
    if IsPedInAnyVehicle(ped, false) then
        getOut(ped)
        return -- the run starts in maintain() once they're out
    end
    local cop = officerPed(st)
    if cop ~= 0 then TaskSmartFleePed(ped, cop, 500.0, -1, false, false) end
end

function Behaviours.hostile(ped, veh, st)
    SetPedRelationshipGroupHash(ped, hostileHash)
    SetBlockingOfNonTemporaryEvents(ped, false)
    SetPedCombatAttributes(ped, 46, true) -- always fight
    SetPedAccuracy(ped, st.accuracy or 25)
    if st.weapon then
        local hash = GetHashKey(st.weapon)
        if not HasPedGotWeapon(ped, hash, false) then GiveWeaponToPed(ped, hash, 120, false, true) end
    end
    if IsPedInAnyVehicle(ped, false) then
        getOut(ped)
        return
    end
    local cop = officerPed(st)
    if cop ~= 0 then TaskCombatPed(ped, cop, 0, 16) end
end

-- Hands on head, on the knees
function Behaviours.surrender(ped, veh, st)
    SetPedRelationshipGroupHash(ped, calmHash)
    SetPedCombatAttributes(ped, 46, false)
    SetBlockingOfNonTemporaryEvents(ped, true)
    RemoveAllPedWeapons(ped, true)
    if IsPedInAnyVehicle(ped, false) then
        TaskLeaveVehicle(ped, GetVehiclePedIsIn(ped, false), 0)
        return
    end
    ClearPedTasks(ped)
    playLoopAnim(ped, 'random@arrests@busted', 'idle_a', 1)
end

function Behaviours.arrested(ped, veh, st)
    SetPedRelationshipGroupHash(ped, calmHash)
    RemoveAllPedWeapons(ped, true)
    if IsPedInAnyVehicle(ped, false) then
        TaskLeaveVehicle(ped, GetVehiclePedIsIn(ped, false), 0)
        return
    end
    ClearPedTasks(ped)
    SetEnableHandcuffs(ped, true)
    playLoopAnim(ped, 'mp_arresting', 'idle', 49)
end

-- Walk to the officer's car and get in the back
function Behaviours.seat(ped, veh, st)
    local car = netToEntity(st.seatVeh)
    if car == 0 then return end
    ClearPedTasks(ped)
    SetEnableHandcuffs(ped, true)
    pullInfo[ped] = { started = GetGameTimer() }
    TaskEnterVehicle(ped, car, 10000, st.seat or 1, 1.0, 1, 0)
end

-- Let them go: back in the car, drive off, back to normal traffic
function Behaviours.release(ped, veh, st)
    SetEnableHandcuffs(ped, false)
    if not inOwnCar(ped, veh) then
        if veh ~= 0 and DoesEntityExist(veh) then
            ClearPedTasks(ped)
            TaskEnterVehicle(ped, veh, 15000, -1, 1.0, 1, 0)
        else
            TaskWanderStandard(ped, 10.0, 10)
            releaseLocal(ped, 0)
        end
        return -- maintain() drives off once they're seated
    end
    local d = Config.Driving
    controlVehicle(veh)
    SetVehicleHandbrake(veh, false)
    SetVehicleIndicatorLights(veh, 0, false)
    SetVehicleIndicatorLights(veh, 1, false)
    SetVehicleEngineOn(veh, true, true, false)
    TaskVehicleDriveWander(ped, veh, d.ReleaseSpeed, d.ReleaseStyle)
    releaseLocal(ped, veh)
    reported[ped .. 'releasedone'] = true
end

---------------------------------------------------------------------------
-- Keeping behaviours going (called every loop for owned drivers)
---------------------------------------------------------------------------
local function maintain(ped, veh, st, now)
    local since = now - (lastTask[ped] or 0)

    -- FiveM Project: only fleeing NPCs on foot use chase stamina
    local fleeingOnFoot = (st.b == 'footbail' or st.b == 'flee') and not IsPedInAnyVehicle(ped, false)
    if not fleeingOnFoot then
        clearFootStamina(ped)
        clearFootTravel(ped)
    end

    -- FiveM Project: taser / stun ragdoll must never be reported as a kill
    if isTaserProtected(ped) then
        keepAliveFromTaser(ped)
        if (taserGuardUntil[ped] or 0) <= GetGameTimer() then
            startTaserGuard(ped)
        end
        if st.b == 'footbail' or st.b == 'hostile' or st.b == 'flee' then
            report(ped, st, 'stunned')
        end
        return
    end

    if IsPedDeadOrDying(ped, true) then
        report(ped, st, 'dead')
        return
    end

    if st.b == 'comply' then
        local info = pullInfo[ped]
        if not info or not inOwnCar(ped, veh) then report(ped, st, 'pulled') return end
        local elapsed = now - info.started
        local close = #(GetEntityCoords(veh) - info.target) < 4.0
        local slow = elapsed > 3000 and GetEntitySpeed(veh) < 0.5
        if close or slow or elapsed > 12000 then
            TaskVehicleTempAction(ped, veh, 1, 2000)
            stopCar(ped, veh)
            report(ped, st, 'pulled')
        end

    elseif st.b == 'stopped' then
        if inOwnCar(ped, veh) and GetIsVehicleEngineRunning(veh) then stopCar(ped, veh) end

    elseif st.b == 'outside' then
        if not IsPedInAnyVehicle(ped, false) and since > 4000 then
            lastTask[ped] = now
            local cop = officerPed(st)
            if cop ~= 0 and #(GetEntityCoords(cop) - GetEntityCoords(ped)) < 15.0 then
                TaskTurnPedToFaceEntity(ped, cop, 3000)
            elseif not IsPedUsingAnyScenario(ped) then
                TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_STAND_IMPATIENT', 0, true)
            end
        end

    elseif st.b == 'flee' then
        if since > 15000 and inOwnCar(ped, veh) then
            lastTask[ped] = now
            TaskVehicleDriveWander(ped, veh, Config.Driving.FleeSpeed, Config.Driving.FleeStyle)
        end
        if fleeingOnFoot then
            updateFootStamina(ped, now)
            -- FiveM Project: give up after covering FootGiveUpDistance on foot
            if shouldGiveUpOnFoot(ped) then
                report(ped, st, 'giveup')
                return
            end
        end

    elseif st.b == 'footbail' or st.b == 'hostile' then
        if IsPedBeingStunned(ped, 0) then report(ped, st, 'stunned') return end
        if IsPedInAnyVehicle(ped, false) then
            -- braking or climbing out: (re)try every few seconds
            if not exitAt[ped] or now - exitAt[ped] > 4000 then getOut(ped) end
            return
        end
        if exitAt[ped] then
            exitAt[ped] = nil
            since = 99999 -- just got out: start running / fighting now
        end
        if st.b == 'hostile' and st.weapon then
            local hash = GetHashKey(st.weapon)
            if not HasPedGotWeapon(ped, hash, false) then GiveWeaponToPed(ped, hash, 120, false, true) end
        end
        if since > 8000 then
            lastTask[ped] = now
            local cop = officerPed(st)
            if cop ~= 0 then
                if st.b == 'hostile' then
                    TaskCombatPed(ped, cop, 0, 16)
                else
                    TaskSmartFleePed(ped, cop, 500.0, -1, false, false)
                end
            end
        end
        -- FiveM Project: aiming at a foot runner for AimSurrenderSeconds makes them give up
        if st.b == 'footbail' and not IsPedInAnyVehicle(ped, false) then
            local aimed = false
            local range = Config.Pursuit.AimSurrenderRange or 40.0
            for _, pl in ipairs(GetActivePlayers()) do
                local pp = GetPlayerPed(pl)
                if pp ~= 0 and #(GetEntityCoords(pp) - GetEntityCoords(ped)) <= range then
                    if IsPlayerFreeAimingAtEntity(pl, ped) or IsPlayerTargettingEntity(pl, ped) then
                        aimed = true
                        break
                    end
                    if IsPlayerFreeAiming(pl) then
                        local ok, ent = GetEntityPlayerIsFreeAimingAt(pl)
                        if ok and ent == ped then aimed = true break end
                    end
                end
            end
            if aimed then
                aimSince[ped] = aimSince[ped] or now
                if now - aimSince[ped] >= (Config.Pursuit.AimSurrenderSeconds or 3.0) * 1000 then
                    report(ped, st, 'giveup')
                    return
                end
            else
                aimSince[ped] = nil
            end
            updateFootStamina(ped, now)
            -- FiveM Project: give up after covering FootGiveUpDistance on foot
            if shouldGiveUpOnFoot(ped) then
                report(ped, st, 'giveup')
                return
            end
        end

    elseif st.b == 'surrender' then
        if not IsPedInAnyVehicle(ped, false)
            and not IsEntityPlayingAnim(ped, 'random@arrests@busted', 'idle_a', 3) then
            ClearPedTasks(ped)
            playLoopAnim(ped, 'random@arrests@busted', 'idle_a', 1)
        end

    elseif st.b == 'arrested' then
        if IsPedInAnyVehicle(ped, false) then return end
        SetEnableHandcuffs(ped, true)
        local followPed = 0
        if st.follow then
            local player = GetPlayerFromServerId(st.follow)
            if player ~= -1 then followPed = GetPlayerPed(player) end
        end
        if followPed ~= 0 then
            -- walk behind the officer, only re-task when they've fallen behind
            local d = #(GetEntityCoords(followPed) - GetEntityCoords(ped))
            if d > 2.5 and GetEntitySpeed(ped) < 0.5 and since > 1500 then
                lastTask[ped] = now
                TaskFollowToOffsetOfEntity(ped, followPed, 0.0, -1.2, 0.0, 1.0, -1, 1.5, true)
            end
        elseif not IsEntityPlayingAnim(ped, 'mp_arresting', 'idle', 3) then
            ClearPedTasks(ped)
            playLoopAnim(ped, 'mp_arresting', 'idle', 49)
        end

    elseif st.b == 'seat' then
        local car = netToEntity(st.seatVeh)
        if car ~= 0 and IsPedInVehicle(ped, car, false) then
            report(ped, st, 'seated')
        elseif car ~= 0 and pullInfo[ped] and now - pullInfo[ped].started > 10000 then
            SetPedIntoVehicle(ped, car, st.seat or 1) -- took too long walking, just put them in
            report(ped, st, 'seated')
        end

    elseif st.b == 'release' then
        if not reported[ped .. 'releasedone'] and inOwnCar(ped, veh) then
            Behaviours.release(ped, veh, st)
        end
    end
end


-- FiveM Project: catch stun-gun damage immediately so a fleeing NPC cannot
-- die before the 500 ms maintain loop sees the stun.
AddEventHandler('gameEventTriggered', function(event, data)
    if event ~= 'CEventNetworkEntityDamage' then return end
    local victim = data and data[1]
    if not victim or victim == 0 or not DoesEntityExist(victim) then return end
    if not IsEntityAPed(victim) or IsPedAPlayer(victim) then return end
    if NetworkGetEntityOwner(victim) ~= PlayerId() then return end
    if not Entity(victim).state.fpStop then return end
    if not damageEventIsStun(data) then return end
    keepAliveFromTaser(victim)
    startTaserGuard(victim)
end)

-- FiveM Project: attacker-side taser protection for ANY non-player ped
-- (ambient NPCs included, and scripted peds owned by another client).
-- The handlers above only run for the ped's network owner and only for
-- peds with fpStop state, so a headshot or fall from a tase by an officer
-- whose client is not the owner could still kill. Here the officer who holds
-- the stun gun hardens the ped they aim at BEFORE the shot lands, and
-- revives it if it dies from a stun-gun hit.
local function takeControl(ped)
    if NetworkHasControlOfEntity(ped) then return true end
    NetworkRequestControlOfEntity(ped)
    local t = GetGameTimer() + 300
    while not NetworkHasControlOfEntity(ped) and GetGameTimer() < t do
        Wait(0)
        if not DoesEntityExist(ped) then return false end
    end
    return NetworkHasControlOfEntity(ped)
end

local function reviveStunned(ped)
    if not DoesEntityExist(ped) or IsPedAPlayer(ped) then return end
    if not takeControl(ped) then return end
    startTaserGuard(ped)
    keepAliveFromTaser(ped)
end

CreateThread(function()
    local hardened = {}
    while true do
        Wait(150)
        local me = PlayerPedId()
        local w = GetSelectedPedWeapon(me)
        if isStunGunHash(w) and IsPlayerFreeAiming(PlayerId()) then
            local ok, target = GetEntityPlayerIsFreeAimingAt(PlayerId())
            if ok and target and target ~= 0 and IsEntityAPed(target) and not IsPedAPlayer(target)
                and not IsPedInAnyVehicle(target, false) then
                if not hardened[target] then
                    hardened[target] = GetGameTimer()
                    if takeControl(target) then
                        hardenPedAgainstTaser(target)
                        SetPedCanRagdoll(target, true)
                        local maxh = GetEntityMaxHealth(target)
                        if maxh < 200 then SetEntityMaxHealth(target, 200) end
                        if GetEntityHealth(target) < TASER_MIN_HEALTH then
                            SetEntityHealth(target, math.min(GetEntityMaxHealth(target), TASER_MIN_HEALTH))
                        end
                    end
                end
            end
        end
        local now = GetGameTimer()
        for p, t in pairs(hardened) do
            if now - t > 30000 or not DoesEntityExist(p) then hardened[p] = nil end
        end
    end
end)

AddEventHandler('gameEventTriggered', function(event, data)
    if event ~= 'CEventNetworkEntityDamage' then return end
    local victim = data and data[1]
    if not victim or victim == 0 or not DoesEntityExist(victim) then return end
    if not IsEntityAPed(victim) or IsPedAPlayer(victim) then return end
    local attacker = data[2]
    if not (damageEventIsStun(data) or (attacker == PlayerPedId() and isStunGunHash(GetSelectedPedWeapon(PlayerPedId())))) then return end
    CreateThread(function() reviveStunned(victim) end)
end)

---------------------------------------------------------------------------
-- Main loop
---------------------------------------------------------------------------
CreateThread(function()
    while true do
        Wait(LOOP_MS)
        local now = GetGameTimer()
        local me = PlayerId()
        local seen = {}

        for _, pedNet in pairs(GlobalState.fpTrafficStops or {}) do
            local ped = netToEntity(pedNet)
            if ped ~= 0 and DoesEntityExist(ped) and NetworkGetEntityOwner(ped) == me then
                local st = Entity(ped).state.fpStop
                if st then
                    local veh = netToEntity(st.veh)
                    seen[ped] = true
                    managed[ped] = veh
                    if applied[ped] ~= st.v then
                        applied[ped] = st.v
                        lastTask[ped] = now
                        baseSetup(ped, veh, st)
                        local fn = Behaviours[st.b]
                        if fn then fn(ped, veh, st) end
                    end
                    maintain(ped, veh, st, now)
                end
            end
        end

        -- NPCs we touched whose stop is over (or that moved to another game)
        for ped, veh in pairs(managed) do
            if not seen[ped] then
                if DoesEntityExist(ped) and NetworkGetEntityOwner(ped) == me
                    and not Entity(ped).state.fpStop then
                    releaseLocal(ped, veh) -- stop over: hand back to normal traffic
                end
                clearFootStamina(ped)
                clearFootTravel(ped)
                managed[ped], applied[ped], lastTask[ped], pullInfo[ped], exitAt[ped] = nil, nil, nil, nil, nil
                aimSince[ped] = nil
            end
        end
    end
end)
