-- FiveM Project: DNA lab at Mission Row PD (police analyze evidence bags)
fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'fp_dnalab'
author 'FiveM Project'
version '1.0.0'
description 'Police DNA laboratory: analyze blood, DNA swabs, and fingerprints from evidence bags.'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    'client/main.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}

dependencies {
    'ox_lib',
    'ox_target',
    'ox_inventory',
    'oxmysql',
    'qbx_core',
}
