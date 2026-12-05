# Rank & File: police, EMS and justice systems

Police integrity, traffic stops on NPC drivers, heist lockouts, a DNA lab, the courthouse, on-duty-only armory, in-game spot editor, NPC EMS calls and judge/DOJ tools for the Rank & File (Qbox) FiveM server.

Part of the Rank & File ("The Nest") FiveM server, built on Qbox. Lua 5.4 resources using ox_lib, ox_inventory, ox_target, oxmysql and qbx_core.

| Resource | What it does | Commands | Depends on |
|---|---|---|---|
| `fp_dirtycop` | Police integrity: cops lose standing for gang or criminal work | `/clearrehire`, `/integrity`, `/setintegrity` | `ox_lib`, `qbx_core` |
| `fp_trafficstop` | Traffic stops on NPC drivers for on-duty police (comply / flee / foot bail / hostile) | `/endstop`, `/fp_pullover`, `/trafficstop`, `/tsclear` | `ox_inventory`, `ox_lib`, `ox_target`, `qbx_core` |
| `fp_copheist` | On-duty cops who die at an active bank or jewelry heist cannot return to that scene for a short time after they are revived. | - | `ox_lib`, `qbx_core` |
| `fp_dnalab` | Police DNA laboratory: analyze blood, DNA swabs, and fingerprints from evidence bags. | - | `ox_inventory`, `ox_lib`, `ox_target`, `oxmysql`, `qbx_core` |
| `fp_courthouse` | FiveM Project - Courthouse entrance/exit (ox_target, Left Alt) and blip | - | `dons_courtroom`, `ox_lib`, `ox_target` |
| `fp_policegear` | Police armoury only opens for on-duty officers | - | `ox_inventory`, `qbx_core` |
| `fp_dispatch_bridge` | Routes qbx robbery/police alerts into ps-dispatch | - | `ps-dispatch` |
| `fp_aicops` | Turns vanilla GTA wanted stars + police on while on-duty police are short | `/aicops` | `ox_lib`, `qbx_core` |
| `fp_spoteditor` | Admins move police clock-in, locker, changing room, armory, garage and helipad spots in game with /spots | - | `illenium-appearance`, `ox_inventory`, `ox_lib`, `ox_target`, `qbx_core`, `qbx_police`, `qbx_vehiclekeys` |
| `fp_jobs` | fp_jobs (2026-11-11) - small custom job pieces for the Qbox server: | `/postbail`, `/release`, `/sentence` | `ox_inventory`, `ox_lib`, `ox_target`, `qbx_core` |
| `fp_aiems` | NPC patient calls for on-duty EMS. Treat, load, and drop off at Pillbox for pay. | `/aiems`, `/emscall`, `/emsclear` | `ox_lib`, `ox_target`, `ps-dispatch`, `qbx_core` |

## Install

1. Copy the resource folder(s) you want into your server's `resources/` directory.
2. Import any `*.sql` file inside a resource into your database (see that resource's README or `HOW_TO_EDIT.txt`).
3. Add `ensure <resource>` to `server.cfg` after its dependencies (ox_lib, oxmysql, qbx_core and the others listed above).
4. Each resource keeps its tunable numbers in `config.lua`. Edit that, then `restart <resource>`.

## What is not included

No Rockstar / GTA files, no third-party scripts, no downloaded packs, no `server.cfg`, no secrets. Webhooks, passwords and IDs are read from server convars or config at runtime and are not stored here. Sample names in UI previews are made up.

Built by ElCrow (Dominic Gil) with AI assistance.
