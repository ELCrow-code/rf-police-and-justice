-- FiveM Project: fp_trafficstop - random NPC identities
--[[
    Makes up a person and a car registration for each stop. Nothing here is
    saved; it only lives as long as the stop does.
    Identity = { name, dob, license = 'Valid'|'Suspended'|'None', warrant,
                 owner, registration = 'Valid'|'Expired', stolen }
]]

local FirstNames = {
    'James', 'Michael', 'Robert', 'David', 'Chris', 'Marcus', 'Tyrone', 'Luis', 'Carlos', 'Kevin',
    'Brian', 'Jason', 'Derek', 'Andre', 'Mason', 'Ethan', 'Wade', 'Trevor', 'Franklin', 'Lamar',
    'Maria', 'Jessica', 'Ashley', 'Tanya', 'Denise', 'Sofia', 'Emily', 'Kayla', 'Monique', 'Rosa',
    'Hannah', 'Brittany', 'Vanessa', 'Lucia', 'Amanda', 'Keisha', 'Olivia', 'Grace', 'Nina', 'Tracy',
}

local LastNames = {
    'Johnson', 'Williams', 'Brown', 'Davis', 'Miller', 'Garcia', 'Martinez', 'Lopez', 'Wilson', 'Moore',
    'Taylor', 'Anderson', 'Thomas', 'Jackson', 'White', 'Harris', 'Clark', 'Lewis', 'Walker', 'Young',
    'King', 'Wright', 'Hill', 'Green', 'Baker', 'Nelson', 'Carter', 'Mitchell', 'Perez', 'Roberts',
    'Turner', 'Phillips', 'Campbell', 'Parker', 'Evans', 'Edwards', 'Collins', 'Stewart', 'Reyes', 'Cruz',
}

local Warrants = {
    'Failure to appear', 'Unpaid fines', 'Grand theft auto', 'Assault', 'Possession with intent',
    'Probation violation', 'Burglary', 'Evading police',
}

local function chance(pct)
    return math.random(1, 100) <= (pct or 0)
end

local function randomName()
    return FirstNames[math.random(#FirstNames)] .. ' ' .. LastNames[math.random(#LastNames)]
end

-- e.g. "04/17/1991"
local function randomDob()
    return ('%02d/%02d/%d'):format(math.random(1, 12), math.random(1, 28), math.random(1962, 2006))
end

function MakeIdentity()
    local r = Config.Records
    local id = {
        name = randomName(),
        dob = randomDob(),
        license = 'Valid',
        warrant = nil,
        registration = 'Valid',
        stolen = false,
    }
    if chance(r.NoLicense) then
        id.license = 'None'
    elseif chance(r.SuspendedLicense) then
        id.license = 'Suspended'
    end
    if chance(r.Warrant) then id.warrant = Warrants[math.random(#Warrants)] end
    if chance(r.StolenVehicle) then
        id.stolen = true
        id.owner = randomName() -- a stolen car is never theirs
    elseif chance(r.NotOwner) then
        id.owner = randomName()
    else
        id.owner = id.name
    end
    if chance(r.ExpiredRegistration) then id.registration = 'Expired' end
    return id
end

-- true if the driver is "in trouble" (more likely to run, arrest bonus)
function IsGuilty(id)
    return id.warrant ~= nil or id.stolen or id.license ~= 'Valid'
end
