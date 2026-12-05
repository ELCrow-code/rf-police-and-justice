-- FiveM Project: fp_trafficstop settings
--[[
    TRAFFIC STOPS - SETTINGS
    ========================
    Everything you'd want to tweak lives in this file. Lua quick guide:
      * `--` starts a comment (the game ignores it), like # in GDScript.
      * `true` / `false` are on / off switches.
      * Numbers are plain numbers. Distances are in metres, times in seconds
        unless the name says otherwise.
      * `{ ... }` is a table (a list or a dictionary).
    After changing anything, restart the resource in the server console:
        ensure fp_trafficstop
]]

Config = {}

Config.Debug = false            -- true = print extra info in the F8 / server console

-- Job type that counts as police (qbx_core shared/jobs.lua: police, bcso, sasp all use 'leo')
Config.PoliceJobType = 'leo'

---------------------------------------------------------------------------
-- STARTING A STOP
---------------------------------------------------------------------------
Config.Start = {
    -- Default key. Each player can change it in
    -- GTA Settings > Key Bindings > FiveM > "Traffic stop: pull over the car ahead".
    -- END was picked because no resource on The Nest uses it. Already taken:
    -- Y cruise, G siren, B seatbelt, H hotwire, J/N/F6/F7/'['/';'/F10/F12 radar,
    -- ']' pets + emote particles, F1/F2/TAB/K inventory, F3 car stats,
    -- F4 radio/BOLO, F5 emotes, F9 lights menu, F11 MDT + voice range, E/O dispatch,
    -- PAGEUP/PAGEDOWN DJ screen editor. Typing /trafficstop also works.
    Key = 'END',

    MaxDistance = 25.0,          -- the NPC car has to be within this many metres
    ConeDot = 0.80,              -- how "straight ahead" it must be (1.0 = dead ahead, 0.8 = about 35 degrees either side)
    RequireEmergencyVehicle = true, -- you must be driving an emergency-class vehicle (class 18)
    RequireLights = true,        -- your emergency lights must be on

    -- FiveM Project: three short taps of R, within WindowSeconds, while
    -- driving a police car also starts the same pull-over as END.
    -- R is already LVC's manual siren (siren off) and tone-cycle (siren on)
    -- key: GTA control 80 (INPUT_VEH_CIN_CAM). We only count the taps; we
    -- do not bind or disable R, so the siren still blips or cycles.
    -- Set Enabled = false to turn this off. END / /trafficstop still work.
    RTap = {
        Enabled = true,
        Taps = 3,
        WindowSeconds = 2.0,
    },

    -- Third-eye "Initiate traffic stop" on an NPC car while you're on foot
    AllowOnFoot = true,
    OnFootDistance = 6.0,        -- how close you need to stand to the car

    CooldownSeconds = 5,        -- per officer, between starting stops -- FiveM Project: solo test (was 20)
    MaxActiveStops = 12,         -- across the whole server, to keep things light
}

