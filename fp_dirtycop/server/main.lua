-- FiveM Project: police integrity. Hooked from fp_gangs awardXP (and any exports.fp_dirtycop:flag call).
local META = 'policeIntegrity'

local function isAdmin(src)
    return src == 0 or IsPlayerAceAllowed(src, Config.AdminAce or 'admin')
end

local function getPlayer(src)
    return exports.qbx_core:GetPlayer(src)
end

local function notify(src, message, nType, duration)
    if not src or src == 0 then
        print(('[fp_dirtycop] %s'):format(message))
        return
    end
    exports.qbx_core:Notify(src, message, nType or 'inform', duration or 7000)
end

-- FiveM Project: LEO if job type is leo or the job name is a department (police/bcso/sasp).
-- Duty is ignored here: off-duty cops still count.
local function isLeo(job)
    if not job then return false end
    if job.type == 'leo' then return true end
    local names = Config.LeoJobs
    if names and job.name and names[job.name] then return true end
    return false
end

-- True if this character currently holds a LEO job, including Qbox extra jobs.
local function playerIsLeo(player)
    if not player or not player.PlayerData then return false end
    if isLeo(player.PlayerData.job) then return true end
    local jobs = player.PlayerData.jobs
    if type(jobs) == 'table' then
        for name, _ in pairs(jobs) do
            if isLeo({ name = name }) then return true end
        end
    end
    return false
end

local function isLeoBoss(job)
    if not isLeo(job) then return false end
    if job.isboss then return true end
    local grade = job.grade
    return grade and grade.isboss == true
end

local function onDuty(job)
    -- FiveM Project: any truthy onduty counts. A strict `== true` treated 1 or "true"
    -- (sometimes how duty is saved) as off duty, so on-duty crimes used the off-duty path.
    if not job then return false end
    local duty = job.onduty
    if duty == true or duty == 1 or duty == 'true' or duty == '1' then return true end
    if duty == false or duty == nil or duty == 0 or duty == 'false' or duty == '0' then return false end
    return duty and true or false
end

local function playerName(player)
    local c = player.PlayerData.charinfo or {}
    local first = c.firstname or c.firstName or ''
    local last = c.lastname or c.lastName or ''
    local name = (first .. ' ' .. last):gsub('^%s+', ''):gsub('%s+$', '')
    if name == '' then
        name = GetPlayerName(player.PlayerData.source) or 'Unknown'
    end
    return name
end

local function jobLabel(job)
    if not job then return 'no job' end
    local label = job.label or job.name or 'job'
    local grade = job.grade and (job.grade.name or tostring(job.grade.level or 0)) or '?'
    local duty = onDuty(job) and 'on duty' or 'off duty'
    return ('%s %s grade %s, %s'):format(label, grade, tostring(job.grade and job.grade.level or 0), duty)
end

local function defaultState()
    return {
        value = Config.Start or 100,
        lastOffense = 0,
        lastRecover = os.time(),
        warned = false,
        demoted = false,
        rehireAt = 0,
        lastCrime = 0,
    }
end

local function readState(player)
    local raw = player.PlayerData.metadata and player.PlayerData.metadata[META]
    local state = defaultState()
    if type(raw) == 'table' then
        state.value = tonumber(raw.value) or state.value
        state.lastOffense = tonumber(raw.lastOffense) or 0
        state.lastRecover = tonumber(raw.lastRecover) or state.lastRecover
        state.warned = raw.warned == true
        state.demoted = raw.demoted == true
        state.rehireAt = tonumber(raw.rehireAt) or 0
        state.lastCrime = tonumber(raw.lastCrime) or 0
    elseif type(raw) == 'number' then
        state.value = raw
    end
    local minV, maxV = Config.Min or 0, Config.Max or 100
    if state.value < minV then state.value = minV end
    if state.value > maxV then state.value = maxV end
    return state
end

local function writeState(player, state)
    player.Functions.SetMetaData(META, {
        value = state.value,
        lastOffense = state.lastOffense,
        lastRecover = state.lastRecover,
        warned = state.warned == true,
        demoted = state.demoted == true,
        rehireAt = state.rehireAt or 0,
        lastCrime = state.lastCrime or 0,
    })
end

