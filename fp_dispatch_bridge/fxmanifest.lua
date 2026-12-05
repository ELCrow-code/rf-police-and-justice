-- FiveM Project: small bridge so server-side qbx scripts can raise ps-dispatch alerts
fx_version 'cerulean'
game 'gta5'
lua54 'yes'
author 'FiveM Project'
description 'Routes qbx robbery/police alerts into ps-dispatch'
version '1.0.0'

dependency 'ps-dispatch'
client_script 'client.lua'
server_script 'server.lua'
