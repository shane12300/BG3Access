-- Read-only snapshot of the game's turn-based mode outside a fight (the bar's EnterFTBButton).
--
-- Nothing is executed, set or pressed: only GetProperty reads and component reads. Each run
-- appends a section to Script Extender/A11y/probe-ftb.txt, so the four states can be compared:
-- free roaming, in the mode on our turn, in the mode during the world's turn, and in a fight.
--
--     Mods.BG3Access.A11yBoot.loadDev("probe-ftb", "PF")
--     Mods.BG3Access.PF.run("roaming")      -- then "mode, our turn", "mode, world's turn", "fight"

local P = {}

local function soft(fn, ...)
    local ok, r = pcall(fn, ...)
    if ok then return r end
    return nil
end
local function str(v) return soft(function() return tostring(v) end) or "?" end

local out = {}
local function w(depth, line) out[#out + 1] = string.rep("  ", depth) .. line end
local function prop(o, name) if o == nil then return nil end return soft(function() return o:GetProperty(name) end) end

local function kids(el)
    local res = {}
    local n = soft(function() return el.VisualChildrenCount end) or 0
    for i = 1, n do
        local c = soft(function() return el:VisualChild(i) end)
        if c then res[#res + 1] = c end
    end
    return res
end
local function walk(root, visit, limit)
    local queue, head = { root }, 1
    while head <= #queue and head <= (limit or 20000) do
        local el = queue[head]; head = head + 1
        if visit(el) == false then return end
        for _, c in ipairs(kids(el)) do queue[#queue + 1] = c end
    end
end
local function widget(name)
    local found
    walk(soft(Ext.UI.GetRoot), function(el)
        local kind = str(soft(function() return el.Type end))
        if kind:match("UIWidget$") and (str(prop(el, "ContextName")) == name or str(prop(el, "Name")) == name) then
            found = el; return false
        end
    end, 4096)
    return found
end
local function list(o, name)
    local c, res = prop(o, name), {}
    local n = soft(function() return #c end) or 0
    for i = 1, n do res[i] = soft(function() return c[i] end) end
    return res
end
local function text(v)
    local s = str(v)
    if s:find("^h%x+g") then
        local t = soft(function() return Ext.Loca.GetTranslatedString(s) end)
        if t and t ~= "" then return t end
    end
    return s
end

-- 1. The components that could say the mode is on, as the client sees them.
local TAGS = { "IsInFTB", "FTBPaused", "FTBParticipant", "FTBRespect", "FTBZoneBlockReason",
    "IsInTurnBasedMode", "IsInCombat", "CombatParticipant", "TurnBased" }
local function entity(e, depth)
    for _, name in ipairs(TAGS) do
        local direct = soft(function() return e[name] end)
        local has = soft(function() return e:HasComponent(name) end)
        w(depth, name .. ": field=" .. str(direct ~= nil) .. " HasComponent=" .. str(has))
    end
    w(depth, "combatHandle=" .. str(soft(function() return e.CombatParticipant.CombatHandle end)))
    w(depth, "FTBParticipant.field_18=" .. str(soft(function() return e.FTBParticipant.field_18 end)))
    w(depth, "FTBZoneBlockReason.Reason=" .. str(soft(function() return e.FTBZoneBlockReason.Reason end)))
    for _, field in ipairs({ "IsActiveCombatTurn", "Removed", "RequestedEndTurn", "TurnActionsCompleted",
        "ActedThisRoundInCombat", "HadTurnInCombat", "CanActInCombat", "Timeout", "PauseTimer",
        "EndTurnHoldTimer", "CombatTeam" }) do
        w(depth, "TurnBased." .. field .. "=" .. str(soft(function() return e.TurnBased[field] end)))
    end
    local res = soft(function() return e.ActionResources.Resources end)
    for id, entries in pairs(res or {}) do
        local name = str(soft(function() return Ext.StaticData.Get(id, "ActionResource").Name end))
        if name == "Movement" or name == "ActionPoint" or name == "BonusActionPoint" or name == "ReactionActionPoint" then
            w(depth, "resource " .. name .. " " .. str(entries[1] and entries[1].Amount) .. "/" .. str(entries[1] and entries[1].MaxAmount))
        end
    end
end

function P.character()
    w(0, "== 1. controlled character ==")
    local me = soft(function()
        for _, e in ipairs(Ext.Entity.GetAllEntitiesWithComponent("ClientControl")) do return e end
    end)
    if me == nil then w(1, "none") return end
    w(1, "name=" .. str(soft(function() return Ext.Loca.GetTranslatedString(me.DisplayName.NameKey.Handle.Handle) end)))
    entity(me, 1)
    w(0, "== 1b. the party ==")
    for _, e in ipairs(soft(function() return Ext.Entity.GetAllEntitiesWithComponent("PartyMember") end) or {}) do
        w(1, str(soft(function() return Ext.Loca.GetTranslatedString(e.DisplayName.NameKey.Handle.Handle) end))
            .. " IsInFTB=" .. str(soft(function() return e.IsInFTB end) ~= nil)
            .. " FTBPaused=" .. str(soft(function() return e.FTBPaused end) ~= nil)
            .. " IsInTurnBasedMode=" .. str(soft(function() return e.IsInTurnBasedMode end) ~= nil)
            .. " activeTurn=" .. str(soft(function() return e.TurnBased.IsActiveCombatTurn end))
            .. " combatHandle=" .. str(soft(function() return e.CombatParticipant.CombatHandle end) ~= nil))
    end
    w(0, "== 1c. how many entities carry each tag ==")
    for _, name in ipairs({ "IsInFTB", "FTBPaused", "FTBParticipant", "IsInTurnBasedMode" }) do
        w(1, name .. " " .. str(soft(function() return #Ext.Entity.GetAllEntitiesWithComponent(name) end)))
    end
end

-- 2. The HUD's own turn state, as a11y-combat-host h.state() reads it in a fight.
local FLAGS = { "FTB", "TurnBased", "Turn", "Combat" }
local function flagged(o, depth, label)
    local all = soft(function() return o:GetAllProperties() end)
    if type(all) ~= "table" then w(depth, label .. ": no properties") return end
    local names = {}
    for k in pairs(all) do
        local name = tostring(k)
        for _, part in ipairs(FLAGS) do if name:find(part, 1, true) then names[#names + 1] = name; break end end
    end
    table.sort(names)
    w(depth, label .. ":")
    for _, name in ipairs(names) do w(depth + 1, name .. " = " .. text(prop(o, name))) end
end

function P.hud()
    w(0, "== 2. HUD turn state ==")
    local model
    for _, name in ipairs({ "HotBar", "Minimap", "ActionResources_c" }) do
        model = prop(widget(name), "DataContext")
        if prop(model, "CurrentPlayer") then w(1, "player from " .. name); break end
    end
    local player = prop(model, "CurrentPlayer")
    if not player then w(1, "no CurrentPlayer (HUD hidden?)") return end
    local vm = prop(player, "SelectedCharacter")
    local pcp = prop(vm, "PlayerCharacterProperties")
    w(1, "pcp.EndTurnRequested=" .. str(prop(pcp, "EndTurnRequested")) .. " player.EndTurnRequested=" .. str(prop(player, "EndTurnRequested")))
    w(1, "selected.IsCurrentTurn=" .. str(prop(vm, "IsCurrentTurn")))
    local inTurn = list(prop(player, "UIData"), "CurrentPartyCharactersInTurn")
    w(1, "UIData.CurrentPartyCharactersInTurn [" .. #inTurn .. "]")
    for i, cvm in ipairs(inTurn) do
        w(2, i .. ": " .. text(prop(cvm, "Name")) .. " IsCurrentTurn=" .. str(prop(cvm, "IsCurrentTurn")))
    end
    flagged(model, 1, "widget model")
    flagged(player, 1, "CurrentPlayer")
    flagged(prop(player, "UIData"), 1, "UIData")
    flagged(vm, 1, "SelectedCharacter")
    flagged(pcp, 1, "PlayerCharacterProperties")
    local combatants = prop(widget("Combatants"), "DataContext")
    w(1, "turn order overlay: " .. (combatants and (#list(combatants, "Combatants") .. " combatants") or "not there"))
    flagged(combatants, 1, "turn order model")
end

-- 3. The bar's buttons, and any text the HUD shows for the mode or for the world's turn.
local BUTTONS = { EnterFTBButton = true, ExitFTBButton = true, EndTurnButton = true, CancelEndTurnButton = true, FleeButton = true }
function P.buttons()
    w(0, "== 3. bar buttons ==")
    local seen = {}
    walk(soft(Ext.UI.GetRoot), function(el)
        local name = str(prop(el, "Name"))
        if BUTTONS[name] then
            seen[name] = true
            w(1, name .. " Visibility=" .. str(prop(el, "Visibility")) .. " IsVisible=" .. str(prop(el, "IsVisible"))
                .. " IsEnabled=" .. str(prop(el, "IsEnabled")) .. " type=" .. str(soft(function() return el.Type end)))
        end
    end)
    for name in pairs(BUTTONS) do if not seen[name] then w(1, name .. " not in the tree") end end
    w(0, "== 4. texts ==")
    w(1, "radial FTB handle = " .. text("h4be39006g604dg47cbg98c4g6cb5238b645d"))
    -- Visible text blocks that mention a turn: the world's turn banner, if the HUD has one.
    local n = 0
    walk(soft(Ext.UI.GetRoot), function(el)
        local kind = str(soft(function() return el.Type end))
        if kind:find("TextBlock", 1, true) and prop(el, "IsVisible") == true then
            local t = text(prop(el, "Text"))
            local low = t:lower()
            if low:find("turn", 1, true) or t:find("ход", 1, true) or t:find("пошаг", 1, true) then
                n = n + 1
                if n <= 40 then w(1, "text: " .. t:sub(1, 160) .. " (" .. str(prop(el, "Name")) .. ")") end
            end
        end
    end)
end

-- 5. The pad's selector, as a11y-world-host reads it in a fight.
function P.pad()
    w(0, "== 5. picking helper ==")
    local ph = soft(Ext.ClientUI.GetPickingHelper, 1)
    w(1, "helper=" .. str(ph ~= nil) .. " selection=" .. str(soft(function() return ph.Selection.field_0_Entity end))
        .. " turnOrder=" .. str(soft(function() return ph.Selection.field_8_TurnOrder end))
        .. " selectable=" .. str(soft(function() return #ph.SelectableObjects end)))
    w(1, "pad owns input=" .. str(soft(function() return not Ext.Navigation.CanOwnInput() and Ext.Graph.CanOwnPad() end)))
end

function P.run(label)
    out = {}
    w(0, "#### " .. str(label or "unlabelled") .. " at " .. str(soft(function() return Ext.Utils.MonotonicTime() end)))
    for _, part in ipairs({ "character", "hud", "buttons", "pad" }) do
        local ok, err = pcall(P[part])
        if not ok then w(0, part .. " error: " .. str(err)) end
    end
    w(0, "")
    local before = soft(Ext.IO.LoadFile, "A11y/probe-ftb.txt") or ""
    Ext.IO.SaveFile("A11y/probe-ftb.txt", before .. table.concat(out, "\n") .. "\n")
    Ext.Utils.Print("[probe-ftb] added " .. #out .. " lines (" .. str(label) .. ")")
    return #out
end

return P
