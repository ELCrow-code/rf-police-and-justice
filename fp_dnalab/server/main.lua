-- FiveM Project: DNA lab matching for qbx_police evidence bags

local LAB_MARK = '--- DNA Lab ---'
local HEX_MAX = 64

local function notify(src, msg, ntype)
    exports.qbx_core:Notify(src, msg, ntype or 'inform')
end

local function isAllowed(player)
    if not player or not player.PlayerData or not player.PlayerData.job then
        return false
    end
    local job = player.PlayerData.job
    if Config.RequireOnDuty and not job.onduty then
        return false
    end
    local types = Config.Jobs and Config.Jobs.types
    if types then
        for i = 1, #types do
            if job.type == types[i] then return true end
        end
    end
    local names = Config.Jobs and Config.Jobs.names
    if names then
        for i = 1, #names do
            if job.name == names[i] then return true end
        end
    end
    return false
end

local function isNearLab(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    local pos = GetEntityCoords(ped)
    local labs = Config.Labs or {}
    local maxDist = Config.MaxDistance or 4.0
    for i = 1, #labs do
        local c = labs[i].coords
        local dist = #(pos - vec3(c.x, c.y, c.z))
        if dist <= maxDist then
            return true
        end
    end
    return false
end

local function officerName(player)
    local ci = player.PlayerData.charinfo or {}
    local first = ci.firstname or ''
    local last = ci.lastname or ''
    local name = (first .. ' ' .. last):gsub('^%s+', ''):gsub('%s+$', '')
    if name ~= '' then return name end
    return GetPlayerName(player.PlayerData.source) or 'Unknown officer'
end

-- qbx_police stores DNA as a hex encoding of the citizen id (not a one-way hash).
local function dnaUnhash(hex)
    if type(hex) ~= 'string' then return nil end
    hex = hex:gsub('%s+', '')
    if #hex < 2 or #hex > HEX_MAX or (#hex % 2) ~= 0 then return nil end
    if not hex:match('^[0-9a-fA-F]+$') then return nil end
    local out = {}
    for i = 1, #hex, 2 do
        local byte = tonumber(hex:sub(i, i + 1), 16)
        if not byte then return nil end
        -- Keep decoded citizen ids printable; junk bytes mean this is not a DNA label.
        if byte < 32 or byte > 126 then return nil end
        out[#out + 1] = string.char(byte)
    end
    local s = table.concat(out)
    if s == '' then return nil end
    return s
end

local function characterFromCitizenId(citizenid)
    if type(citizenid) ~= 'string' or citizenid == '' then return nil end
    local ply = exports.qbx_core:GetPlayerByCitizenId(citizenid)
    if not ply then
        local ok, offline = pcall(function()
            return exports.qbx_core:GetOfflinePlayer(citizenid)
        end)
        if ok then ply = offline end
    end
    if not ply or not ply.PlayerData then return nil end
    local ci = ply.PlayerData.charinfo or {}
    local meta = ply.PlayerData.metadata or {}
    local first = ci.firstname or ''
    local last = ci.lastname or ''
    local name = (first .. ' ' .. last):gsub('^%s+', ''):gsub('%s+$', '')
    if name == '' then name = 'Unknown' end
    return {
        citizenid = ply.PlayerData.citizenid or citizenid,
        name = name,
        bloodtype = meta.bloodtype,
        fingerprint = meta.fingerprint,
        online = ply.PlayerData.source ~= nil,
    }
end

local function characterFromFingerprint(fingerprint)
    if type(fingerprint) ~= 'string' or fingerprint == '' then return nil end

    local players = exports.qbx_core:GetQBPlayers()
    if players then
        for _, ply in pairs(players) do
            local meta = ply.PlayerData and ply.PlayerData.metadata
            if meta and meta.fingerprint == fingerprint then
                return characterFromCitizenId(ply.PlayerData.citizenid)
            end
        end
    end

    local ok, row = pcall(function()
        return MySQL.single.await(
            "SELECT citizenid FROM players WHERE JSON_VALUE(metadata, '$.fingerprint') = ? LIMIT 1",
            { fingerprint }
        )
    end)
    if ok and row and row.citizenid then
        return characterFromCitizenId(row.citizenid)
    end
    return nil
end

local function inspectBag(metadata)
    metadata = metadata or {}
    local desc = tostring(metadata.description or '')
    local etype = tostring(metadata.type or metadata.label or '')
    local etypeLower = etype:lower()
    local dnalabel = metadata.dnalabel or metadata.dna
    local fingerprint = metadata.fingerprint
    local bloodtype = metadata.bloodtype

    if type(dnalabel) ~= 'string' or dnalabel == '' then
        dnalabel = desc:match('[Dd][Nn][Aa]%s*ID:%s*([%w]+)')
    end
    if (type(dnalabel) ~= 'string' or dnalabel == '') and (etypeLower:find('dna', 1, true) or etypeLower == 'dna') then
        local only = desc:match('^%s*(%x+)%s*$')
        if only then dnalabel = only end
    end

    if type(fingerprint) ~= 'string' or fingerprint == '' then
        fingerprint = desc:match('[Ff]ingerprint ID:%s*([%w%-]+)')
    end

    if type(bloodtype) ~= 'string' or bloodtype == '' then
        bloodtype = desc:match('[Bb]lood Type:%s*([%w%+%%-]+)')
    end

    local kind
    if type(dnalabel) == 'string' and dnalabel ~= '' then
        kind = 'dna'
    elseif type(fingerprint) == 'string' and fingerprint ~= '' then
        kind = 'fingerprint'
    elseif etypeLower:find('casing', 1, true) or desc:find('Serial', 1, true) or desc:find('Ammo Type', 1, true) then
        kind = 'casing'
    else
        kind = 'unknown'
    end

    local alreadyName = metadata.analyzedName or metadata.fpLabName
    local alreadyCid = metadata.analyzedCid or metadata.fpLabCid

    return {
        kind = kind,
        dnalabel = dnalabel,
        fingerprint = fingerprint,
        bloodtype = bloodtype,
        etype = etype,
        alreadyName = alreadyName,
        alreadyCid = alreadyCid,
        analyzed = alreadyCid ~= nil or metadata.analyzed == true,
    }
end

local function bagTitle(item, info)
    if info.kind == 'dna' then
        if info.etype ~= '' then return info.etype end
        return 'DNA Evidence'
    end
    if info.kind == 'fingerprint' then
        return 'Fingerprint Evidence'
    end
    if info.kind == 'casing' then
        return 'Bullet Casing'
    end
    if info.etype ~= '' then return info.etype end
    return item.label or 'Filled Evidence Bag'
end

local function bagSubtitle(info)
    if info.analyzed and info.alreadyName then
        local line = 'Already analyzed: ' .. info.alreadyName
        if info.alreadyCid then
            line = line .. '  (' .. info.alreadyCid .. ')'
        end
        return line .. '  —  run again to confirm'
    end
    if info.kind == 'dna' then
        local line = 'DNA sample'
        if info.bloodtype then
            line = line .. '  ·  blood type ' .. info.bloodtype
        end
        return line
    end
    if info.kind == 'fingerprint' then
        return 'Fingerprint sample'
    end
    if info.kind == 'casing' then
        return 'Bullet casings have no DNA — the lab cannot identify a person from this bag'
    end
    return 'This bag has no DNA or fingerprint to analyze'
end

local function getBags(src)
    local result = exports.ox_inventory:Search(src, 'slots', 'filled_evidence_bag')
    if not result then return {} end
    local raw
    if result.slot and result.name then
        raw = { result }
    else
        raw = {}
        for _, item in pairs(result) do
            if type(item) == 'table' and item.slot then
                raw[#raw + 1] = item
            end
        end
        table.sort(raw, function(a, b) return a.slot < b.slot end)
    end

    local list = {}
    for i = 1, #raw do
        local item = raw[i]
        local info = inspectBag(item.metadata)
        list[#list + 1] = {
            slot = item.slot,
            kind = info.kind,
            title = bagTitle(item, info),
            subtitle = bagSubtitle(info),
            analyzable = (info.kind == 'dna' or info.kind == 'fingerprint'),
        }
    end
    return list
end

local function matchDna(dnalabel)
    local decoded = dnaUnhash(dnalabel)
    local match = nil
    if decoded then
        match = characterFromCitizenId(decoded)
    end
    if not match then
        match = characterFromCitizenId(dnalabel)
    end
    return match, decoded
end

local function stripLabBlock(desc)
    desc = tostring(desc or '')
    local start = desc:find('\n\n' .. LAB_MARK, 1, true)
    if not start then
        start = desc:find(LAB_MARK, 1, true)
    end
    if start then
        desc = desc:sub(1, start - 1)
    end
    return desc:gsub('%s+$', '')
end

local function writeResultOnBag(src, slot, metadata, block, match)
    metadata = metadata or {}
    local desc = stripLabBlock(metadata.description)
    if desc ~= '' then
        desc = desc .. '\n\n' .. block
    else
        desc = block
    end
    metadata.description = desc
    metadata.analyzed = true
    if match then
        metadata.analyzedName = match.name
        metadata.analyzedCid = match.citizenid
    else
        metadata.analyzedName = nil
        metadata.analyzedCid = nil
    end
    exports.ox_inventory:SetMetadata(src, slot, metadata)
end

local function formatReport(kind, match, info, noMatchReason)
    local evidenceLabel = 'DNA sample'
    if kind == 'fingerprint' then
        evidenceLabel = 'Fingerprint'
    elseif info.etype ~= '' then
        evidenceLabel = info.etype
    end

    if not match then
        local content = ('Evidence: %s\n\nNo match in department records.\n\n%s'):format(
            evidenceLabel,
            noMatchReason or 'This sample does not belong to a known character.'
        )
        return {
            header = 'DNA Lab Results',
            content = content,
            notify = 'No match in department records.',
            notifyType = 'error',
        }
    end

    local lines = {
        'Evidence: ' .. evidenceLabel,
        '',
        'Match: ' .. match.name,
        'Citizen ID: ' .. match.citizenid,
    }
    if info.bloodtype and info.bloodtype ~= '' then
        lines[#lines + 1] = 'Blood type (on bag): ' .. info.bloodtype
    elseif match.bloodtype and match.bloodtype ~= '' then
        lines[#lines + 1] = 'Blood type: ' .. match.bloodtype
    end
    if kind == 'fingerprint' and match.fingerprint then
        lines[#lines + 1] = 'Fingerprint ID: ' .. match.fingerprint
    end
    lines[#lines + 1] = ''
    lines[#lines + 1] = 'This result has been written on the evidence bag.'

    return {
        header = 'DNA Lab Results',
        content = table.concat(lines, '\n'),
        notify = ('Match: %s  (%s)'):format(match.name, match.citizenid),
        notifyType = 'success',
    }
end

lib.callback.register('fp_dnalab:getEvidence', function(source)
    local player = exports.qbx_core:GetPlayer(source)
    if not isAllowed(player) then return {} end
    if not isNearLab(source) then return {} end
    return getBags(source)
end)

lib.callback.register('fp_dnalab:analyze', function(source, slot)
    local player = exports.qbx_core:GetPlayer(source)
    if not isAllowed(player) then
        return { notify = 'On-duty police only.', notifyType = 'error' }
    end
    if not isNearLab(source) then
        return { notify = 'You need to be at the DNA lab computer.', notifyType = 'error' }
    end

    slot = tonumber(slot)
    if not slot then
        return { notify = 'That evidence bag was not found.', notifyType = 'error' }
    end

    local item = exports.ox_inventory:GetSlot(source, slot)
    if not item or item.name ~= 'filled_evidence_bag' then
        return { notify = 'That evidence bag is no longer in your inventory.', notifyType = 'error' }
    end

    local info = inspectBag(item.metadata)

    if info.kind == 'casing' then
        return {
            header = 'DNA Lab Results',
            content = 'This bag is a bullet casing, not a DNA or fingerprint sample.\n\nThe lab cannot identify a person from it. The serial number is already on the bag.',
            notify = 'Bullet casings cannot be DNA analyzed.',
            notifyType = 'inform',
        }
    end

    if info.kind ~= 'dna' and info.kind ~= 'fingerprint' then
        return {
            header = 'DNA Lab Results',
            content = 'This bag has no DNA or fingerprint to analyze.',
            notify = 'This bag has no DNA or fingerprint to analyze.',
            notifyType = 'error',
        }
    end

    local match, decoded
    local noMatchReason
    if info.kind == 'dna' then
        match, decoded = matchDna(info.dnalabel)
        if not match then
            if decoded then
                noMatchReason = 'The DNA ID decoded to citizen ID "' .. decoded .. '", but that character is not in department records.'
            else
                noMatchReason = 'The DNA ID on this bag could not be read.'
            end
        end
    else
        match = characterFromFingerprint(info.fingerprint)
        if not match then
            noMatchReason = 'No character in department records has this fingerprint.'
        end
    end

    local officer = officerName(player)
    local when = os.date('%Y-%m-%d %H:%M')
    local block
    if match then
        block = ('%s\nMatch: %s\nCitizen ID: %s\nAnalyzed By: %s\nAnalyzed At: %s'):format(
            LAB_MARK, match.name, match.citizenid, officer, when
        )
    else
        block = ('%s\nResult: No match in department records\nAnalyzed By: %s\nAnalyzed At: %s'):format(
            LAB_MARK, officer, when
        )
    end
    writeResultOnBag(source, slot, item.metadata, block, match)

    return formatReport(info.kind, match, info, noMatchReason)
end)
