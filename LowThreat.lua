-- LowThreat 1.1.0
-- Tells the raid when the tank's own attacks are dodged, parried or missed
-- in the first seconds of a boss fight, so the damage dealers know to wait.
--
-- WoW 1.12 client, Lua 5.0: no '#', no '%' operator, no string.match/gmatch,
-- no select(), no varargs. Event handlers read the globals event / arg1.
-- The addon only reads the combat log and writes one chat line. It never
-- casts, targets or moves anything.

local VERSION = "1.1.0"

local DEFAULTS = {
  enabled  = true,
  chat     = "SAY",                 -- SAY, YELL, PARTY, RAID, RAID_WARNING, CHANNEL, SELF
  channel  = 0,                     -- channel number when chat == "CHANNEL"
  start    = 20,                    -- seconds from the start of the fight
  swap     = 10,                    -- seconds after the boss turns to me (0 = off)
  gap      = 2,                     -- shortest time between two chat lines
  all      = false,                 -- true: every mob counts, not only bosses (for testing)
  bearOnly = true,                  -- druids: only while in bear form
  taunt    = true,                  -- also report a resisted taunt (at any time in the fight)
  swipe    = false,                 -- 1.1.0: a dodged/parried/missed Swipe is not reported (/lt swipe)
  prefix   = "THREAT: LOW THREAT",
}

-- Taunts whose resist is worth a line of its own.
local TAUNTS = {
  ["Growl"] = true, ["Challenging Roar"] = true,
  ["Taunt"] = true, ["Mocking Blow"] = true, ["Challenging Shout"] = true,
  ["Hand of Reckoning"] = true, ["Righteous Defense"] = true,
  ["Earthshaker Slam"] = true,
}

local CHATS = {
  say = "SAY", yell = "YELL", party = "PARTY", raid = "RAID",
  rw = "RAID_WARNING", self = "SELF",
}

local S = {
  fights   = {},      -- [mob name] = { start = t, aggroAt = t, had = bool }
  queue    = {},      -- texts waiting to go out in one line
  queueAt  = 0,
  lastSent = 0,
  tick     = 0,
}

local function DB() return LowThreatDB end

local function say(text)
  DEFAULT_CHAT_FRAME:AddMessage("|cFFFFD700LowThreat|r: " .. text)
end

local function isBoss()
  return UnitClassification("target") == "worldboss" or UnitLevel("target") == -1
end

local function targetCounts()
  if not UnitExists("target") or UnitIsDead("target") then return false end
  if not UnitCanAttack("player", "target") then return false end
  return DB().all or isBoss()
end

-- A druid only tanks in bear form; rage as the power type says so in any language.
local function formOk()
  if not DB().bearOnly then return true end
  local _, class = UnitClass("player")
  if class ~= "DRUID" then return true end
  return UnitPowerType("player") == 1
end

-- Keeps one record per mob for as long as I am in combat.
-- attacked: I just swung at the target, so the fight is on even if the
-- client has not flagged the mob as in combat yet.
local function track(now, attacked)
  if not UnitAffectingCombat("player") and not attacked then
    S.fights = {}
    return nil
  end
  if not targetCounts() then return nil end
  local name = UnitName("target")
  if not name then return nil end
  local mine = UnitIsUnit("targettarget", "player") and true or false
  local f = S.fights[name]
  if not f then
    if not attacked and not UnitAffectingCombat("target") then return nil end
    f = { start = now, aggroAt = 0, had = mine, lostAt = now }
    S.fights[name] = f
    return f
  end
  if mine and not f.had then
    -- A boss that looks away for a cast and back is not a tank swap:
    -- it has to have been on someone else for 3 seconds.
    if now - f.lostAt >= 3 then f.aggroAt = now end
  elseif f.had and not mine then
    f.lostAt = now
  end
  f.had = mine
  return f
end

local function inWindow(f, now)
  if not f then return false end
  local d = DB()
  if now - f.start <= d.start then return true end
  if d.swap > 0 and f.aggroAt > 0 and now - f.aggroAt <= d.swap then return true end
  return false
