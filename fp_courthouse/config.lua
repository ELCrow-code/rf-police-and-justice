-- FiveM Project: courthouse doors. Use /aicoords in game if a spot feels off.
Config = {}

-- Outside: plaza in front of the vanilla Los Santos Courthouse doors
-- on Occupation Ave, near Pillbox (west-southwest facade, facing the street).
-- 234.29, -408.38 is the researched front-door spot; Z 48.11 is the usual
-- standing height for this plaza. Heading 235 faces the street on exit.
Config.Outside = { coords = vec3(234.29, -408.38, 48.11), heading = 235.0 }

-- Inside: official "MAIN DOOR" spawn from the Dons Court Room 1.0 post.
-- https://forum.cfx.re/t/release-court-room-1-0-mlo-interior/827807
-- Heading 253.09 faces into the courtroom. Do not snap this Z to ground:
-- the street is ~70 m above, and a ground probe can pull you up out of the interior.
Config.Inside = { coords = vec3(252.84, -420.99, -22.82), heading = 253.09 }

Config.TargetRadius = 1.6   -- size of the Left Alt spot (same as fp_casino)
Config.Marker = true        -- ground circle at each door, same style as fp_markers / fp_casino

Config.Blip = { sprite = 419, color = 0, scale = 0.8, label = 'Courthouse' }