local function writeStateByCitizenId(citizenid, state)
    local payload = {
        value = state.value,
        lastOffense = state.lastOffense,
        lastRecover = state.lastRecover,
        warned = state.warned == true,
        demoted = state.demoted == true,
        rehireAt = state.rehireAt or 0,
        lastCrime = state.lastCrime or 0,
    }
    exports.qbx_core:SetMetadata(citizenid, META, payload)
end

local function clamp(n)
    n = math.floor(tonumber(n) or 0)
    local minV, maxV = Config.Min or 0, Config.Max or 100
    if n < minV then return minV end
    if n > maxV then return maxV end
    return n
end

local function applyRecovery(player, state, now)
    now = now or os.time()
    local job = player.PlayerData.job
    if not isLeo(job) or not onDuty(job) then
        return false
    end
    local interval = Config.RecoverSeconds or 3600
    local amount = Config.RecoverAmount or 5
    if interval <= 0 or amount <= 0 then return false end
    if state.lastOffense > 0 and (now - state.lastOffense) < interval then
        return false
    end
    local elapsed = now - (state.lastRecover or now)
    local ticks = math.floor(elapsed / interval)
    if ticks < 1 then return false end
    local before = state.value
    state.value = clamp(state.value + ticks * amount)
    state.lastRecover = (state.lastRecover or now) + ticks * interval
    if state.value >= (Config.WarnBelow or 60) then
        state.warned = false
    end
    if state.value >= (Config.DemoteBelow or 40) then
        state.demoted = false
    end
    if state.value ~= before then
        writeState(player, state)
        print(('[fp_dirtycop] %s recovered %d integrity while on duty (%d -> %d).'):format(
            playerName(player), state.value - before, before, state.value
        ))
        return true
    end
    return false
end

local applyingJob = false

local function firePlayer(player, state, reason, customMsg)
    local job = player.PlayerData.job
    local name = playerName(player)
    local hours = Config.RehireHours or 24
    state.value = clamp(math.min(state.value, (Config.FireBelow or 15) - 1))
    state.rehireAt = os.time() + hours * 3600
    writeState(player, state)
    applyingJob = true
    player.Functions.SetJob('unemployed', 0)
    applyingJob = false
    local msg = customMsg or ('You have been dismissed from %s. You cannot be rehired for %d hours.'):format(job and (job.label or 'the department') or 'the department', hours)
    notify(player.PlayerData.source, msg, 'error', 12000)
    print(('[fp_dirtycop] FIRED %s (%s, %s). Reason: %s. Rehire blocked until %s.'):format(
        name,
        player.PlayerData.citizenid or '?',
        jobLabel(job),
        reason,
        os.date('%Y-%m-%d %H:%M:%S', state.rehireAt)
    ))
end

local function demotePlayer(player, state, reason)
    local job = player.PlayerData.job
    local grade = tonumber(job and job.grade and job.grade.level) or 0
    local name = playerName(player)
    if grade <= 0 then
        firePlayer(player, state, reason .. ' (already grade 0)')
        return
    end
    local newGrade = grade - 1
    applyingJob = true
    player.Functions.SetJob(job.name, newGrade)
    applyingJob = false
    -- job object is stale; read back
    local updated = getPlayer(player.PlayerData.source)
    local newJob = updated and updated.PlayerData.job or job
    local newName = newJob.grade and newJob.grade.name or ('grade ' .. newGrade)
    notify(player.PlayerData.source, ('You have been demoted to %s. Your police integrity is %d.'):format(newName, state.value), 'error', 9000)
    print(('[fp_dirtycop] DEMOTED %s (%s) from grade %d to %d (%s). Reason: %s. Integrity %d.'):format(
        name, player.PlayerData.citizenid or '?', grade, newGrade, newName, reason, state.value
    ))
end

local function pingBosses(name, exceptSrc)
    local online = exports.qbx_core:GetQBPlayers() or {}
    for _, p in pairs(online) do
        local src = p.PlayerData and p.PlayerData.source
        if src and src ~= exceptSrc then
            local job = p.PlayerData.job
            if isLeoBoss(job) and onDuty(job) then
                notify(src, ('Internal Affairs flagged %s'):format(name), 'error', 8000)
            end
        end
    end
end

