# fp_trafficstop - traffic stops on NPC drivers (FiveM Project)

On-duty police (job type `leo`: police, bcso, sasp) can pull over NPC cars.

## For officers
1. Drive your police car with the **emergency lights on** behind an NPC car (within 25 m, roughly straight ahead).
2. Press **END** or type `/trafficstop`. Rebind it in GTA Settings > Key Bindings > FiveM ("Traffic stop: pull over the car ahead").
   You can also tap **R** three times within 2 seconds while driving a police car with the lights on. R is not rebound: in these cars it is LVC's manual siren (a short blip if the siren is off) or the key that cycles siren tones (if the siren is already on). Those still work.
   On foot you can also hold Left Alt on an NPC car and pick **Initiate traffic stop**.
3. What the driver does is rolled on the server (see `Config.Outcomes`):
   * **Comply** (~70%) - indicates, eases to the right, stops, engine off, hazards on.
   * **Flee** (~20%) - floors it. A ps-dispatch **Vehicle Pursuit** alert (plate, model, street) goes to every on-duty officer and a red chase blip follows the car.
   * **Foot bail** (~7%) - brakes, jumps out, runs.
   * **Hostile** (~3%) - gets out armed and fights. Set `hostile = 0` to turn it off.
4. On a stopped car, walk up and hold Left Alt on the car (or the driver once out):
   Ask for ID, Run plate, Search vehicle, Issue citation, Order out of vehicle, Release, Arrest / cuff.
   After cuffing: Escort (follow me) and Put in my police car (books them, then the car is towed).
5. Walking up can make a driver change their mind (`Config.Escalation`, 8%).
6. `/endstop` ends the stop you lead. Admins: `/tsclear` removes every stop car and driver.

## Pursuits
* Caught = the car is stopped near an officer for 5 s, or the engine is wrecked. 70% surrender, otherwise they run on foot.
* Foot chase: stay within 2.5 m for 2 s, or tase them.
* Lost = no officer within 400 m (200 m on foot) for 45 s, or 15 minutes pass. The car and driver are deleted.

## Rewards (server-side, bank, capped at $3,000 per character per hour)
Citation $75-150 (45 s cooldown, one per stop), arrest $250 (+$150 if warrant / stolen / bad licence / contraband),
pursuit caught $400 to every officer who helped, foot chase $200, armed suspect down $300, $50 per contraband find.

## Arrest cause (required to cuff and book)

An NPC arrest only counts if the stop has a recorded illegal cause. Hidden
records do not count until the officer finds them. Valid causes:
- Speeding at or above Config.Cause.SpeedLimitMph (default 70 mph), clocked
  at the moment of the stop or from a sd-policeradar peak in the last 90 s
- Fled a traffic stop, fled on foot, or armed resistance
- Active warrant or no / suspended licence (after Ask for ID)
- Stolen vehicle (after Run plate)
- Contraband found in a vehicle search

If there is no cause, Arrest / cuff is blocked with a message. Tickets,
ID, plate, search, and release still work. The officer is shown the cause
when it is recorded and again when they cuff and book.
Killing a non-hostile suspect pays nothing.

## Clean-up (no ghost cars)
Released drivers go back to normal traffic. Everything else (lost chases, arrests, bodies, an officer leaving,
the resource stopping, `/tsclear`) is deleted by the server. A car a player has climbed into is never deleted.

All settings are in `config.lua`, with comments.

## Drunk / nervous checks (FiveM Project)
Third-eye a stopped car or driver: Observe driver (hint only, can miss), Check eyes (bloodshot yes/no), Breathalyzer (BAC; 0.08 or more records a DUI arrest cause). The hidden condition is rolled per stop on first check. Tuning is at the top of server/dui.lua.
