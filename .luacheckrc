-- Luacheck configuration for WoW addons
std = "lua51"
max_line_length = 160

-- Allow unused self in methods
self = false

-- Suppress unused argument warnings for hook callbacks
unused_args = false

-- WoW global environment
globals = {
    -- Addon SavedVariables / shipped data
    "MetaAchievementLookup_GenDB",
    "MetaAchievementLookup_Data",

    -- Slash commands
    "SLASH_MAL1",
    "SlashCmdList",
}

read_globals = {
    -- Lua built-ins available in WoW
    "strtrim", "strsplit", "strlower", "strjoin", "strmatch",
    "format", "tinsert", "tremove", "wipe", "min", "max",

    -- WoW Frame API
    "CreateFrame", "UIParent", "UISpecialFrames",
    "hooksecurefunc",

    -- Chat
    "DEFAULT_CHAT_FRAME",

    -- Achievement API
    "GetAchievementInfo",
    "GetAchievementNumCriteria",
    "GetAchievementCriteriaInfo",
    "GetPreviousAchievement",
    "GetNextAchievement",
    "GetCategoryList",
    "GetCategoryNumAchievements",
    "GetGuildCategoryList",
    "OpenAchievementFrameToAchievement",
    "C_AchievementInfo",

    -- Achievement UI (load-on-demand)
    "AchievementTemplateMixin",
    "AchievementFrameAchievements",
    "ScrollBoxConstants",

    -- Tooltip
    "GameTooltip",
    "GameTooltip_Hide",

    -- Font objects
    "GameFontHighlightSmall",

    -- Timer
    "C_Timer",
}
