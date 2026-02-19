# MetaAchievementLookup - Copilot Instructions

## Project Overview
MetaAchievementLookup is a World of Warcraft Retail addon that provides reverse-index lookup for meta-achievements. Given a child achievement ID, it shows all meta-achievements that include it as a criterion.

**Core Problem Solved:** WoW's API provides `GetAchievementCriteriaInfo(metaID, index)` to find criteria *of* a meta-achievement, but there's no direct way to find which meta-achievements *contain* a given achievement. This addon builds and uses a reverse index.

## Architecture

### Three-Part System
1. **Dev Generator** (`/mal gendata`) - Scans all achievements, builds reverse-index, outputs to SavedVariables
2. **Shipped Data** (`Data.lua`) - Static reverse-index map shipped with the addon
3. **Runtime Lookup** (`/mal lookup <id>`) + **UI Integration** - Queries the data and displays results

### File Structure
```
MetaAchievementLookup/
├── MetaAchievementLookup.toc    # Addon manifest
├── Data.lua                     # Shipped reverse-index (~10k lines)
└── Main.lua                     # Generator, lookup, UI integration (3 sections)
```

### SavedVariables
- **`MetaAchievementLookup_GenDB`** — Account-level SavedVariables for generator output
  - Stored in: `WTF/<account>/SavedVariables/MetaAchievementLookup.lua`
- **`MetaAchievementLookup_Data`** — Shipped data table (read-only, in `Data.lua`)

## Key WoW API Patterns

### Achievement Criteria Scanning
```lua
-- Criterion type 8 = "Complete Achievement" (CRITERIA_TYPE_ACHIEVEMENT)
local numCriteria = GetAchievementNumCriteria(metaID)
for criteriaIndex = 1, numCriteria do
    local _, criteriaType, _, _, _, _, _, _, _, assetID = GetAchievementCriteriaInfo(metaID, criteriaIndex)
    if criteriaType == 8 then  -- CRITERIA_TYPE_ACHIEVEMENT
        -- assetID is the child achievement ID
    end
end
```

### Progressive Achievement Chains
- **Chains:** Normal → Heroic → Mythic (linked via `GetPreviousAchievement` / `GetNextAchievement`)
- **Challenge:** Meta-achievements reference the base (lowest difficulty) ID, but UI shows the player's highest completed version
- **Solution:** `GetMetasForChain(achID)` walks both directions and deduplicates meta IDs

### Modern ScrollBox System (Retail)
- Uses `AchievementTemplateMixin` with `Init(elementData)` method
- **Button recycling:** Same frame gets re-initialized with different achievement data during scroll
- Must track by achievement ID, not button frame reference
- Call `AchievementFrameAchievements.ScrollBox:FullUpdate(ScrollBoxConstants.UpdateImmediately)` to trigger re-layout

## Code Sections in Main.lua

### Section A: Progressive Chain Helper (lines ~22-68)
```lua
GetMetasForChain(achID) → { metaID1, metaID2, ... }
```
- Walks both `GetPreviousAchievement` and `GetNextAchievement`
- Deduplicates meta IDs across the entire chain
- Used by both lookup command and UI integration

### Section B: Dev Generator (lines ~102-270)
- Chunked scanning: 200 achievements per frame via `C_Timer.NewTicker`
- Progress updates every 500 achievements
- Outputs to scrollable EditBox window + SavedVariables
- Validates achievements with `C_AchievementInfo.IsValidAchievement`

### Section C: Achievement UI Integration (lines ~344-713)
**Components:**
1. **"Required for" button** — Appears on expanded achievements that have meta-achievement parents
2. **Mini-achievement cards** — Display below the selected achievement with icon, name, description, points, completion status
3. **Click handler** — Navigate to meta-achievement via `OpenAchievementFrameToAchievement(id)`

