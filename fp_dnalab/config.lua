-- FiveM Project: DNA lab settings. Move the computer by changing Labs coords.
-- After you edit this file an admin can run:  refresh   then   ensure fp_dnalab
-- A full server restart also applies the change.

Config = {}

-- How long the analysis takes, in milliseconds. Keep this short on a small server.
Config.AnalyzeTime = 8000

-- How close the officer must stand (server-side check, metres).
Config.MaxDistance = 4.0

-- Only these jobs can use the lab. 'types' matches job.type (leo = police-style jobs).
-- 'names' is a fallback if a police job is missing the leo type.
Config.Jobs = {
    types = { 'leo' },
    names = { 'police', 'bcso', 'sasp', 'sheriff' },
}

-- Official lab work is done on the clock, same as collecting evidence.
Config.RequireOnDuty = true

-- A small floor marker so officers can find the computer. Set false to hide it.
Config.Marker = true

-- Set true only while lining up the box; it draws the ox_target zone.
Config.Debug = false

-- Mission Row PD, main floor, evidence / back office (east of the front desk).
-- The old evidence locker spot was at 459.07, -984.07 (evidence is now at the basement doors 465.31, -990.07, 24.91; FiveM Project 2026-12-04) and the default armory is at
-- 453.21, -980.03. This computer sits between them in the same back office
-- so the third-eye targets do not overlap, and officers can find it next
-- to two spots they already use.
Config.Labs = {
    {
        id = 'mrpd',
        label = 'DNA Laboratory',
        coords = vec3(456.55, -982.85, 30.69),
        size = vec3(1.8, 1.6, 1.4),
        rotation = 0.0,
    },
}
