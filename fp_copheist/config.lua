-- FiveM Project: on-duty cop heist scene lockout
-- Edit this file, then restart the server (or ensure fp_copheist) to apply.
-- Times are in seconds. Distances are in meters.
-- This is not a money penalty. Cops keep their usual death and respawn rules.

Config = {}

-- How long the cop cannot return after being revived or respawning.
Config.LockoutSeconds = 30 -- 3 minutes -- FiveM Project: solo test (was 180)

-- How close they can get to the heist before being eased back.
Config.Radius = 100.0

-- Gentle outward speed (meters per second) used to ease them back.
-- They are not teleported and not killed.
Config.PushForce = 3.5

-- Extra meters outside the radius where the countdown is shown.
Config.WarnExtra = 8.0

-- If a Fleeca/Paleto/Pacific alarm is tripped but the vault is never
-- opened, treat the scene as inactive after this many minutes.
Config.AlarmOnlyMinutes = 2 -- FiveM Project: solo test (was 20)

-- Safety net if a heist never sends its official "ended" event.
Config.MaxActiveMinutes = 120

Config.Heists = {
    -- Six Fleeca banks from qbx_bankrobbery config.shared smallBanks.
    -- The first label in that file is "Lol"; this is the Alta Street branch.
    {
        id = 'fleeca_1',
        label = 'Alta Street Fleeca',
        group = 'fleeca',
        bankId = 1,
        coords = { vec3(311.15, -284.49, 54.16) },
    },
    {
        id = 'fleeca_2',
        label = 'Legion Square Fleeca',
        group = 'fleeca',
        bankId = 2,
        coords = { vec3(146.92, -1046.11, 29.36) },
    },
    {
        id = 'fleeca_3',
        label = 'Hawick Avenue Fleeca',
        group = 'fleeca',
        bankId = 3,
        coords = { vec3(-353.82, -55.37, 49.03) },
    },
    {
        id = 'fleeca_4',
        label = 'Del Perro Boulevard Fleeca',
        group = 'fleeca',
        bankId = 4,
        coords = { vec3(-1210.77, -336.57, 37.78) },
    },
    {
        id = 'fleeca_5',
        label = 'Great Ocean Highway Fleeca',
        group = 'fleeca',
        bankId = 5,
        coords = { vec3(-2956.55, 481.74, 15.69) },
    },
    {
        id = 'fleeca_6',
        label = 'Route 68 Fleeca',
        group = 'fleeca',
        bankId = 6,
        coords = { vec3(1175.96, 2712.87, 38.09) },
    },
    {
        id = 'paleto',
        label = 'Paleto Bay Bank',
        group = 'paleto',
        bankId = 'paleto',
        coords = { vec3(-105.61, 6472.03, 31.62) },
    },
    {
        id = 'pacific',
        label = 'Pacific Standard',
        group = 'pacific',
        bankId = 'pacific',
        -- Lobby and vault so the 100 m radius covers both floors.
        coords = {
            vec3(261.95, 223.11, 106.28),
            vec3(253.25, 228.44, 101.68),
        },
    },
    {
        id = 'jewelry',
        label = 'Vangelico Jewelry',
        group = 'jewelry',
        bankId = 'jewelry',
        coords = { vec3(-622.30, -230.80, 38.05) },
    },
}