end

local function send(text)
  local d = DB()
  local c = d.chat
  if c == "SELF" then say(text) return end
  if c == "CHANNEL" then
    if d.channel and d.channel > 0 then
      SendChatMessage(text, "CHANNEL", nil, d.channel)
    else
      say(text)
    end
    return
  end
  if c == "PARTY" and GetNumPartyMembers() == 0 then say(text) return end
  if (c == "RAID" or c == "RAID_WARNING") and GetNumRaidMembers() == 0 then say(text) return end
  if c == "RAID_WARNING" and not (IsRaidLeader() or IsRaidOfficer()) then c = "RAID" end
  SendChatMessage(text, c)
end

local function push(text, now)
  local n = table.getn(S.queue)
  if n == 0 then S.queueAt = now end
  if n < 6 then table.insert(S.queue, text) end
end

-- Attacks that land in the same moment (Maul with its swing) go out as one
-- line, and never more often than the gap allows.
local function flush(now)
  if table.getn(S.queue) == 0 then return end
  if now < S.queueAt + 0.4 then return end
  if now - S.lastSent < DB().gap then return end
  local text = DB().prefix .. " - " .. table.concat(S.queue, ", ")
  S.queue = {}
  S.lastSent = now
  send(text)
end

-- what: "Maul" or "Auto"; how: "dodged", "parried", "missed", "resisted"
local function onAvoid(what, how, mob)
  local d = DB()
  if not d or not d.enabled then return end
  if not mob or mob ~= UnitName("target") then return end
  if not formOk() then return end
  local now = GetTime()
  local f = track(now, true)
  if not f then return end
  if how == "resisted" then
    if d.taunt and TAUNTS[what] then push(what .. " RESISTED", now) end
    return
  end
  if how ~= "dodged" and how ~= "parried" and how ~= "missed" then return end
  -- 1.1.0: Swipe is quiet unless /lt swipe turns it on
  if what == "Swipe" and not d.swipe then return end
  if not inWindow(f, now) then return end
  push(what .. " " .. how, now)
end

local function onCombatLog()
  local msg = arg1
  if not msg then return end
  if event == "CHAT_MSG_COMBAT_SELF_MISSES" then
    -- "You attack. Chromaggus dodges." / "You attack. Chromaggus parries." / "You miss Chromaggus."
    local _, _, mob = string.find(msg, "^You attack%. (.+) dodges%.$")
    if mob then onAvoid("Auto", "dodged", mob) return end
    _, _, mob = string.find(msg, "^You attack%. (.+) parries%.$")
    if mob then onAvoid("Auto", "parried", mob) return end
    _, _, mob = string.find(msg, "^You miss (.+)%.$")
    if mob then onAvoid("Auto", "missed", mob) return end
    return
  end
  -- "Your Maul was dodged by X." / "Your Maul is parried by X." / "Your Growl was resisted by X."
  local _, _, spell, how, who = string.find(msg, "^Your (.-) %a+ (%a+) by (.-)%.$")
  if spell then onAvoid(spell, how, who) return end
  -- "Your Maul missed X."
  _, _, spell, who = string.find(msg, "^Your (.-) missed (.-)%.$")
  if spell then onAvoid(spell, "missed", who) return end
end

local function status()
  local d = DB()
  local where = d.chat
  if where == "CHANNEL" then where = "channel " .. tostring(d.channel) end
  if where == "SELF" then where = "only my own chat window" end
  say("version " .. VERSION .. " - " .. (d.enabled and "ON" or "OFF") .. ", writes to " .. where
    .. ". First " .. d.start .. " sec of a boss fight"
    .. (d.swap > 0 and (", and " .. d.swap .. " sec after the boss turns to me") or "")
    .. ". " .. (d.all and "Every mob counts (test mode). " or "Bosses only. ")
    .. (d.bearOnly and "Druid: bear form only. " or "")
    .. (d.taunt and "Resisted taunts are reported. " or "")
    .. (d.swipe and "Swipe is reported." or "Swipe is not reported."))
  say("text: " .. d.prefix .. " - Maul parried, Auto dodged")