local function applyThresholds(player, state, reason)
    local job = player.PlayerData.job
    if not isLeo(job) then return end

    if state.value < (Config.FireBelow or 15) then
        firePlayer(player, state, reason)
        return
    end

    if state.value < (Config.DemoteBelow or 40) and not state.demoted then
        state.demoted = true
        writeState(player, state)
        demotePlayer(player, state, reason)
        return
    end

    if state.value < (Config.WarnBelow or 60) and not state.warned then
        state.warned = true
        writeState(player, state)
        notify(player.PlayerData.source, ('Internal Affairs has flagged your conduct. Your police integrity is now %d.'):format(state.value), 'error', 9000)
        print(('[fp_dirtycop] WARNED %s (%s). Integrity %d. Reason: %s'):format(
            playerName(player), player.PlayerData.citizenid or '?', state.value, reason
        ))
    end
end

local function flag(src, action)
    src = tonumber(src)
    if not src or src <= 0 then return false end
    local player = getPlayer(src)
    if not player then return false end
    -- FiveM Project: apply integrity loss for any LEO, including off duty.
    if not playerIsLeo(player) then return false end

    action = tostring(action or 'unknown')
    local cost = tonumber(Config.Cost and Config.Cost[action]) or tonumber(Config.DefaultCost) or 15
    if cost < 0 then cost = 0 end

    local state = readState(player)
    local now = os.time()
    local before = state.value
    state.value = clamp(state.value - cost)
    state.lastOffense = now
    state.lastCrime = now
    state.lastRecover = now
    writeState(player, state)

    local name = playerName(player)
    print(('[fp_dirtycop] %s (%s, id %s, %s) flagged for %s (-%d). Integrity %d -> %d.'):format(
        name,
        player.PlayerData.citizenid or '?',
        tostring(src),
        jobLabel(player.PlayerData.job),
        action,
        cost,
        before,
        state.value
    ))

    -- FiveM Project: always tell the officer. Threshold warns only start below 60, so the first hits were silent.
    notify(src, ('Internal Affairs recorded this activity (%s, %s). Your police integrity dropped by %d (now %d).'):format(
        (action or 'unknown'):gsub('_', ' '),
        onDuty(player.PlayerData.job) and 'on duty' or 'off duty',
        before - state.value,
        state.value
    ), 'error', 8000)

    pingBosses(name, src)
    applyThresholds(player, state, action)
    return true
end

-- FiveM Project: the old 10-minute 'recent crime' requirement was removed (hasRecentCrime). Integrity loss no longer needs it.

local function markCrime(src)
    src = tonumber(src)
    if not src or src <= 0 then return end
    local player = getPlayer(src)
    if not player or not playerIsLeo(player) then return end
    local state = readState(player)
    state.lastCrime = os.time()
    writeState(player, state)
end

-- FiveM Project: off-duty LEO caught by police.
-- Normal case: lose integrity (Config.CaughtCost), keep the job.
-- Major crime (killed an NPC while off duty, then caught within Config.CaughtWindowSeconds): fired.
local caughtLock = {}
local npcKillAt = {} -- [citizenid] = os.time() of the last NPC kill made while off duty

local function recentNpcKill(cid, now)
    local at = cid and npcKillAt[cid]
    if not at then return false end
    local window = Config.CaughtWindowSeconds or 600
    return window > 0 and (now - at) <= window
end

local function fireIfCaught(src, reason, message)
    src = tonumber(src)
    if not src or src <= 0 then return false end
    local player = getPlayer(src)
    if not player then return false end
    local job = player.PlayerData.job
    if not playerIsLeo(player) then return false end
    if onDuty(job) then return false end

    local cid = player.PlayerData.citizenid or ('src:' .. tostring(src))
    local now = os.time()
    local state = readState(player)

    -- Major crime: killed an NPC, now caught by police -> fired.
    if recentNpcKill(cid, now) then
        npcKillAt[cid] = nil
        caughtLock[cid] = nil
        firePlayer(player, state, reason .. ' (major crime: killed an NPC)',
            'You killed someone and were caught by police while off duty. You have been dismissed from the department and cannot be rehired for ' .. tostring(Config.RehireHours or 24) .. ' hours.')
        return true
    end

    local nowTick = GetGameTimer()
    local lockMs = (tonumber(Config.CaughtLockSeconds) or 120) * 1000
    if caughtLock[cid] and (nowTick - caughtLock[cid]) < lockMs then
        return false
    end
    caughtLock[cid] = nowTick

    -- Everything else: integrity loss only.
    local cost = tonumber(Config.CaughtCost) or tonumber(Config.DefaultCost) or 15
    if cost < 0 then cost = 0 end
    local before = state.value
    state.value = clamp(state.value - cost)
    state.lastOffense = now
    state.lastCrime = now
    state.lastRecover = now
    writeState(player, state)

    local name = playerName(player)
    notify(src, ('%s Your police integrity dropped by %d (now %d).'):format(
        message or 'You were caught by police while off duty.', before - state.value, state.value), 'error', 9000)
    print(('[fp_dirtycop] %s (%s, id %s, %s) caught by police off duty (%s) (-%d). Integrity %d -> %d.'):format(
        name, player.PlayerData.citizenid or '?', tostring(src), jobLabel(job), reason, before - state.value, before, state.value
    ))
    pingBosses(name, src)
    applyThresholds(player, state, reason)
    return true
