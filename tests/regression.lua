-- Run from the addon directory with Lua 5.1, or with tests/run.py and lupa.
local frames, tickers, messages, hooks = {}, {}, {}, {}
local methods = {}
local noop = function() end
function methods:SetScript(event, fn) self.scripts[event] = fn end
function methods:RegisterEvent(event) self.events[event] = true end
function methods:UnregisterEvent(event) self.events[event] = nil end
function methods:SetHeight(h) self.height = h end
function methods:GetHeight() return self.height or 100 end
function methods:SetWidth(w) self.width = w end
function methods:GetWidth() return self.width or 640 end
function methods:SetSize(w,h) self.width,self.height = w,h end
function methods:GetParent() return self.parent end
function methods:GetFrameLevel() return 1 end
function methods:SetText(t) self.text = t end
function methods:SetHyperlink(link) self.link = link end
function methods:GetFont() return 'font', 12, '' end
function methods:SetShown(show) if show then self:Show() else self:Hide() end end
function methods:Show() self.shown = true end
function methods:Hide()
    local wasShown = self.shown
    self.shown = false
    if wasShown and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function methods:IsShown() return self.shown end
local function object(parent)
    return setmetatable({parent=parent, scripts={}, events={}, shown=true}, {__index=methods})
end
for _, name in ipairs({'SetPoint','ClearAllPoints','SetAllPoints','SetBackdrop','SetBackdropColor','SetBackdropBorderColor',
    'SetClampedToScreen','SetFrameStrata','SetScrollChild','SetVerticalScroll','SetFrameLevel',
    'SetJustifyH','SetJustifyV','SetWordWrap','SetMaxLines','SetTextColor','SetTexture','SetTexCoord',
    'SetColorTexture','SetDesaturated','SetAlpha','SetHighlightTexture','SetFont','SetOwner',
    'SetMovable','EnableMouse','RegisterForDrag','StartMoving','StopMovingOrSizing','SetMultiLine',
    'SetAutoFocus','SetFontObject','ClearFocus','SetFocus','HighlightText','SetCursorPosition'}) do
    methods[name] = noop
