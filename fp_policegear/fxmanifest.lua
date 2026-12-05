-- FiveM Project: phase 4 - police gear rules
-- Keeps the police armoury (ox_inventory shop 'PoliceArmoury') on-duty only.
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'fp_policegear'
author 'FiveM Project'
description 'Police armoury only opens for on-duty officers'
version '1.0.0'

server_scripts {
    'server/main.lua',
}

dependencies {
    'qbx_core',
    'ox_inventory',
}