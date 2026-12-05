-- FiveM Project: on-duty cop heist scene lockout
fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'fp_copheist'
author 'FiveM Project'
version '1.0.0'
description 'On-duty cops who die at an active bank or jewelry heist cannot return to that scene for a short time after they are revived.'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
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
}