---------------------------------------------------------------------------
-- WHAT THE DRIVER DOES (weights, not percentages - they're added up)
---------------------------------------------------------------------------
-- 70 + 20 + 7 + 3 = 100, so these happen to read like percentages.
Config.Outcomes = {
    comply  = 70,  -- pulls over to the side, stops, engine off, waits
    flee    = 20,  -- floors it: vehicle pursuit + dispatch alert
    footbail = 7,  -- stops, jumps out and runs
    hostile = 3,   -- gets out armed and fights (set to 0 to turn off)
}

-- A driver with a warrant or a stolen car is more likely to run.
-- This many points get added to `flee` for them.
Config.GuiltyFleeBonus = 20

-- Chance (0-100) that a driver who first complied changes their mind
-- once you walk up to the car. Rolled once per stop.
Config.Escalation = {
    Chance = 8,
    ApproachDistance = 7.0,  -- "walked up" = on foot within this many metres
    -- what they do if it triggers
    Outcomes = { flee = 70, footbail = 25, hostile = 5 },
}

-- Weapons a hostile driver can pull (GTA weapon names)
Config.HostileWeapons = { 'WEAPON_PISTOL', 'WEAPON_SNSPISTOL', 'WEAPON_SWITCHBLADE' }
Config.HostileAccuracy = 25     -- 0-100, keep low so it's a fight not an execution

---------------------------------------------------------------------------
-- HOW THE NPC DRIVES
---------------------------------------------------------------------------
Config.Driving = {
    PullOverSpeed = 6.0,          -- m/s while easing to the curb (~13 mph)
    PullOverAhead = 22.0,         -- metres ahead of the car to stop
    PullOverRight = 3.0,          -- metres to the right of its lane
    PullOverStyle = 16777266,     -- straight line, careful around peds/objects
    FleeSpeed = 45.0,             -- m/s top speed when running (~100 mph)
    FleeStyle = 1074528293,       -- same aggressive style fp_aicrime chases use
    ReleaseSpeed = 14.0,          -- m/s when you let them go (~30 mph)
    ReleaseStyle = 786603,        -- normal, law-abiding driving
}

---------------------------------------------------------------------------
-- PURSUITS (car) AND FOOT CHASES
---------------------------------------------------------------------------
Config.Pursuit = {
    LostDistance = 400.0,         -- no on-duty officer within this range...
    LostSeconds = 45,             -- ...for this long = the suspect got away
    MaxMinutes = 15,              -- pursuit gives up after this long no matter what
    StoppedSpeed = 1.5,           -- m/s: the car counts as stopped below this
    StoppedSeconds = 5,           -- ...for this long with an officer nearby = caught
    StoppedOfficerDistance = 30.0,
    DisabledEngineHealth = 150.0, -- engine this broken = the car is done (GTA engine health 0-1000)
    GiveUpSurrenderChance = 55,   -- when caught: chance they surrender (else they run on foot) -- FiveM Project (was 25; earlier 70)
    TackleDistance = 2.5,         -- foot chase: an officer this close = they give up
    TackleSeconds = 3, -- FiveM Project (was 4; earlier 2)
    AimSurrenderSeconds = 3.0,    -- FiveM Project: aiming at a foot runner this long also makes them give up
    AimSurrenderRange = 40.0,
    ParticipantDistance = 150.0,  -- officers this close during a chase share the reward

    Blip = true,                  -- show a live chase blip to every on-duty officer
    BlipSprite = 326,             -- car icon
    BlipColour = 1,               -- red
}

-- FiveM Project: fleeing NPCs on foot tire out after a short sprint so
-- officers can catch them. They keep running (they do not surrender from
-- this); tackle and aim surrender stay as they were.
Config.FootStamina = {
    Enabled = true,
    SprintMinSeconds = 15,    -- they sprint at full speed at least this long
    SprintMaxSeconds = 25,    -- ...and at most this long (picked at random in between)
    TiredBlend = 1.8,         -- once tired: max move blend (2.0 = run, 3.0 = sprint)
    TiredRate = 0.75,         -- once tired: movement rate (1.0 = normal)
    GaspChance = 25,          -- % chance of a short extra slow-down while tired
    GaspSeconds = 2.5,        -- how long a gasp lasts
    GaspBlend = 1.15,         -- walk / slow jog during a gasp
    GaspRate = 0.55,
    GaspCooldownSeconds = 8,  -- minimum time between gasps
}

-- FiveM Project: a foot runner who has covered this many metres since they
-- started fleeing on foot stops and surrenders (hands up, cuffable). This is
-- the path distance they traveled, not how far they are from the officer.
-- Stamina still only slows them; tackle and aim surrender stay as they were.
-- Set to 0 to disable.
Config.FootGiveUpDistance = 200.0

-- ps-dispatch alerts
Config.Dispatch = {
    Enabled = true,
    Pursuit  = { message = 'Vehicle Pursuit', code = '10-80', icon = 'fas fa-car-burst', priority = 1 },
    FootChase = { message = 'Foot Pursuit', code = '10-80', icon = 'fas fa-person-running', priority = 2 },
    Hostile  = { message = 'Officer Needs Assistance - Armed Suspect', code = '10-99', icon = 'fas fa-gun', priority = 1 },
}

---------------------------------------------------------------------------
-- DURING A STOP
---------------------------------------------------------------------------
Config.Stop = {
    ActionDistance = 8.0,      -- how close you must be to use the third-eye options
    MaxMinutes = 20,           -- a stop left alone this long auto-releases the driver
    WalkAwayDistance = 250.0,  -- officer this far from a stopped car for 30 s = auto release
    CitationCooldown = 10,     -- seconds between citations for one officer -- FiveM Project: solo test (was 45)
}

-- What "Ask for ID" and "Run plate" can turn up (0-100 chances)
Config.Records = {
    SuspendedLicense = 10,
    NoLicense = 4,
    Warrant = 7,
    StolenVehicle = 6,
    ExpiredRegistration = 10,
    NotOwner = 15,             -- the car is registered to someone else (not a crime by itself)
}

-- Search vehicle: each line is rolled on its own (chance 0-100).
-- Only items that exist in ox_inventory are used; anything missing is skipped.
-- AsEvidenceBag = true gives the officer a "Filled Evidence Bag" describing
-- the find instead of the real item, so cops can't farm drugs or guns to sell.
Config.Search = {
    Duration = 6000,           -- ms the search progress bar takes
    AsEvidenceBag = true,
    EvidenceItem = 'filled_evidence_bag',
    Finds = {
        { item = 'weed_skunk',      chance = 12, min = 1, max = 3 },
        { item = 'joint',           chance = 10, min = 1, max = 2 },
        { item = 'cokebaggy',       chance = 6,  min = 1, max = 2 },
        { item = 'crack_baggy',     chance = 4,  min = 1, max = 2 },
        { item = 'oxy',             chance = 4,  min = 1, max = 3 },
        { item = 'beer',            chance = 8,  min = 1, max = 1, label = 'Open container (beer)' },
        { item = 'vodka',           chance = 4,  min = 1, max = 1, label = 'Open container (vodka)' },
        { item = 'WEAPON_SNSPISTOL', chance = 3, min = 1, max = 1, label = 'Unregistered pistol' },
        { item = 'WEAPON_SWITCHBLADE', chance = 3, min = 1, max = 1, label = 'Illegal switchblade' },
    },
}

-- Citation reasons shown in the menu (only flavour text)
Config.CitationReasons = {
    'Speeding', 'Running a red light', 'Failure to signal', 'Reckless driving',
    'Broken tail light', 'No seatbelt', 'Expired registration', 'Driving without a licence',
}

---------------------------------------------------------------------------
-- REWARDS (paid to the officer's bank, all checked on the server)
---------------------------------------------------------------------------
Config.Rewards = {
    Enabled = true,
    Account = 'bank',          -- 'bank' or 'cash'
    Citation = { min = 75, max = 150 },
    Arrest = 250,              -- driver booked (cuffed then put in your car)
    ArrestBonus = 150,         -- extra if they had a warrant, stolen car, bad licence or contraband
    PursuitCaught = 400,       -- car chase ended with the suspect caught (each officer who helped)
    FootChaseCaught = 200,     -- foot chase ended with the suspect caught
    HostileDown = 300,         -- armed suspect neutralised
    ContrabandPerFind = 50,    -- each search find
    MaxPerHour = 3000,         -- hard cap per character per hour, all of the above combined
}

-- Messages shown when something gets cleaned up
Config.CleanupSeconds = {
    Body = 90,                 -- a dead suspect and their car are removed after this long
    Tow = 120,                 -- after an arrest the car is towed once nobody is near, or after this long (waits if a player is still at the car)
}

---------------------------------------------------------------------------
-- ARREST CAUSE (stops unpaid / blocked "spam" arrests)
---------------------------------------------------------------------------
-- FiveM Project: an NPC can only be cuffed and booked if this stop has a
-- recorded illegal cause. Causes are recorded when the officer finds them
-- (Ask for ID, Run plate, Search) or when they happen (the driver flees,
-- fights, or is clocked speeding). A hidden warrant or bad licence that
-- was never checked does not count.
Config.Cause = {
    RequireForArrest = true,
    -- Clocked speed at or above this (mph) is a valid arrest cause.
    -- sd-policeradar (F6) remembers a car's peak speed for 90 seconds, so
    -- you can lock a reading and then pull them over after they slow down.
    SpeedLimitMph = 70,
}