end
function methods:SetPoint(...) self.point = {...} end
function methods:IsVisible() return self.shown end
function methods:GetEffectiveScale() return self.scale or 1 end
function methods:GetBottom() return self.bottom or 600 end
function methods:GetLeft() return self.left or 900 end
function methods:CreateTexture() return object(self) end
function methods:CreateFontString() return object(self) end
function methods:GetFontString() return object(self) end
function methods:GetHighlightTexture() return object(self) end
function CreateFrame(kind,name,parent)
    local frame=object(parent); frame.kind=kind
    frames[#frames+1]=frame
    if name then _G[name]=frame end
    return frame
end
UIParent=object()
AchievementFrame=object()
AchievementTemplateMixin={Init=noop}
function hooksecurefunc(_,name,fn) hooks[#hooks+1]={name=name,fn=fn} end
GameTooltip=setmetatable({}, {__index=function() error('Shared tooltip accessed') end})
AchievementFrameAchievements={ScrollBox={FullUpdate=function() error('Blizzard list rebuilt') end}}
UISpecialFrames={}; SlashCmdList={}
format=string.format; tinsert=table.insert; strlower=string.lower
function strtrim(s) return s:match('^%s*(.-)%s*$') end
function strsplit(_,s) return s:match('^(%S*)%s*(.*)$') end
DEFAULT_CHAT_FRAME={AddMessage=function(_,msg) messages[#messages+1]=msg end}
local combat=false
function InCombatLockdown() return combat end
C_Timer={NewTicker=function(_,fn)
    local ticker={callback=fn,Cancel=function(self) self.cancelled=true end}
    tickers[#tickers+1]=ticker; return ticker
end}
local categories={[1]={11,100,103},[2]={102}}
local prev={[11]=10,[101]=100}
local nxt={[10]=11,[100]=101}
function GetCategoryList() return {1} end
function GetGuildCategoryList() return {2} end
function GetCategoryNumAchievements(id,all) assert(all); return #categories[id] end
function GetPreviousAchievement(id) return prev[id] end
function GetNextAchievement(id) return nxt[id] end
local criteria={[100]={10,10},[101]={11},[102]={10},[103]={false}}
function GetAchievementInfo(id,index)
    if index then id=categories[id][index] end
    if id == 900 then return nil end
    return id,'Achievement '..id,10,false,0,0,0,'Description',0,123
end
function GetAchievementNumCriteria(id)
    if id==105 then return nil end
    return #(criteria[id] or {})
end
function GetAchievementCriteriaInfo(id,index)
    local child=criteria[id][index]
    if child == false then error('temporarily unavailable') end
    -- The child asset ID is return #8; later IDs must never be used as children.
    return 'Criterion',8,false,0,1,'',0,child,99999
end
function GetAchievementLink(id) return 'achievement:'..id end
MetaAchievementLookup_Data={[999]={100},[10]={900},[88]={103},[77]={104},[66]={105}}
dofile('Main.lua')
local loader=frames[#frames]
assert(#hooks==1, 'one hook for preloaded UI')
loader.scripts.OnEvent(loader,'ADDON_LOADED','Blizzard_AchievementUI')
assert(#hooks==1, 'load event must not duplicate hooks')
loader.scripts.OnEvent(loader,'PLAYER_LOGIN')
assert(#tickers==1)
SlashCmdList.MAL('gendata')
assert(#tickers==1, 'concurrent generator must be rejected')
combat=true; tickers[1].callback()
assert(MetaAchievementLookup_Data[999], 'scan must pause in combat')
combat=false
local function finish()
    local ticker=tickers[#tickers]
    for _=1,100 do
        if ticker.cancelled then return end
        ticker.callback()
    end
    error('scan did not terminate')
end
finish()
assert(not MAL_OutputFrame, 'automatic scan must not open an export window')
assert(MetaAchievementLookup_Data==MetaAchievementLookup_GenDB)
assert(not MetaAchievementLookup_Data[999], 'obsolete relationship must be removed')
assert(table.concat(MetaAchievementLookup_Data[10],',')=='100,102,900', 'dedupe, guild, unavailable fallback')
assert(MetaAchievementLookup_Data[11][1]==101, 'unlisted progressive tier must be scanned')
assert(MetaAchievementLookup_Data[88][1]==103, 'failed criteria query must preserve fallback')
assert(MetaAchievementLookup_Data[77][1]==104, 'zero criteria on known meta keeps fallback')
assert(MetaAchievementLookup_Data[66][1]==105, 'nil criteria count keeps fallback')
SlashCmdList.MAL('gendata'); finish()
assert(MAL_OutputFrame.editBox.text:find('%[11%] = { 101 }'), 'export contains refreshed data')
print('PASS: refresh, combat pause, duplicate scans, chain tiers, guild, fallback, export')

for _, input in ipairs({'lookup -1','lookup 1.5','lookup 1e309','lookup wat'}) do
    SlashCmdList.MAL(input); assert(messages[#messages]:find('Usage:'))
end
prev[10]=11; nxt[11]=10 -- malformed cycles must terminate
SlashCmdList.MAL('lookup 11')
assert(messages[#messages]:find('Total: 4'))
print('PASS: input validation and cycle-safe chain lookup')

local button=object(AchievementFrame); button.id=11; button.height=123
hooks[1].fn(button)
local required=frames[#frames]
assert(required.text=='Required for' and required.shown)
required.scripts.OnClick(required)
assert(MAL_MetaPanel.shown and button.height==123, 'cards must not resize Blizzard rows')
local row
for _, f in ipairs(frames) do if f.achievementID then row=f; break end end
assert(row)
local opened
ShowAchievementFrameForAchievement=function(id) opened=id end
row.scripts.OnClick(row); assert(opened==row.achievementID)
ShowAchievementFrameForAchievement=nil; opened=nil
OpenAchievementFrameToAchievement=function(id) opened=id end
row.scripts.OnClick(row); assert(opened==row.achievementID)
OpenAchievementFrameToAchievement=nil
row.scripts.OnClick(row); assert(messages[#messages]:find('unavailable'))
row.scripts.OnEnter(row); assert(MAL_MetaTooltip.link=='achievement:'..row.achievementID)
row.scripts.OnLeave(row); assert(not MAL_MetaTooltip.shown)
required.scripts.OnClick(required); assert(not MAL_MetaPanel.shown)
required.scripts.OnClick(required); assert(MAL_MetaPanel.shown)
MAL_MetaPanel.scripts.OnUpdate(MAL_MetaPanel,0.2)
assert(MAL_MetaPanel.point[2]==AchievementFrame and MAL_MetaPanel.point[3]=='BOTTOMRIGHT' and MAL_MetaPanel.width==420)
ACAU_MainPanel=object(UIParent); ACAU_MainPanel.width=460; ACAU_MainPanel.bottom=400
MAL_MetaPanel.scripts.OnUpdate(MAL_MetaPanel,0.2)
assert(MAL_MetaPanel.point[2]==AchievementFrame and MAL_MetaPanel.point[3]=='BOTTOMRIGHT' and MAL_MetaPanel.width==420, 'ACA must never affect panel placement')
assert(MAL_MetaPanel.subtitle.text:find('Required for') and MAL_MetaPanel.footer.text:find('Click to open'))
print('PASS: fixed Achievement window docking, independent of ACA')
button.id=102; hooks[1].fn(button); assert(not MAL_MetaPanel.shown, 'new selection closes old cards')
print('PASS: modern/legacy navigation, isolated tooltip, card toggle and selection')

dofile('Data.lua')
local entries, edges=0,0
for child,parents in pairs(MetaAchievementLookup_Data) do
    assert(type(child)=='number' and child>0 and child%1==0)
    entries=entries+1
    local seen={}
    for _,parent in ipairs(parents) do
        assert(type(parent)=='number' and parent>0 and parent%1==0 and not seen[parent])
        seen[parent]=true; edges=edges+1
    end
end
print(string.format('PASS: shipped fallback integrity (%d children, %d links)',entries,edges))
