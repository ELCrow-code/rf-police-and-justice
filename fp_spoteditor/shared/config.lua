-- FiveM Project: fp_spoteditor settings (1.1.0: + police armory spots, 1.2.0: + police garages and helipads)
-- These are only the STARTING spots. Once you change anything in game with /spots,
-- the live spots are saved in data/spots.json (this file is then only a fallback).
Config = {}

Config.Command = 'spots'            -- admin command that opens the editor
Config.AdminAce = 'command.spots'   -- ox_lib gives group.admin this ACE automatically

-- Jobs that can use every station's spots (LSPD, BCSO, SASP share the stations)
Config.Groups = { police = 0, bcso = 0, sasp = 0 }

-- Locker (personal stash) size
Config.LockerSlots = 70
Config.LockerWeight = 100000

Config.Types = {
    duty     = { label = 'Clock in / out',  icon = 'fa-solid fa-clipboard-user', size = { 1.5, 1.5, 2.0 }, color = { 59, 130, 246 } },
    locker   = { label = 'Personal locker', icon = 'fa-solid fa-box-archive',    size = { 1.5, 1.5, 2.0 }, color = { 34, 197, 94 } },
    clothing = { label = 'Changing room',   icon = 'fa-solid fa-shirt',          size = { 2.0, 2.0, 2.5 }, color = { 234, 179, 8 } },
    armory   = { label = 'Armory',          icon = 'fa-solid fa-gun',            size = { 2.0, 2.0, 2.5 }, color = { 168, 85, 247 } }, -- FiveM Project: armory spots
    -- FiveM Project: 1.2.0 - garages. spawn = true means the spot also has a vehicle spawn point (where the car/heli appears)
    garage   = { label = 'Car garage',      icon = 'fa-solid fa-car',            size = { 2.0, 2.0, 2.5 }, color = { 249, 115, 22 }, spawn = true },
    heli     = { label = 'Helipad',         icon = 'fa-solid fa-helicopter',     size = { 3.0, 3.0, 3.0 }, color = { 6, 182, 212 },  spawn = true },
}
Config.TypeOrder = { 'duty', 'locker', 'clothing', 'armory', 'garage', 'heli' }

-- FiveM Project: 1.2.0 - police garages and helipads
-- The car list per job and rank comes from qbx_police (config/client.lua: authorizedVehicles,
-- jobAuthorizedVehicles, whitelistedVehicles, policeHelicopter, helicopterMinGrade), so edit cars there.
Config.GarageReach = 3.0        -- metres past the garage box edge a player may stand and still take a car out (server check)
Config.StoreRadius = 15.0       -- a police vehicle this close to a garage/helipad spot (or its spawn point) can be stored
Config.SpawnClearRadius = 2.5   -- a car already this close to the spawn point blocks the spawn
Config.PlatePrefix = { police = 'LSPD', bcso = 'BCSO', sasp = 'SASP' } -- 4 letters + 4 numbers
Config.HeliPlatePrefix = 'ZULU'

-- FiveM Project: armory. Every Armory spot opens this ox_inventory shop (data/shops.lua in ox_inventory).
-- Job check = the shop's groups, rank per item = 'grade' in shops.lua, on duty = fp_policegear.
Config.ArmoryShop = 'PoliceArmoury'
Config.ArmoryReach = 3.0   -- metres past the spot's box edge a player may stand and still open it (server check)
Config.ArmoryBlip = { sprite = 110, colour = 84, scale = 0.8, label = 'Police Armory' } -- map blip, cops only (set to false for none)

