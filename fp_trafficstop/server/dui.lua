-- FiveM Project: fp_trafficstop - drunk / nervous driver checks (server)
--[[
    HOW IT WORKS (the short version)
    --------------------------------
    * The first time an officer checks a stopped driver, the server rolls a
      HIDDEN condition for that stop and remembers it:
        drunk  (or not)  +  nervous (or not)
      A nervous driver is not automatically drunk. Drunk drivers are often
      nervous. A driver with a warrant / bad licence is more likely nervous.
    * Three checks, each done once per stop (repeating gives the same answer):
        observe   - a hint only. Can miss. Never a diagnosis.
        eyes      - bloodshot yes/no. Likely if drunk, rare if sober.
        breath    - BAC reading. Over the legal limit records a DUI cause,
                    so the officer may arrest. Only ONE cause per stop.
    * Players cannot ask the server for the hidden answer. They only get
      what the check shows.
]]

local Dui = {
    LegalLimit = 0.08,      -- BAC at or above this is a DUI

    DrunkChance = 0.12,     -- chance a stopped driver is drunk
    -- chance the driver is nervous
    NervousIfDrunk  = 0.35,
    NervousIfGuilty = 0.55, -- warrant / suspended / no licence / stolen car
    NervousIfClean  = 0.15,

    -- observe: chance the officer actually notices the sign
    NoticeDrunk   = 0.75,
    NoticeNervous = 0.80,

    -- bloodshot eyes
    EyesDrunk         = 0.85,
    EyesNervousSober  = 0.20,
    EyesSober         = 0.08,

    -- BAC readings
    DrunkBac = { 0.09, 0.22 },
    SoberTraceChance = 0.10,    -- tiny reading from mouthwash etc. (always below the limit)
    SoberTrace = { 0.01, 0.03 },
}

local conditions = setmetatable({}, { __mode = 'k' }) -- [stop table] = state (freed with the stop)

local function roll(p) return math.random() < p end
local function pick(list) return list[math.random(#list)] end

local function stateFor(stop)
    local c = conditions[stop]
    if c then return c end
    local guilty = false
    if IsGuilty and stop.identity then
        local ok, g = pcall(IsGuilty, stop.identity)
        guilty = ok and g == true
    end
    local drunk = roll(Dui.DrunkChance)
    local pNervous = drunk and Dui.NervousIfDrunk or (guilty and Dui.NervousIfGuilty or Dui.NervousIfClean)
    c = { drunk = drunk, nervous = roll(pNervous) }
    conditions[stop] = c
    return c
end

local ALLOWED = { stopped = true, outside = true, surrender = true, arrested = true }

local Checks = {}

function Checks.observe(stop, c)
    if c.observed then return c.observed end
    local lines = {}
    if c.drunk and roll(Dui.NoticeDrunk) then
        lines[#lines + 1] = pick({
            'You catch a whiff of alcohol.',
            'Their speech is slurred and they are a little unsteady.',
            'Their breath has a faint smell of alcohol.',
        })
    end
    if c.nervous and roll(Dui.NoticeNervous) then
        lines[#lines + 1] = pick({
            'They seem nervous: fidgeting and avoiding eye contact.',
            'Their hands are shaking and they keep glancing around.',
            'They are sweating and talking too fast.',
        })
    end
    if #lines == 0 then
        lines[1] = pick({
            'They seem calm. Nothing stands out.',
            'Normal behaviour. Nothing unusual.',
        })
    end
    c.observed = table.concat(lines, ' ')
    return c.observed
end

function Checks.eyes(stop, c)
    if c.bloodshot == nil then
        local p = c.drunk and Dui.EyesDrunk or (c.nervous and Dui.EyesNervousSober or Dui.EyesSober)
        c.bloodshot = roll(p)
    end
    return c.bloodshot
end

function Checks.breath(stop, c)
    local first = c.bac == nil
    if first then
        if c.drunk then
            c.bac = math.floor((Dui.DrunkBac[1] + math.random() * (Dui.DrunkBac[2] - Dui.DrunkBac[1])) * 100 + 0.5) / 100
            if c.bac < Dui.LegalLimit then c.bac = Dui.LegalLimit end
        elseif roll(Dui.SoberTraceChance) then
            c.bac = math.floor((Dui.SoberTrace[1] + math.random() * (Dui.SoberTrace[2] - Dui.SoberTrace[1])) * 100 + 0.5) / 100
            if c.bac >= Dui.LegalLimit then c.bac = 0.03 end
        else
            c.bac = 0.00
        end
    end
    local over = c.bac >= Dui.LegalLimit
    if over and first and FPStopAPI then
        -- one cause per stop; addCause ignores a repeat anyway
        FPStopAPI.addCause(stop, 'dui', ('DUI (BAC %.2f, limit %.2f)'):format(c.bac, Dui.LegalLimit))
    end
    return { bac = c.bac, limit = Dui.LegalLimit, over = over }
end

lib.callback.register('fp_trafficstop:server:dui', function(src, stopId, check)
    local api = FPStopAPI
    if not api then return false, 'Not ready.' end
    local stop = api.get(tonumber(stopId) or -1)
    if not stop then return false, 'This stop is over.' end
    if not api.isOnDutyCop(src) then return false, 'You are not on duty.' end
    local fn = Checks[check]
    if not fn then return false, 'Unknown check.' end
    if not ALLOWED[stop.state] then return false, 'You can\'t do that right now.' end
    if not api.officerNear(src, stop, (Config.Stop and Config.Stop.ActionDistance) or 8.0) then
        return false, 'Get closer.'
    end
    stop.participants[src] = true
    return true, fn(stop, stateFor(stop))
end)