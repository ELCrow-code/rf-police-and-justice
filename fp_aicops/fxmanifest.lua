-- FiveM Project: fp_aicops - free AI police using vanilla GTA cops when few real cops are on duty
fx_version 'cerulean'
game 'gta5'
lua54 'yes'
author 'FiveM Project'
description 'Turns vanilla GTA wanted stars + police on while on-duty police are short'
version '1.0.0'

dependencies { 'ox_lib', 'qbx_core' }

shared_scripts { '@ox_lib/init.lua', 'config.lua' }
client_script 'client.lua'
server_script 'server.lua'
