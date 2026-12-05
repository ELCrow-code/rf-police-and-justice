-- FiveM Project: /rings server-wide toggle
local function fpRingsOn()
    return GlobalState.fpRings ~= false
end

-- FiveM Project: Courthouse teleport doors (same style as fp_casino)
local busy = false

local function teleport(dest)
    if busy then return end
    busy = true
    local ped = cache.ped
    DoScreenFadeOut(400)
    while not IsScreenFadedOut() do Wait(10) end
    -- Exact Z: the interior is underground. GetGroundZFor_3dCoord can hit the
    -- street ~70 m above and pull the player out of the courtroom.
    RequestCollisionAtCoord(dest.coords.x, dest.coords.y, dest.coords.z)
    SetEntityCoords(ped, dest.coords.x, dest.coords.y, dest.coords.z, false, false, false, false)
    SetEntityHeading(ped, dest.heading)
    local timeout = GetGameTimer() + 3000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < timeout do Wait(50) end
    Wait(250)
    DoScreenFadeIn(400)
    busy = false
end

local function addDoor(name, at, label, icon, dest)
    exports.ox_target:addSphereZone({
        name = name,
        coords = at.coords,
        radius = Config.TargetRadius,
        drawSprite = true,
        options = {
            {
                name = name,
                icon = icon,
                label = label,
                distance = 2.5,
                onSelect = function() teleport(dest) end,
            },
        },
    })
end

CreateThread(function()
    addDoor('fp_court_enter', Config.Outside, 'Enter Courthouse', 'fa-solid fa-door-open', Config.Inside)
    addDoor('fp_court_exit', Config.Inside, 'Leave Courthouse', 'fa-solid fa-door-closed', Config.Outside)

    local b = AddBlipForCoord(Config.Outside.coords.x, Config.Outside.coords.y, Config.Outside.coords.z)
    SetBlipSprite(b, Config.Blip.sprite)
    SetBlipColour(b, Config.Blip.color)
    SetBlipScale(b, Config.Blip.scale)
    SetBlipAsShortRange(b, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(Config.Blip.label)
    EndTextCommandSetBlipName(b)
end)

if Config.Marker then
    CreateThread(function()
        while true do
            local sleep = 1000
            local pos = GetEntityCoords(cache.ped)
            for _, at in ipairs({ Config.Outside, Config.Inside }) do
                if #(pos - at.coords) < 15.0 then
                    sleep = 0
                    if fpRingsOn() then DrawMarker(1, at.coords.x, at.coords.y, at.coords.z - 0.98, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 0.3, 240, 200, 40, 120, false, false, 2, false, nil, nil, false) end
                end
            end
            Wait(sleep)
        end
    end)
end