**ScrollBox Integration Strategy:**
- Expand button height so ScrollBox allocates space (no overlap with achievements below)
- Pin original background textures (`Background`, `Glow`, `Highlight`) to natural height (prevent stretching)
- Parent container inside button's extra space below content
- Track `activeAchID` to survive button recycling during scroll
- Guard `RefreshScrollBox()` with `inLayoutUpdate` flag to prevent recursion

## Critical Implementation Details

### Texture Pinning Pattern
```lua
-- Expand button for layout, but constrain textures to original height
local origH = button.MAL_OrigHeight or button:GetHeight()
button:SetHeight(origH + containerHeight)

-- Pin textures to avoid stretch
for _, key in ipairs({"Background", "Glow", "Highlight"}) do
    local tex = button[key]
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
    tex:SetPoint("TOPRIGHT", button, "TOPRIGHT", 0, 0)
    tex:SetHeight(origH)
end
```

### Button Recycling Survival
```lua
-- In AchievementTemplateMixin.Init hook:
if containerVisible and activeAchID == button.id then
    -- This recycled button now shows our expanded achievement
    AttachToButton(button)
end
```

### Avoiding Recursive Layouts
```lua
local inLayoutUpdate = false
local function RefreshScrollBox()
    if inLayoutUpdate then return end
    inLayoutUpdate = true
    AchievementFrameAchievements.ScrollBox:FullUpdate(ScrollBoxConstants.UpdateImmediately)
    inLayoutUpdate = false
end
```

### Collapse Handler Guard
```lua
-- Don't restore height if button is collapsed (Blizzard already set collapsed height)
if not button.collapsed then
    button:SetHeight(button.MAL_OrigHeight)
end
```

## Common Pitfalls

### ❌ Don't: Hide frames mid-click
```lua
row:SetScript("OnClick", function(self)
    HideContainer()  -- ← Aborts handler before navigation!
    OpenAchievementFrameToAchievement(id)
end)
```

### ✅ Do: Let Init hook clean up
```lua
row:SetScript("OnClick", function(self)
    OpenAchievementFrameToAchievement(id)
    -- Init hook auto-cleans when new achievement appears
end)
```

### ❌ Don't: Track by button frame during scroll
```lua
local activeButton = button
-- Button gets recycled for different achievement!
```

### ✅ Do: Track by achievement ID
```lua
local activeAchID = button.id
if containerVisible and activeAchID == button.id then
    -- Re-attach to recycled button
end
```

## Testing Checklist

When making changes, verify:
- [ ] `/mal gendata` completes without errors
- [ ] `/mal lookup <id>` works for achievements with and without meta parents
- [ ] "Required for" button appears only on expanded achievements with meta data
- [ ] Mini cards appear below achievement without overlapping
- [ ] Cards persist during mousewheel scroll
- [ ] Cards close when clicking to navigate
- [ ] Cards close when expanding a different achievement
- [ ] Achievement collapses properly (removes cards, no height stuck)
- [ ] Textures don't stretch (Background/Glow/Highlight stay natural size)
- [ ] No Lua errors in chat or `/console scriptErrors 1`

## Interface Version
- **Current:** 120001 (Retail, The War Within / Midnight era)
- Update `.toc` `Interface` field when new patches release

## Addon Metadata
- **Author:** NickDrew
- **Category:** Achievements
- **Curse Project ID:** 1449682
- **Wago ID:** ZKxZEqNk

## Code Style Preferences
- Use `local function` for all functions
- Prefix addon variables/functions to avoid global namespace pollution
- Comment section headers with `------` dividers
- Use `format()` for string interpolation with color codes
- Prefer explicit nil checks: `if not x then` over `if x == nil then`
- Chunk-based async operations for heavy scans (prevent UI freezes)

## Future Enhancement Ideas
- Add filtering options (completed/incomplete, by expansion)
- Keybind support for "Required for" button
- Minimap button for quick access
- Export data to CSV/JSON for external tools
- Track partial completion (X/Y criteria met)
- Integration with other achievement addons (Overachiever, All The Things)
