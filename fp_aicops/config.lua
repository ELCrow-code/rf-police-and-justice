-- FiveM Project: fp_aicops config
Config = {}

-- Master switch. Set to false (then restart) to turn AI cops off for good.
Config.Enabled = true

-- AI cops are ON while on-duty police is at or below this number,
-- and OFF once more real cops than this are on duty (1 = off at 2+ cops).
Config.MaxRealCops = 1

Config.PoliceJobType = 'leo'   -- qbx job type counted as police
Config.CheckInterval = 5       -- seconds between on-duty police recounts
Config.Cooldown = 20           -- seconds before the same crime from the same player can add stars again
Config.ClearOnDeath = true     -- downed/dead players lose their stars
Config.Notify = true           -- short "the police are after you" message when stars are given

-- Wanted stars per crime type (1-5). A crime sets the player's stars to at
-- least this value; it never lowers stars they already have.
Config.Stars = {
    storerobbery = 2,   -- store / register robbery
    houserobbery = 1,
    drugsale     = 1,   -- corner selling, drug deliveries
    lab          = 2,   -- meth / coke / crack lab tip-off or lab explosion
    humanelabs   = 3,   -- Humane Labs chemical theft
    bank         = 3,   -- Fleeca, Paleto, armored truck
    pacific      = 4,   -- Pacific Standard or Vangelico jewelry
    gunshots     = 2,
    cartheft     = 1,   -- carjacking / stolen car
}

-- ps-dispatch codeName -> crime type above. Alerts not listed here
-- (officer down, 911 calls, injured person, speeding...) never give stars.
Config.CodeMap = {
    storerobbery       = 'storerobbery',
    houserobbery       = 'houserobbery',
    suspicioushandoff  = 'drugsale',
    bankrobbery        = 'bank',
    paletobankrobbery  = 'bank',
    vanrobbery         = 'bank',
    pacificbankrobbery = 'pacific',
    vangelicorobbery   = 'pacific',
    shooting           = 'gunshots',
    vehicleshots       = 'gunshots',
    carjack            = 'cartheft',
    vehicletheft       = 'cartheft',
}

Config.Debug = false
