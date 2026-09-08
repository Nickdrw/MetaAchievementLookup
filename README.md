<p align="center">
	<img src="media/logo.png" alt="Meta Achievement Lookup Logo" />
</p>

# Meta Achievement Lookup

Ever wondered *“what meta achievement is this part of?”*  
**Meta Achievement Lookup** adds the missing piece to WoW’s Achievement window by showing exactly which **meta-achievements** include the achievement you’re currently viewing.

No guessing, no searching external websites — it’s all displayed directly in the Blizzard UI.

---

## ✨ Features

- 🔍 Shows all meta-achievements an achievement contributes to
- 🧩 Seamlessly integrated into the default Achievement window
- 🖱 Clickable meta-achievements for quick navigation
- ⚡ Immediate lookups, with a small background database refresh at login
- 🔗 Supports progressive achievement chains (Normal → Heroic → Mythic)

---

Perfect for completionists, collectors, and anyone chasing big achievement goals.


## Updating the database

Version 1.2.0 supports Retail 12.1.0. After installing, type `/reload` in WoW.
The addon refreshes its active database from the current client's achievement API
on each login/reload, scanning in small batches and pausing during combat.
The shipped database remains available while the scan runs. Progressive tiers
and guild achievements are included. Existing links are retained when their
parent achievement or criteria are unavailable; a known meta reporting zero
criteria also keeps its fallback because this can occur while data is loading.
New hidden achievements not exposed by the client's categories or chains may
still require a future shipped database update.

- `/mal lookup <achievementID>` lists the matching meta-achievements.
- `/mal gendata` refreshes the active database and opens a copyable Lua export.
  It also saves `MetaAchievementLookup_GenDB`; WoW writes that to the account's
  `SavedVariables/MetaAchievementLookup.lua` on logout or `/reload`.
- To update the distributed fallback, replace `Data.lua` with the exported table.

“Required for” opens a branded, scrollable Meta Achievement Lookup panel below
the Achievement window, aligned with its right edge. Its position never depends
on Almost Completed Achievements (ACA). The addon
uses its own tooltip and no longer resizes or forces updates of Blizzard's
achievement rows. Clicking a card supports both the 12.1 navigation function and
its older equivalent.

## Verification

Run `lua tests/regression.lua` with Lua 5.1 from the addon directory, or
`python tests/run.py` with the `lupa` Python package installed. These tests mock
WoW's API; they cannot verify Blizzard's secure execution/taint behavior or actual
on-screen layout.

In WoW after `/reload`, wait a few seconds outside combat, open an achievement,
click **Required for**, hover and click a card, and try shift-clicking a Blizzard
achievement into a whisper. Check BugGrabber for **new** errors; old saved errors
are not removed by this update.
