-- FiveM Project: fp_jobs settings. Coords marked "guessed" were placed from the map, not tested in game.
-- If one is off, stand where it should be, type /aicoords, and send the numbers.
Config = {}

-- Hotdog stand (job: hotdog, take it at City Hall). Depot = Chihuahua Hotdogs, south of Legion Square.
Config.Hotdog = {
    job = 'hotdog',
    depotPed = vec4(39.31, -1005.54, 29.48, 240.57),
    depotModel = `s_m_m_linecook`,
    standSpawn = vec4(38.15, -1001.65, 29.44, 342.5),
    standModel = `prop_hotdogstand_01`,
    deposit = 250,             -- paid when you rent, refunded when you bring the stand back
    batchSize = 5,             -- hotdogs per cook
    batchCost = 10,            -- ingredient cost per cook ($2 a hotdog)
    maxStock = 20,
    npcPrice = { min = 15, max = 25 },   -- what an NPC customer pays per hotdog (cash)
    playerPrice = 15,                    -- what another player pays (goes to the vendor)
    customerEvery = { min = 35, max = 60 }, -- seconds between NPC customers while selling
    minSecondsBetweenSales = 12,
}

-- FiveM Project: lawyer at the courthouse front entrance; judge inside the courtroom.
-- Lawyer is a few meters to the side of the door, facing the street, so the
-- teleport circle stays clear. Judge is ~12 m into the room from the official
-- MAIN DOOR spawn (heading 253), offset 2 m, facing the gallery. The judge
-- spot is guessed from the author's door — stand at the bench, type /aicoords,
-- and replace judgePed if it is off.
Config.Law = {
    lawyerPed = vec4(230.20, -405.14, 48.11, 235.0),
    lawyerModel = `a_f_y_business_02`,
    judgePed = vec4(241.95, -426.41, -22.82, 73.0),
    judgeModel = `a_m_y_business_02`,
    bailPerMinute = 150,  -- bail = $150 x minutes left, paid by the inmate (bank)
    minBail = 500,
    lawyerFeePercent = 25, -- the lawyer who posts bail earns 25% of it (bank)
}

-- Vehicle dealer desk inside the luxury showroom (free Patoche MLO, Morningwood). Guessed spot.
Config.Dealer = {
    job = 'cardealer',
    deskPed = vec4(-1258.0, -357.5, 36.91, 120.0),
    deskModel = `a_m_y_business_03`,
}

-- Wine buyer at the vineyard (job: vineyard). Guessed spot near the processing station.
Config.Wine = {
    buyerPed = vec4(-1926.5, 2062.0, 140.8, 250.0),
    buyerModel = `a_m_m_farmer_01`,
    prices = {
        wine = { min = 40, max = 55 },
        grapejuice = { min = 5, max = 8 },
    },
}