end

local killedMsg = 'You were killed by police while off duty.'
local arrestedMsg = 'You were arrested while off duty.'
local caughtMsg = 'You were caught by police while off duty.'

-- FiveM Project: client reports a fatal hit on an NPC (any non-player human ped) made by this player.
-- Only counted while the character is an off-duty LEO. Used for the major-crime exception above.
RegisterNetEvent('fp_dirtycop:server:npcKill', function()
    local src = source
    local player = getPlayer(src)
    if not player or not playerIsLeo(player) then return end
    local job = player.PlayerData.job
    if onDuty(job) then
        -- On-duty officers may use force; this is not a dirty-cop offense.
        print(('[fp_dirtycop] %s (%s) killed an NPC while on duty (ignored). onduty=%s'):format(
            playerName(player), player.PlayerData.citizenid or '?', tostring(job and job.onduty)
        ))
        return
    end
    local cid = player.PlayerData.citizenid
    if not cid then return end
    local already = npcKillAt[cid]
    npcKillAt[cid] = os.time()
    print(('[fp_dirtycop] %s (%s) killed an NPC while off duty (major crime window opened). onduty=%s'):format(
        playerName(player), cid, tostring(job and job.onduty)
    ))
    -- FiveM Project: the window used to open with only a server log, so the player saw nothing.
    if not already then
        notify(src, 'You killed someone while off duty. If the police catch you, you will be dismissed from the department.', 'error', 9000)
    end
end)

-- FiveM Project: a player killed a player cop -> the killer goes on the Most Wanted board (fp_wanted).
local copKillLock = {}

local function postCopKiller(victimSrc, killerSrc)
    local cfg = Config.WantedOnCopKill
    if type(cfg) ~= 'table' or not cfg.Enabled then return end
    victimSrc, killerSrc = tonumber(victimSrc), tonumber(killerSrc)
    if not victimSrc or not killerSrc or victimSrc <= 0 or killerSrc <= 0 or victimSrc == killerSrc then return end
    local victim, killer = getPlayer(victimSrc), getPlayer(killerSrc)
    if not victim or not killer then return end

    local vjob = victim.PlayerData.job
    if not isLeo(vjob) then return end
    if cfg.RequireOnDuty ~= false and not onDuty(vjob) then return end
    local kjob = killer.PlayerData.job
    if cfg.ExemptOnDutyKillers ~= false and isLeo(kjob) and onDuty(kjob) then return end

    local maxDist = tonumber(cfg.MaxDistance) or 0
    if maxDist > 0 then
        local vp, kp = GetPlayerPed(victimSrc), GetPlayerPed(killerSrc)
        if vp and vp ~= 0 and kp and kp ~= 0 and #(GetEntityCoords(vp) - GetEntityCoords(kp)) > maxDist then
            return
        end
    end

    local kcid, vcid = killer.PlayerData.citizenid, victim.PlayerData.citizenid
    if not kcid or not vcid then return end
    local key = kcid .. ':' .. vcid
    local nowTick = GetGameTimer()
    if copKillLock[key] and (nowTick - copKillLock[key]) < ((tonumber(cfg.LockSeconds) or 120) * 1000) then return end
    copKillLock[key] = nowTick

    if GetResourceState('fp_wanted') ~= 'started' then
        print('[fp_dirtycop] cop killer not posted: fp_wanted is not started.')
        return
    end
    local ok, posted, msg = pcall(function()
        return exports.fp_wanted:PostPlayerWanted(kcid, cfg.Reason or 'Killed a police officer')
    end)
    print(('[fp_dirtycop] %s (%s) killed police officer %s (%s): Most Wanted post %s%s'):format(
        playerName(killer), kcid, playerName(victim), vcid,
        (ok and posted) and 'created' or 'not created',
        (ok and msg) and (' (' .. tostring(msg) .. ')') or (ok and '' or (' (error: ' .. tostring(posted) .. ')'))
    ))
