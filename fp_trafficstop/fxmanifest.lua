-- FiveM Project: fp_trafficstop (2026-11-30)
-- Player police can pull over NPC drivers. Most comply, some flee (pursuit
-- with a ps-dispatch alert), a few bail on foot or, rarely, fight.
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'fp_trafficstop'
author 'FiveM Project'
description 'Traffic stops on NPC drivers for on-duty police (comply / flee / foot bail / hostile)'
version '1.0.0'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    '@qbx_core/modules/playerdata.lua', -- gives the client QBX.PlayerData (job, duty)
    'client/ai.lua',                    -- makes the NPC driver do what the server says
    'client/main.lua',                  -- keybind, third-eye options, menus, blips
    'client/dui.lua',                   -- observe / check eyes / breathalyzer
}

server_scripts {
    'server/identity.lua',              -- random NPC names, licences, plates
    'server/main.lua',                  -- the boss: rolls outcomes, checks everything, pays
    'server/dui.lua',                   -- drunk / nervous rolls, eyes, breathalyzer
}

dependencies {
    '/onesync',   -- the server has to see and delete the NPC car and driver
    'ox_lib',
    'qbx_core',
    'ox_target',
    'ox_inventory',
}