end

local function help()
  say("/lt on | off")
  say("/lt say | yell | party | raid | rw | self | channel <number>   - where the line goes")
  say("/lt start <seconds>   - how long after the pull (now " .. DB().start .. ")")
  say("/lt swap <seconds>    - how long after the boss turns to me, 0 = off (now " .. DB().swap .. ")")
  say("/lt gap <seconds>     - shortest time between two lines (now " .. DB().gap .. ")")
  say("/lt text <words>      - the words in front (now: " .. DB().prefix .. ")")
  say("/lt all               - every mob counts, for testing (now " .. (DB().all and "on" or "off") .. ")")
  say("/lt bear              - druid: bear form only (now " .. (DB().bearOnly and "on" or "off") .. ")")
  say("/lt taunt             - report resisted taunts (now " .. (DB().taunt and "on" or "off") .. ")")
  say("/lt swipe             - report Swipe too (now " .. (DB().swipe and "on" or "off") .. ")")
  say("/lt test              - send one example line now")
end

local function slash(msg)
  local d = DB()
  if not d then return end
  local _, _, cmd, rest = string.find(msg or "", "^%s*(%S*)%s*(.-)%s*$")
  cmd = string.lower(cmd or "")
  rest = rest or ""
  local num = tonumber(rest)
  if cmd == "" then status() say("/lt help shows the commands.") return end
  if cmd == "help" then help() return end
  if cmd == "on" then d.enabled = true status() return end
  if cmd == "off" then d.enabled = false status() return end
  if CHATS[cmd] then d.chat = CHATS[cmd] status() return end
  if cmd == "channel" then
    if num and num >= 1 then
      d.chat, d.channel = "CHANNEL", math.floor(num)
      status()
    else
      say("/lt channel <number>, for example /lt channel 5")
    end
    return
  end
  if cmd == "start" or cmd == "swap" or cmd == "gap" then
    if not num or num < 0 or num > 600 then say("/lt " .. cmd .. " <seconds>") return end
    if cmd == "gap" and num < 1 then num = 1 end
    d[cmd] = num
    status()
    return
  end
  if cmd == "text" then
    if rest == "" then say("/lt text <words>, for example /lt text THREAT: LOW THREAT") return end
    d.prefix = string.sub(rest, 1, 60)
    status()
    return
  end
  if cmd == "all" then d.all = not d.all status() return end
  if cmd == "bear" then d.bearOnly = not d.bearOnly status() return end
  if cmd == "taunt" then d.taunt = not d.taunt status() return end
  if cmd == "swipe" then d.swipe = not d.swipe status() return end
  if cmd == "test" then send(d.prefix .. " - Maul parried (test)") return end
  help()
end

local frame = CreateFrame("Frame", "LowThreatFrame")
frame:RegisterEvent("VARIABLES_LOADED")
frame:RegisterEvent("CHAT_MSG_COMBAT_SELF_MISSES")
frame:RegisterEvent("CHAT_MSG_SPELL_SELF_DAMAGE")
frame:SetScript("OnEvent", function()
  if event == "VARIABLES_LOADED" then
    if type(LowThreatDB) ~= "table" then LowThreatDB = {} end
    for k, v in pairs(DEFAULTS) do
      if LowThreatDB[k] == nil then LowThreatDB[k] = v end
    end
    SLASH_LOWTHREAT1 = "/lowthreat"
    SLASH_LOWTHREAT2 = "/lt"
    SlashCmdList["LOWTHREAT"] = slash
    say("version " .. VERSION .. " loaded. /lt shows the settings.")
    return
  end
  if not LowThreatDB then return end
  onCombatLog()
end)
frame:SetScript("OnUpdate", function()
  if not LowThreatDB or not LowThreatDB.enabled then return end
  S.tick = S.tick + (arg1 or 0)
  if S.tick < 0.1 then return end
  S.tick = 0
  local now = GetTime()
  track(now)
  flush(now)
end)
