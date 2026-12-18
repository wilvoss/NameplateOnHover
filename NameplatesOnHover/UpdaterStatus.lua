local _, ns = ...

-- The NOH tester updater rewrites this file after every check, with what it found:
-- ns.UPDATER = { checked = <unix time>, installed = <build>, latest = <build>, result = "<text>" }
-- The game only reads it on login or /reload. As shipped, no updater has run.
ns.UPDATER = nil
