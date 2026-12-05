-- FiveM Project: heist scene lockout (client)
local lockouts = {} -- heistId -> { label, coords, radius, expires }
local showingUi = false
local notified = {}

local function hideUi()
    if showingUi then
        lib.hideTextUI()
        showingUi = false
    end
end

local function formatRemain(seconds)
    if seconds < 0 then seconds = 0 end
    local minutes = math.floor(seconds / 60)
    local secs = seconds % 60
    return ('%d:%02d'):format(minutes, secs)
end

local function nearestPoint(coordsList, pos)
    local best, bestDist
    for i = 1, #coordsList do
        local c = coordsList[i]
        local dist = #(pos - c)
        if not bestDist or dist < bestDist then
            best, bestDist = c, dist
        end
    end
    return best, bestDist
end

local function pruneExpired()
    local now = os.time()
    for heistId, lockout in pairs(lockouts) do
        if lockout.expires <= now then
            lockouts[heistId] = nil
            notified[heistId] = nil
        end
    end
end

local function pushOut(entity, fromCoords, force)
    local pos = GetEntityCoords(entity)
    local flat = vector3(pos.x - fromCoords.x, pos.y - fromCoords.y, 0.0)
    local dist = #flat
    local dir
    if dist < 0.25 then
        dir = vector3(1.0, 0.0, 0.0)
    else
        dir = flat / dist
    end
    local vel = GetEntityVelocity(entity)
    SetEntityVelocity(entity, dir.x * force, dir.y * force, vel.z)
end

RegisterNetEvent('fp_copheist:client:lockout', function(data)
    if type(data) ~= 'table' or not data.heistId or not data.expires then return end
    local coords = {}
    if type(data.coords) == 'table' then
        for i = 1, #data.coords do
            local c = data.coords[i]
            if c and c.x then
                coords[#coords + 1] = vec3(c.x, c.y, c.z)
            end
        end
    end
    if #coords == 0 then return end
    lockouts[data.heistId] = {
        label = data.label or 'the heist',
        coords = coords,
        radius = tonumber(data.radius) or Config.Radius,
        expires = tonumber(data.expires) or 0,
    }
    notified[data.heistId] = nil
end)

RegisterNetEvent('fp_copheist:client:clearLockout', function(heistId)
    if heistId then
        lockouts[heistId] = nil
        notified[heistId] = nil
    else
        lockouts = {}
        notified = {}
    end
    if not next(lockouts) then
        hideUi()
    end
end)

CreateThread(function()
    while true do
        pruneExpired()
        local closest, closestDist, closestId, closestLock
        local ped = cache.ped
        local pos = GetEntityCoords(ped)
        local now = os.time()
        local warnExtra = Config.WarnExtra or 8.0

        for heistId, lockout in pairs(lockouts) do
            if lockout.expires > now then
                local point, dist = nearestPoint(lockout.coords, pos)
                if point and (not closestDist or dist < closestDist) then
                    closest, closestDist, closestId, closestLock = point, dist, heistId, lockout
                end
            end
        end

        if closest and closestLock then
            local remain = closestLock.expires - now
            local radius = closestLock.radius
            if closestDist <= radius + warnExtra then
                local text = ('Scene lockout: %s — %s left'):format(closestLock.label, formatRemain(remain))
                lib.showTextUI(text, { position = 'left-center' })
                showingUi = true
            elseif showingUi then
                hideUi()
            end

            if closestDist <= radius then
                if not notified[closestId] then
                    notified[closestId] = true
                    exports.qbx_core:Notify(
                        ('You cannot return to %s for %s.'):format(closestLock.label, formatRemain(remain)),
                        'error'
                    )
                end
                local entity = (cache.vehicle and cache.vehicle ~= 0) and cache.vehicle or ped
                pushOut(entity, closest, Config.PushForce or 3.5)
                Wait(0)
            else
                Wait(200)
            end
        else
            hideUi()
            Wait(500)
        end
    end
end)
