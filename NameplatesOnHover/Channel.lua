local _, ns = ...

-- Which kind of build this is. The build scripts (in tester/scripts) write their own copy of
-- this file into every zip, so only the source copy says "dev".
--   "dev":     straight from the source folder. Shows the Testers box, so it can be worked on.
--   "tester":  the build in the tester kits. Shows the Testers box.
--   "release": the CurseForge zip. No Testers box, no experimental features.
ns.CHANNEL = "dev"

-- The tester build's number (UTC date and time, yyyymmddHHMM), set by the build script.
ns.BUILD = nil
