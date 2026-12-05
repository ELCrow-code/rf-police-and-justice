-- FiveM Project: hotdog stand job (server). Rent a stand at the depot, cook hotdogs, sell to NPCs or players.
local cfg = Config.Hotdog
local rentals = {} -- [src] = { netId, stock, selling, lastSale }

local function getPlayer(src)
    return exports.qbx_core:GetPlayer(src)
end

local function isVendor(player)
    return player and player.PlayerData.job.name == cfg.job
end

local function distanceTo(src, coords)
    local ped = GetPlayerPed(src)
    if ped == 0 then return math.huge end
    return #(GetEntityCoords(ped) - coords)
end

local function standCoords(rental)
    if not rental or not rental.netId then return end
    local entity = NetworkGetEntityFromNetworkId(rental.netId)
    if entity == 0 or not DoesEntityExist(entity) then return end
    return GetEntityCoords(entity), entity
end

local function deleteStand(rental)
    local _, entity = standCoords(rental)
    if entity then DeleteEntity(entity) end
end

local function takeMoney(player, amount, reason)
    if player.PlayerData.money.cash >= amount then
        return player.Functions.RemoveMoney('cash', amount, reason)
    end
    return player.Functions.RemoveMoney('bank', amount, reason)
end

local function syncStock(src)
    local r = rentals[src]
    if not r then return end
    if r.netId then
        local _, entity = standCoords(r)
        if entity then Entity(entity).state:set('fpHotdogStock', r.stock, true) end
    end
    TriggerClientEvent('fp_jobs:hotdog:stock', src, r.stock)
end

lib.callback.register('fp_jobs:hotdog:rent', function(src)
    local player = getPlayer(src)
    if not isVendor(player) then return false, 'You need the Hotdog Vendor job (City Hall).' end
    if rentals[src] then return false, 'You already have a stand out.' end
    if distanceTo(src, cfg.depotPed.xyz) > 6.0 then return false, 'Go to the hotdog depot.' end
    if not takeMoney(player, cfg.deposit, 'hotdog-stand-deposit') then
        return false, ('You need $%d for the deposit.'):format(cfg.deposit)
    end
    rentals[src] = { stock = 0, selling = false, lastSale = 0 }
    return true
end)

RegisterNetEvent('fp_jobs:hotdog:registerStand', function(netId)
    local src = source
    local r = rentals[src]
    if not r or r.netId or type(netId) ~= 'number' then return end
    r.netId = netId
    local _, entity = standCoords(r)
    if entity then
        Entity(entity).state:set('fpHotdogOwner', src, true)
        Entity(entity).state:set('fpHotdogStock', 0, true)
    end
end)

lib.callback.register('fp_jobs:hotdog:return', function(src)
    local player = getPlayer(src)
    local r = rentals[src]
    if not player or not r then return false, 'You have no stand out.' end
    local coords = standCoords(r)
    if not coords or #(coords - cfg.depotPed.xyz) > 15.0 then
        return false, 'Bring the stand back to the depot first.'
    end
    deleteStand(r)
    rentals[src] = nil
    player.Functions.AddMoney('cash', cfg.deposit, 'hotdog-stand-deposit-refund')
    return true
end)

lib.callback.register('fp_jobs:hotdog:cook', function(src)
    local player = getPlayer(src)
    local r = rentals[src]
    if not isVendor(player) or not r then return false, 'You have no stand out.' end
    local coords = standCoords(r)
    if not coords or distanceTo(src, coords) > 4.0 then return false, 'Stand next to your stand.' end
    if r.stock >= cfg.maxStock then return false, 'Your stand is full.' end
    if not takeMoney(player, cfg.batchCost, 'hotdog-ingredients') then
        return false, ('Ingredients cost $%d.'):format(cfg.batchCost)
    end
    r.stock = math.min(cfg.maxStock, r.stock + cfg.batchSize)
    syncStock(src)
    return true, r.stock
end)

lib.callback.register('fp_jobs:hotdog:setSelling', function(src, state)
    local r = rentals[src]
    if not r then return false end
    r.selling = state == true
    return r.selling
end)

lib.callback.register('fp_jobs:hotdog:sellNpc', function(src)
    local player = getPlayer(src)
    local r = rentals[src]
    if not isVendor(player) or not r or not r.selling then return false end
    if r.stock < 1 then return false, 'Out of hotdogs. Cook some more.' end
    local coords = standCoords(r)
    if not coords or distanceTo(src, coords) > 6.0 then return false, 'Stay by your stand.' end
    local now = os.time()
    if now - r.lastSale < cfg.minSecondsBetweenSales then return false end
    r.lastSale = now
    r.stock = r.stock - 1
    local price = math.random(cfg.npcPrice.min, cfg.npcPrice.max)
    player.Functions.AddMoney('cash', price, 'hotdog-sale')
    syncStock(src)
    return true, price, r.stock
end)

-- another player buys a hotdog from a vendor's stand
lib.callback.register('fp_jobs:hotdog:buy', function(src, netId)
    if type(netId) ~= 'number' then return false end
    local ownerSrc
    for s, r in pairs(rentals) do
        if r.netId == netId then ownerSrc = s break end
    end
    if not ownerSrc or ownerSrc == src then return false, 'Nobody is selling here.' end
    local r = rentals[ownerSrc]
    local buyer, owner = getPlayer(src), getPlayer(ownerSrc)
    if not buyer or not owner then return false end
    local coords = standCoords(r)
    if not coords or distanceTo(src, coords) > 4.0 then return false, 'Get closer to the stand.' end
    if distanceTo(ownerSrc, coords) > 10.0 then return false, 'The vendor is away from the stand.' end
    if r.stock < 1 then return false, 'Sold out.' end
    if not exports.ox_inventory:CanCarryItem(src, 'hotdog', 1) then return false, 'Your pockets are full.' end
    if not buyer.Functions.RemoveMoney('cash', cfg.playerPrice, 'hotdog-bought') then
        return false, ('A hotdog is $%d cash.'):format(cfg.playerPrice)
    end
    r.stock = r.stock - 1
    exports.ox_inventory:AddItem(src, 'hotdog', 1)
    owner.Functions.AddMoney('cash', cfg.playerPrice, 'hotdog-sale-player')
    exports.qbx_core:Notify(ownerSrc, ('You sold a hotdog for $%d.'):format(cfg.playerPrice), 'success')
    syncStock(ownerSrc)
    return true
end)

AddEventHandler('playerDropped', function()
    local r = rentals[source]
    if r then deleteStand(r) end
    rentals[source] = nil
end)

-- losing the job (or switching) sends the stand away; deposit refunded so nobody loses money by accident
AddEventHandler('QBCore:Server:OnJobUpdate', function(src, job)
    local r = rentals[src]
    if not r or (job and job.name == cfg.job) then return end
    deleteStand(r)
    rentals[src] = nil
    local player = getPlayer(src)
    if player then player.Functions.AddMoney('cash', cfg.deposit, 'hotdog-stand-deposit-refund') end
    TriggerClientEvent('fp_jobs:hotdog:reset', src)
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for _, r in pairs(rentals) do deleteStand(r) end
end)
