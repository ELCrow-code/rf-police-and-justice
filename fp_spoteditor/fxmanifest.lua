-- FiveM Project: in-game editor for police station spots (clock-in, lockers, changing rooms, armory, car garages, helipads)
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'fp_spoteditor'
author 'FiveM Project'
description 'Admins move police clock-in, locker, changing room, armory, garage and helipad spots in game with /spots'
version '1.2.0'

shared_scripts {
    '@ox_lib/init.lua',
    '@qbx_core/modules/lib.lua', -- FiveM Project: 1.2.0 - qbx.spawnVehicle / qbx.setVehicleExtras for garages
    'shared/config.lua',
}

client_scripts {
    'client/main.lua',
}

server_scripts {
    'server/main.lua',
}

dependencies {
    'ox_lib',
    'qbx_core',
    'ox_target',
    'ox_inventory',
    'illenium-appearance',
    'qbx_police',       -- FiveM Project: 1.2.0 - garage vehicle lists by rank (config/client.lua)
    'qbx_vehiclekeys',  -- FiveM Project: 1.2.0 - keys for garage vehicles
}
