-- FiveM Project: fp_trafficstop - drunk / nervous checks (officer side)
-- Adds three third-eye options on a stopped car or driver: Observe,
-- Check eyes, Breathalyzer. The server decides every answer.

local duiBusy = false

local function dNotify(msg, typ)
    lib.notify({ title = 'Traffic Stop', description = msg, type = typ or 'inform' })
end

local function dOnDuty()
    local job = QBX and QBX.PlayerData and QBX.PlayerData.job
    return job ~= nil and job.type == Config.PoliceJobType and job.onduty == true
end

local DUI_STATES = { stopped = true, outside = true, surrender = true, arrested = true }

local function dCanUse(entity)
    if duiBusy or not dOnDuty() or IsPedInAnyVehicle(cache.ped, false) then return false end
    if not DoesEntityExist(entity) then return false end
    local st = Entity(entity).state.fpStop
    if not st or not DUI_STATES[st.b] then return false end
    -- a driver still sitting in the car is checked through the car's options
    if GetEntityType(entity) == 1 and IsPedInAnyVehicle(entity, false) then return false end
    return true
end

local function dCheck(entity, check, label, ms, anim)
    local st = Entity(entity).state.fpStop
    if not st then return end
    duiBusy = true
    local done = lib.progressBar({
        duration = ms, label = label, canCancel = true, useWhileDead = false,
        disable = { move = true, car = true, combat = true }, anim = anim,
    })
    if not done then duiBusy = false return end
    local ok, result = lib.callback.await('fp_trafficstop:server:dui', false, st.id, check)
    duiBusy = false
    if not ok then return dNotify(result or 'You can\'t do that right now.', 'error') end
    return result
end

local function observe(entity)
    local text = dCheck(entity, 'observe', 'Observing the driver...', 2000)
    if text then lib.alertDialog({ header = 'Observation', content = text, centered = true }) end
end

local function eyes(entity)
    local bloodshot = dCheck(entity, 'eyes', 'Checking their eyes...', 3000,
        { dict = 'amb@code_human_police_investigate@idle_b', clip = 'idle_f', flag = 49 })
    if bloodshot == nil then return end
    lib.alertDialog({
        header = 'Eye check',
        content = bloodshot and '**Bloodshot, glassy eyes.**' or 'Eyes look clear. Not bloodshot.',
        centered = true,
    })
end

local function breath(entity)
    local r = dCheck(entity, 'breath', 'Breathalyzer test...', 5000,
        { dict = 'amb@code_human_police_investigate@idle_b', clip = 'idle_f', flag = 49 })
    if not r then return end
    lib.alertDialog({
        header = 'Breathalyzer',
        content = ('**BAC:** %.2f  \n**Legal limit:** %.2f  \n%s'):format(
            r.bac, r.limit, r.over and '**OVER THE LIMIT. DUI.**' or 'Under the limit.'),
        centered = true,
    })
end

local function run(fn)
    return function(data) CreateThread(function() fn(data.entity) end) end
end

local function duiOptions(prefix)
    return {
        { name = prefix .. 'observe', icon = 'fas fa-eye', label = 'Observe driver', distance = 3.0,
          canInteract = dCanUse, onSelect = run(observe) },
        { name = prefix .. 'eyes', icon = 'fas fa-eye-low-vision', label = 'Check eyes', distance = 2.5,
          canInteract = dCanUse, onSelect = run(eyes) },
        { name = prefix .. 'breath', icon = 'fas fa-wind', label = 'Breathalyzer', distance = 2.5,
          canInteract = dCanUse, onSelect = run(breath) },
    }
end

local vehOpts, pedOpts = duiOptions('fp_ts_dui_veh_'), duiOptions('fp_ts_dui_ped_')
local vehNames, pedNames = {}, {}
for _, o in ipairs(vehOpts) do vehNames[#vehNames + 1] = o.name end
for _, o in ipairs(pedOpts) do pedNames[#pedNames + 1] = o.name end
exports.ox_target:addGlobalVehicle(vehOpts)
exports.ox_target:addGlobalPed(pedOpts)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    exports.ox_target:removeGlobalVehicle(vehNames)
    exports.ox_target:removeGlobalPed(pedNames)
end)