-- Starting spots. x, y, z, h = heading, w/l/hgt = box width/length/height.
-- Mission Row ones are the same places the server used before.
-- Paleto changing room and all Sandy Shores spots (incl. the armory) are rough guesses: move them in game.
-- Mission Row and Paleto armories are where the armory was before (phase 4).
-- Garages/helipads: the box is where you take a car out / store it, 'spawn' is where the car appears.
-- Mission Row and Paleto garages + helipads are the old qbx_police spots. Sandy Shores garage is a rough guess.
Config.DefaultStations = {
    {
        id = 'mrpd', label = 'Mission Row PD (LSPD)', stash = 'policelocker',
        spots = {
            duty     = { { x = 440.085, y = -974.924, z = 30.689, h = 0.0, w = 1.5, l = 1.5, hgt = 2.0 } },
            locker   = { { x = 451.25,  y = -994.28,  z = 30.69,  h = 0.0, w = 5.6, l = 1.2, hgt = 2.6 } },
            clothing = { { x = 454.91,  y = -990.89,  z = 30.69,  h = 193.4, w = 4.0, l = 4.0, hgt = 3.0 } },
            armory   = { { x = 453.21,  y = -980.03,  z = 30.9,   h = 270.0, w = 3.0, l = 1.0, hgt = 2.2 } },
            garage   = {
                { x = 452.0, y = -996.0,  z = 26.0, h = 175.0, w = 2.0, l = 2.0, hgt = 2.5, spawn = { x = 447.0, y = -997.0,  z = 26.0, h = 178.0 } }, -- underground garage
                { x = 463.0, y = -1019.0, z = 28.0, h = 87.0,  w = 2.0, l = 2.0, hgt = 2.5, spawn = { x = 463.0, y = -1015.0, z = 28.0, h = 87.0 } },  -- back lot
            },
            heli     = { { x = 449.168, y = -981.325, z = 43.691, h = 87.234, w = 4.0, l = 4.0, hgt = 4.0, spawn = { x = 449.168, y = -981.325, z = 43.691, h = 87.234 } } }, -- roof
        },
    },
    {
        id = 'paleto', label = 'Paleto Bay Sheriff (BCSO)', stash = 'policelocker_paleto',
        spots = {
            duty     = { { x = -449.811, y = 6012.909, z = 31.815, h = 0.0,  w = 1.5, l = 1.5, hgt = 2.0 } },
            locker   = { { x = -451.0,   y = 6014.2,   z = 31.72,  h = 45.0, w = 1.5, l = 1.5, hgt = 2.3 } },
            clothing = { { x = -447.0,   y = 6015.0,   z = 31.72,  h = 45.0, w = 2.0, l = 2.0, hgt = 2.5 } },
            armory   = { { x = -448.6,   y = 6011.6,   z = 31.72,  h = 45.0, w = 1.5, l = 1.5, hgt = 2.3 } },
            garage   = { { x = -455.39, y = 6002.02, z = 31.34, h = 87.93, w = 2.0, l = 2.0, hgt = 2.5, spawn = { x = -455.39, y = 6002.02, z = 31.34, h = 87.93 } } },
            heli     = { { x = -475.43, y = 5988.353, z = 31.716, h = 31.34, w = 4.0, l = 4.0, hgt = 4.0, spawn = { x = -475.43, y = 5988.353, z = 31.716, h = 31.34 } } },
        },
    },
    {
        id = 'sandy', label = 'Sandy Shores Station (SASP)', stash = 'policelocker_sandy',
        spots = {
            duty     = { { x = 1853.1, y = 3687.7, z = 34.27, h = 30.0, w = 1.5, l = 1.5, hgt = 2.0 } },
            locker   = { { x = 1856.4, y = 3690.0, z = 34.27, h = 30.0, w = 1.5, l = 1.5, hgt = 2.0 } },
            clothing = { { x = 1851.0, y = 3691.5, z = 34.27, h = 30.0, w = 2.0, l = 2.0, hgt = 2.5 } },
            armory   = { { x = 1858.6, y = 3687.4, z = 34.27, h = 30.0, w = 1.5, l = 1.5, hgt = 2.0 } },
            garage   = { { x = 1866.7, y = 3694.8, z = 33.6, h = 210.0, w = 2.0, l = 2.0, hgt = 2.5, spawn = { x = 1870.5, y = 3691.0, z = 33.6, h = 210.0 } } }, -- rough guess, move it in game
            heli     = {}, -- no helipad here yet: add one with /spots if you want
        },
    },
}
