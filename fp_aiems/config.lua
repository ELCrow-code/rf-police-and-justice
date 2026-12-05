-- FiveM Project: AI EMS patient calls
-- After you edit this file, Restart fp_aiems (or the whole server) to apply.
-- Admin commands: /emscall, /emsclear, /aiems on|off
-- Distances are in metres. Coordinates are vec4(x, y, z, heading).

Config = {}

Config.Debug = false

-- Master switch. You can also flip this live with /aiems on | off.
Config.Enabled = true

-- Qbox gives ambulance the job type 'ems'. Only on-duty EMS count.
Config.EmsJobType = 'ems'

Config.Scheduler = {
    MinMinutes = 2,     -- shortest wait between two calls -- FiveM Project: solo test (was 5)
    MaxMinutes = 4,    -- longest wait between two calls -- FiveM Project: solo test (was 10)
    MinEms = 0,         -- on-duty EMS needed before calls start -- FiveM Project: solo test (was 1)
    MaxActive = 2,      -- most patients that can be out at the same time
    RetrySeconds = 60,  -- if no safe spot was found, try again after this long
}

Config.Spawning = {
    MinPlayerDistance = 80.0,  -- never spawn closer than this to any player
    MinIncidentSpacing = 150.0,-- keep two patients at least this far apart
    PreferEmsRange = 2500.0,   -- prefer spots within this distance of on-duty EMS
}

Config.Treat = {
    Duration = 8000,           -- progress bar, milliseconds
    Label = 'Treating the patient...',
    LoadDuration = 5000,
    LoadLabel = 'Loading the patient...',
}

-- Drop the patient here (Pillbox ambulance bay) for bank pay.
Config.Dropoff = {
    coords = vec3(296.25, -584.27, 43.28),
    radius = 18.0,
    heading = 70.0,
    label = 'Pillbox Hospital',
}

Config.Rewards = {
    Account = 'bank',
    Min = 300,
    Max = 700,
}

-- A call times out if nobody finishes it in this many minutes.
Config.TimeoutMinutes = 15

Config.Dispatch = {
    code = '10-52',
    codeName = 'injuredperson',
    icon = 'fas fa-ambulance',
    priority = 2,
    message = 'A civilian is injured and needs medical help.',
}

-- Ped models used for patients.
Config.PatientModels = {
    'a_m_m_skater_01',
    'a_f_y_hipster_01',
    'a_m_y_hipster_01',
    'a_m_m_business_01',
    'a_f_y_business_01',
    'a_m_y_cyclist_01',
    'a_f_y_tourist_01',
    'a_m_m_soucent_01',
    'a_f_y_soucent_01',
    'a_m_y_genstreet_01',
}

-- Places a patient can appear. street is shown on the dispatch alert.
Config.Locations = {
    { street = 'Legion Square',              coords = vec4(195.5, -934.2, 30.69, 140.0) },
    { street = 'Mission Row, south of PD',   coords = vec4(415.2, -978.5, 29.45, 270.0) },
    { street = 'Strawberry Ave',             coords = vec4(250.4, -1400.6, 30.59, 50.0) },
    { street = 'Davis Ave',                  coords = vec4(85.3, -1727.8, 29.29, 320.0) },
    { street = 'Forum Drive',                coords = vec4(-32.4, -1527.1, 30.62, 230.0) },
    { street = 'Vespucci Blvd',              coords = vec4(-580.6, -991.4, 22.18, 90.0) },
    { street = 'Del Perro Pier',             coords = vec4(-1844.8, -1194.5, 13.02, 240.0) },
    { street = 'Little Seoul',               coords = vec4(-676.4, -893.2, 24.50, 0.0) },
    { street = 'Rockford Plaza',             coords = vec4(-163.2, -166.8, 43.62, 70.0) },
    { street = 'Downtown Vinewood',          coords = vec4(300.8, 180.5, 104.16, 160.0) },
    { street = 'Mirror Park',                coords = vec4(1142.6, -454.7, 66.98, 260.0) },
    { street = 'La Mesa, Popular St',        coords = vec4(812.4, -908.5, 25.25, 0.0) },
    { street = 'El Rancho Blvd',             coords = vec4(1250.1, -1610.4, 53.08, 30.0) },
    { street = 'Sandy Shores, Alhambra Dr',  coords = vec4(1961.2, 3741.4, 32.34, 120.0) },
    { street = 'Grapeseed Main St',          coords = vec4(1693.4, 4779.6, 41.92, 90.0) },
    { street = 'Paleto Blvd',                coords = vec4(-141.8, 6350.4, 31.49, 220.0) },
    { street = 'Chumash, Great Ocean Hwy',   coords = vec4(-3192.6, 1030.5, 11.66, 80.0) },
    { street = 'Harmony, Route 68',          coords = vec4(548.4, 2671.3, 42.16, 10.0) },
}

Config.Admin = {
    Ace = 'admin', -- IsPlayerAceAllowed(src, 'admin') — group.admin is a principal, not an ace
}
