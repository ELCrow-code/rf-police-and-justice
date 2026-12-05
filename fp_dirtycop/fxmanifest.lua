-- FiveM Project: police integrity (dirty cop). LEO gang/crime work loses standing.
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'fp_dirtycop'
author 'FiveM Project'
description 'Police integrity: cops lose standing for gang or criminal work'
version '1.0.0'

shared_script 'config.lua'
client_script 'client/main.lua'
server_script 'server/main.lua'

dependencies {
    'ox_lib',
    'qbx_core',
}
