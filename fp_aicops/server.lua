-- FiveM Project: fp_aicops server
-- Counts on-duty police and publishes GlobalState.fp_aicops_active.
-- Gives wanted stars when ps-dispatch receives a crime alert from a player,
-- or when another resource calls exports.fp_aicops:ReportCrime(src, 'lab').

local override = nil   -- nil = automatic, true/false = forced by /aicops (until restart)
local lastCount = 0
local recent = {}

local function debug(...)
    if Config.Debug then print('[fp_aicops]', ...) end
end

local function dutyCount()
    local ok, n = pcall(function() return exports.qbx_core:GetDutyCountType(Config.PoliceJobType) end)
    return ok and tonumber(n) or 0
end

local function refresh()
    lastCount = dutyCount()
    local active
    if not Config.Enabled then
        active = false
    elseif override ~= nil then
        active = override
    else
        active = lastCount <= Config.MaxRealCops
    end
    if GlobalState.fp_aicops_active ~= active then
        GlobalState.fp_aicops_active = active
        print(('[fp_aicops] AI cops %s (%d police on duty)'):format(active and 'ON' or 'OFF', lastCount))
    end
end

CreateThread(function()
    while true do
        refresh()
        Wait(Config.CheckInterval * 1000)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then GlobalState.fp_aicops_active = false end
end)

local function isOnDutyCop(src)
    local player = exports.qbx_core:GetPlayer(src)
    local job = player and player.PlayerData and player.PlayerData.job
    return job ~= nil and job.type == Config.PoliceJobType and job.onduty == true
end

local function reportCrime(src, crime)
    src = tonumber(src)
    if not src or src <= 0 or GlobalState.fp_aicops_active ~= true then return false end
    local stars = Config.Stars[crime]
    if not stars then return false end
    if isOnDutyCop(src) then return false end

    -- FiveM Project: don't give stars to a downed/dead player
    local player = exports.qbx_core:GetPlayer(src)
    local meta = player and player.PlayerData and player.PlayerData.metadata
    if meta and (meta.isdead == true or meta.inlaststand == true) then return false end

    local key = src .. ':' .. crime
    local now = os.time()
    if recent[key] and now - recent[key] < Config.Cooldown then return false end
    recent[key] = now

    stars = math.max(1, math.min(5, math.floor(stars)))
    debug(('%s -> %s (%d stars)'):format(src, crime, stars))
    TriggerClientEvent('fp_aicops:client:wanted', src, stars)
    return true
end

exports('ReportCrime', reportCrime)
exports('IsActive', function() return GlobalState.fp_aicops_active == true end)

-- Central hook: every ps-dispatch preset or custom alert raised from a
-- player's client (fp_dispatch_bridge, store robbery, car theft, shootings)
-- arrives here with that player as the source.
RegisterNetEvent('ps-dispatch:server:notify', function(data)
    local src = source
    if type(data) ~= 'table' or type(data.codeName) ~= 'string' then return end
    local crime = Config.CodeMap[data.codeName]
    if crime then reportCrime(src, crime) end
end)

AddEventHandler('playerDropped', function()
    local prefix = tostring(source) .. ':'
    for key in pairs(recent) do
        if key:sub(1, #prefix) == prefix then recent[key] = nil end
    end
end)

-- /aicops            show status
-- /aicops on|off     force on or off until the next restart
-- /aicops auto       back to automatic (police count)
-- /aicops test 3     give yourself 3 stars (needs AI cops ON)
lib.addCommand('aicops', {
    help = 'AI cops: status, on, off, auto, or test [stars]',
    params = {
        { name = 'mode', type = 'string', optional = true },
        { name = 'stars', type = 'number', optional = true },
    },
    restricted = 'group.admin',
}, function(src, args)
    local mode = args.mode and args.mode:lower()
    if mode == 'on' then override = true
    elseif mode == 'off' then override = false
    elseif mode == 'auto' then override = nil
    elseif mode == 'test' then
        refresh()
        if GlobalState.fp_aicops_active ~= true then
            TriggerClientEvent('ox_lib:notify', src, { description = 'AI cops are OFF right now.', type = 'error' })
            return
        end
        local stars = math.max(1, math.min(5, math.floor(args.stars or 2)))
        TriggerClientEvent('fp_aicops:client:wanted', src, stars)
        return
    end
    refresh()
    local msg = ('AI cops %s | %d police on duty | mode: %s%s'):format(
        GlobalState.fp_aicops_active and 'ON' or 'OFF', lastCount,
        override == nil and 'auto' or (override and 'forced on' or 'forced off'),
        Config.Enabled and '' or ' (disabled in config)')
    if src > 0 then
        TriggerClientEvent('ox_lib:notify', src, { description = msg, type = 'inform' })
    else
        print('[fp_aicops] ' .. msg)
    end
end)