end

-- FiveM Project: killed by a player LEO or an AI cop (client classified the killer).
RegisterNetEvent('fp_dirtycop:server:killedByPolice', function(kind, killerId)
    local src = source
    kind = tostring(kind or '')
    if kind == 'player' then
        killerId = tonumber(killerId)
        if not killerId or killerId <= 0 or killerId == src then return end
        -- Victim is a cop killed by a player: the killer becomes wanted. The victim is not penalized here.
        postCopKiller(src, killerId)
        local killer = getPlayer(killerId)
        if not killer or not playerIsLeo(killer) then return end
        fireIfCaught(src, 'killed by officer ' .. (killer.PlayerData.citizenid or tostring(killerId)), killedMsg)
    elseif kind == 'aicop' then
        fireIfCaught(src, 'killed by AI police', killedMsg)
    end
end)

RegisterNetEvent('fp_dirtycop:server:cuffedBy', function(cufferId)
    local src = source
    cufferId = tonumber(cufferId)
    if not cufferId or cufferId <= 0 or cufferId == src then return end
    local cuffer = getPlayer(cufferId)
    if not cuffer or not playerIsLeo(cuffer) then return end
    fireIfCaught(src, 'cuffed by officer ' .. (cuffer.PlayerData.citizenid or tostring(cufferId)), arrestedMsg)
end)

RegisterNetEvent('fp_dirtycop:server:caughtByAi', function()
    local src = source
    fireIfCaught(src, 'caught by AI police', caughtMsg)
end)

-- FiveM Project: official jail (qbx_police or xt-prison both use this event).
AddEventHandler('police:server:JailPlayer', function(targetSrc, _)
    local copSrc = source
    targetSrc = tonumber(targetSrc)
    if not targetSrc or targetSrc <= 0 then return end
    if copSrc and tonumber(copSrc) and tonumber(copSrc) > 0 then
        local cop = getPlayer(copSrc)
        if not cop or not playerIsLeo(cop) then return end
    end
    fireIfCaught(targetSrc, 'jailed by police', arrestedMsg)
end)

-- Record a crime/wanted report so the 10-minute window is set even if Award was skipped.
-- FiveM Project: RegisterNetEvent (was AddEventHandler) so client-triggered dispatch alerts are accepted ('not safe for net' fix).
RegisterNetEvent('ps-dispatch:server:notify', function()
    markCrime(source)
end)

local function recoverOne(player)
    if not player or not isLeo(player.PlayerData.job) then return end
    local state = readState(player)
    applyRecovery(player, state)
end

AddEventHandler('QBCore:Server:PlayerLoaded', function(player)
    if type(player) == 'table' and player.PlayerData then
        recoverOne(player)
    end
end)

AddEventHandler('QBCore:Server:OnJobUpdate', function(src, job)
    if applyingJob then return end
    src = tonumber(src)
    if not src or src <= 0 then return end
    local player = getPlayer(src)
    if not player then return end

    if isLeo(job) then
        local state = readState(player)
        local now = os.time()
        if state.rehireAt and state.rehireAt > now then
            local left = math.ceil((state.rehireAt - now) / 3600)
            if left < 1 then left = 1 end
            applyingJob = true
            player.Functions.SetJob('unemployed', 0)
            applyingJob = false
            notify(src, ('You cannot return to police work yet. Try again in about %d hour(s).'):format(left), 'error', 8000)
            print(('[fp_dirtycop] Blocked rehire of %s (%s) until %s.'):format(
                playerName(player),
                player.PlayerData.citizenid or '?',
                os.date('%Y-%m-%d %H:%M:%S', state.rehireAt)
            ))
            return
        end
        recoverOne(player)
    end
end)

CreateThread(function()
    while true do
        Wait(Config.RecoverTickMs or 60000)
        local online = exports.qbx_core:GetQBPlayers() or {}
        for _, player in pairs(online) do
            recoverOne(player)
        end
    end
end)

local function resolvePlayer(raw)
    local id = tonumber(raw)
    if not id then return nil end
    return getPlayer(id), id
