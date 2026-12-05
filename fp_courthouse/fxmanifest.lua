-- FiveM Project: Los Santos Courthouse teleport doors, ground circles, and map blip.
-- Interior is Dons Court Room 1.0 (resources/[maps]/dons_courtroom).
fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'fp_courthouse'
author 'FiveM Project'
description 'FiveM Project - Courthouse entrance/exit (ox_target, Left Alt) and blip'
version '1.0.0'

shared_scripts { '@ox_lib/init.lua', 'config.lua' }
client_scripts { 'client.lua' }
dependencies { 'ox_lib', 'ox_target', 'dons_courtroom' }
