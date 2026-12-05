-- FiveM Project: /rings server-wide toggle
local function fpRingsOn()
    return GlobalState.fpRings ~= false
end

-- FiveM Project: DNA lab computer at Mission Row PD (ox_target + analysis)

local zoneIds = {}

local function isAllowed()
    if GetResourceState('qbx_core') ~= 'started' then return false end
    local data = exports.qbx_core:GetPlayerData()
    if not data or not data.job then return false end
    if Config.RequireOnDuty and not data.job.onduty then return false end
    local types = Config.Jobs and Config.Jobs.types
    if types then
        for i = 1, #types do
            if data.job.type == types[i] then return true end
        end
    end
    local names = Config.Jobs and Config.Jobs.names
    if names then
        for i = 1, #names do
            if data.job.name == names[i] then return true end
        end
    end
    return false
end

local function nearALab()
    local pos = GetEntityCoords(cache.ped)
    local labs = Config.Labs or {}
    local maxDist = Config.MaxDistance or 4.0
    for i = 1, #labs do
        if #(pos - labs[i].coords) <= maxDist then
            return true
        end
    end
    return false
end

local function showResult(result)
    if not result then
        exports.qbx_core:Notify('The lab did not return a result.', 'error')
        return
    end
    if result.notify then
        exports.qbx_core:Notify(result.notify, result.notifyType or 'inform')
    end
    if result.header and result.content then
        lib.alertDialog({
            header = result.header,
            content = result.content,
            centered = true,
            cancel = false,
            labels = { confirm = 'Close' },
        })
    end
end

local function runAnalysis(slot)
    if not nearALab() then
        exports.qbx_core:Notify('You need to be at the DNA lab computer.', 'error')
        return
    end

    local ok = lib.progressBar({
        duration = Config.AnalyzeTime or 8000,
        label = 'Analyzing evidence...',
        canCancel = true,
        disable = { move = true, car = true, combat = true },
        anim = {
            dict = 'anim@heists@prison_heiststation@cop_reactions',
            clip = 'cop_b_idle',
        },
    })

    if not ok then
        exports.qbx_core:Notify('Analysis cancelled.', 'error')
        return
    end

    local result = lib.callback.await('fp_dnalab:analyze', false, slot)
    showResult(result)
end

local function openLab()
    if not isAllowed() then
        exports.qbx_core:Notify('On-duty police only.', 'error')
        return
    end
    if not nearALab() then
        exports.qbx_core:Notify('You need to be at the DNA lab computer.', 'error')
        return
    end

    local bags = lib.callback.await('fp_dnalab:getEvidence', false)
    if not bags or #bags == 0 then
        exports.qbx_core:Notify('You have no filled evidence bags to analyze. Put one in your inventory first.', 'error')
        return
    end

    local options = {}
    for i = 1, #bags do
        local bag = bags[i]
        local icon = 'fa-solid fa-bag-shopping'
        if bag.kind == 'dna' then
            icon = 'fa-solid fa-dna'
        elseif bag.kind == 'fingerprint' then
            icon = 'fa-solid fa-fingerprint'
        elseif bag.kind == 'casing' then
            icon = 'fa-solid fa-bullet'
        end

        local option = {
            title = bag.title,
            description = bag.subtitle,
            icon = icon,
        }

        if bag.analyzable then
            local slot = bag.slot
            option.onSelect = function()
                runAnalysis(slot)
            end
        else
            option.disabled = true
        end

        options[#options + 1] = option
    end

    lib.registerContext({
        id = 'fp_dnalab_bags',
        title = 'DNA Laboratory',
        options = options,
    })
    lib.showContext('fp_dnalab_bags')
end

local function registerZones()
    for i = 1, #zoneIds do
        exports.ox_target:removeZone(zoneIds[i])
    end
    zoneIds = {}

    local labs = Config.Labs or {}
    for i = 1, #labs do
        local lab = labs[i]
        local id = exports.ox_target:addBoxZone({
            coords = lab.coords,
            size = lab.size or vec3(1.6, 1.4, 1.2),
            rotation = lab.rotation or 0.0,
            debug = Config.Debug == true,
            options = {
                {
                    name = 'fp_dnalab_' .. (lab.id or tostring(i)),
                    icon = 'fa-solid fa-dna',
                    label = 'Analyze DNA Evidence',
                    distance = 2.0,
                    canInteract = isAllowed,
                    onSelect = openLab,
                },
            },
        })
        zoneIds[#zoneIds + 1] = id
    end
end

CreateThread(function()
    while GetResourceState('ox_target') ~= 'started' do
        Wait(100)
    end
    registerZones()
end)

CreateThread(function()
    while true do
        local sleep = 1000
        if Config.Marker and isAllowed() then
            local pos = GetEntityCoords(cache.ped)
            local labs = Config.Labs or {}
            for i = 1, #labs do
                local coords = labs[i].coords
                local dist = #(pos - coords)
                if dist < 25.0 then
                    sleep = 0
                    if fpRingsOn() then -- FiveM Project: /rings
                    DrawMarker(
                        27,
                        -- FiveM Project: sit the floor ring on the ground (lab coords are standing height)
                        coords.x, coords.y, coords.z - 0.98,
                        0.0, 0.0, 0.0,
                        0.0, 0.0, 0.0,
                        1.1, 1.1, 0.15,
                        50, 130, 230, 150,
                        false, false, 2, false, nil, nil, false
                    )
                    DrawMarker(
                        2,
                        coords.x, coords.y, coords.z + 0.45,
                        0.0, 0.0, 0.0,
                        0.0, 0.0, 0.0,
                        0.2, 0.2, 0.15,
                        50, 130, 230, 180,
                        false, true, 2, false, nil, nil, false
                    )
                    end
                end
            end
        end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for i = 1, #zoneIds do
        exports.ox_target:removeZone(zoneIds[i])
    end
    zoneIds = {}
end)