end

local function resolveOnlineOrOffline(raw)
    raw = tostring(raw or ''):gsub('^%s+', ''):gsub('%s+$', '')
    if raw == '' then return nil end
    local id = tonumber(raw)
    if id then
        local p = getPlayer(id)
        if p then return p, tostring(id), false, p.PlayerData.citizenid end
    end
    local online = exports.qbx_core:GetPlayerByCitizenId(raw)
    if online then
        return online, tostring(online.PlayerData.source), false, online.PlayerData.citizenid
    end
    local offline = exports.qbx_core:GetOfflinePlayer(raw)
    if offline and offline.PlayerData then
        return offline, raw, true, offline.PlayerData.citizenid or raw
    end
    return nil
end

RegisterCommand('integrity', function(source, args)
    if not isAdmin(source) then return end
    local target, id
    if args[1] and args[1] ~= '' then
        target, id = resolvePlayer(args[1])
        if not target then
            notify(source, 'No player with that server ID is online.', 'error')
            return
        end
    else
        if source == 0 then
            print('[fp_dirtycop] Usage: integrity [id]')
            return
        end
        target, id = getPlayer(source), source
        if not target then
            notify(source, 'Could not find your player.', 'error')
            return
        end
    end
    local state = readState(target)
    applyRecovery(target, state)
    state = readState(target)
    local rehire = ''
    if state.rehireAt and state.rehireAt > os.time() then
        rehire = (', rehire blocked until %s'):format(os.date('%Y-%m-%d %H:%M:%S', state.rehireAt))
    end
    local msg = ('%s (id %s): integrity %d/100%s'):format(playerName(target), tostring(id), state.value, rehire)
    notify(source, msg, 'inform')
    if source ~= 0 then
        print(('[fp_dirtycop] /integrity %s'):format(msg))
    end
end, false)

RegisterCommand('setintegrity', function(source, args)
    if not isAdmin(source) then return end
    local target, id = resolvePlayer(args[1])
    local n = tonumber(args[2])
    if not target or n == nil then
        notify(source, 'Usage: /setintegrity [id] [0-100]', 'error')
        return
    end
    local state = readState(target)
    local before = state.value
    state.value = clamp(n)
    if state.value >= (Config.Max or 100) then
        state.warned = false
        state.demoted = false
        state.rehireAt = 0
        state.lastOffense = 0
        state.lastRecover = os.time()
    elseif state.value >= (Config.WarnBelow or 60) then
        state.warned = false
        if state.value >= (Config.DemoteBelow or 40) then
            state.demoted = false
        end
    end
    writeState(target, state)
    local msg = ('Set %s (id %s) integrity %d -> %d.'):format(playerName(target), tostring(id), before, state.value)
    notify(source, msg, 'success')
    print(('[fp_dirtycop] %s (admin id %s)'):format(msg, tostring(source)))
    if isLeo(target.PlayerData.job) then
        applyThresholds(target, state, 'admin set')
    end
end, false)

RegisterCommand('clearrehire', function(source, args)
    if not isAdmin(source) then return end
    if not args[1] or args[1] == '' then
        notify(source, 'Usage: /clearrehire [id or citizenid]', 'error')
        return
    end
    local target, label, offline, citizenid = resolveOnlineOrOffline(args[1])
    if not target then
        notify(source, 'No player found with that server ID or citizenid.', 'error')
        return
    end
    local state = readState(target)
    local hadBan = state.rehireAt and state.rehireAt > os.time()
    state.rehireAt = 0
    if offline then
        writeStateByCitizenId(citizenid, state)
    else
        writeState(target, state)
    end
    local who = playerName(target)
    local msg
    if hadBan then
        msg = ('Cleared the rehire ban for %s (%s)%s.'):format(who, citizenid or label, offline and ' (offline)' or '')
    else
        msg = ('%s (%s) did not have an active rehire ban%s.'):format(who, citizenid or label, offline and ' (offline)' or '')
    end
    notify(source, msg, 'success')
    if not offline and target.PlayerData and target.PlayerData.source then
        notify(target.PlayerData.source, 'An admin cleared your police rehire ban. You can be hired again.', 'success')
    end
    print(('[fp_dirtycop] /clearrehire by %s: %s'):format(tostring(source), msg))
end, false)

exports('flag', flag)
AddEventHandler('fp_dirtycop:flag', flag)
