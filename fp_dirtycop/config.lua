-- FiveM Project: police integrity (dirty cop)
-- Edit this file, then restart fp_dirtycop (or the whole server) to apply.
-- Integrity is stored on the player (metadata) and is checked whether or not they are on duty.

Config = {}

Config.AdminAce = 'admin'

-- Job type 'leo' always counts, plus these job names (LSPD, BCSO, SASP).
-- Integrity loss uses this whether or not they are on duty.
Config.LeoJobs = {
    police = true,
    bcso = true,
    sasp = true,
}

Config.Min = 0
Config.Max = 100
Config.Start = 100

-- Integrity lost per activity. Names match fp_gangs Config.XP (the same hook).
Config.Cost = {
    drug_sale       = 10,
    drug_delivery   = 20,
    drug_lab        = 15,
    store_register  = 12,
    store_safe      = 20,
    house_loot      = 12,
    house_pickup    = 12,
    bank_open       = 25,
    bank_locker     = 20,
    jewelry_cabinet = 15,
    jewelry_hack    = 20,
    truck_loot      = 25,
    weed_harvest    = 12,
    scrap_vehicle   = 10,
    launder         = 15,
    weapon_craft    = 20,
    gang_delivery   = 20,
    gang_turf       = 25,
    gang_steal      = 25,
}
Config.DefaultCost = 15

-- Cross a line once; it can happen again only after they recover above it.
Config.WarnBelow = 60
Config.DemoteBelow = 40
Config.FireBelow = 15

-- +5 integrity per real hour on duty with no offenses since the last one.
Config.RecoverAmount = 5
Config.RecoverSeconds = 300 -- FiveM Project: solo test (was 3600)
Config.RecoverTickMs = 60000

-- After being fired, they cannot be given a LEO job again until this many hours pass
-- (or an admin sets their integrity back to 100, or uses /clearrehire).
Config.RehireHours = 1 -- FiveM Project: solo test (was 24)

-- Listed crimes above cost integrity whether the officer is on or off duty.
-- Killing an NPC, or being caught by police, only counts while OFF duty
-- (on-duty use of force is part of the job and is not a dirty-cop offense).
-- FiveM Project: off-duty LEO caught by police (killed, cuffed, arrested or jailed by AI or player police).
-- Normal case: they LOSE INTEGRITY (below), they are not fired by the catch itself.
-- (Integrity still falls under Config.FireBelow after enough hits, same as any other offense.)
Config.CaughtCost = 15
-- Ignore a second "caught" event for the same character inside this window (killed then died, cuffed then jailed).
Config.CaughtLockSeconds = 120

-- FiveM Project: MAJOR crime exception. If an off-duty LEO killed an NPC (any non-player human ped)
-- and is then caught by police (killed, cuffed, arrested, jailed) within this many seconds,
-- they are fired immediately with the usual rehire ban instead of just losing integrity.
Config.CaughtWindowSeconds = 600

-- FiveM Project: when a player kills a player cop, the killer is posted on the Most Wanted board (fp_wanted).
-- The victim is never fired for this. Tier and bounty come from fp_wanted Config.AutoPost.
Config.WantedOnCopKill = {
    Enabled = true,
    Reason = 'Killed a police officer',
    RequireOnDuty = true,        -- victim must be an on-duty LEO (an off-duty cop is a civilian here)
    ExemptOnDutyKillers = true,  -- an on-duty officer who kills another officer (friendly fire) is not posted
    MaxDistance = 300.0,         -- server sanity check: killer and victim must be this close (0 = off)
    LockSeconds = 120,           -- ignore repeat reports for the same killer and victim
}
