-- FiveM Project: AI EMS patient calls for quiet hours
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'fp_aiems'
author 'FiveM Project'
description 'NPC patient calls for on-duty EMS. Treat, load, and drop off at Pillbox for pay.'
version '1.0.0'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    '@qbx_core/modules/playerdata.lua',
    'client/main.lua',
}

server_scripts {
    'server/main.lua',
}

dependencies {
    '/onesync',
    'ox_lib',
    'qbx_core',
    'ox_target',
    'ps-dispatch',
}
