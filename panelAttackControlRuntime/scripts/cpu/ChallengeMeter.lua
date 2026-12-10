-- What a challenge game measures besides who won: what held the player's stack up while it stood topped out, the
-- panels it had left to spend, what it sent and what of that reached the challenger.
--
-- Read off the stacks after every frame and through the signals the client's own analytics listen to, so a game
-- measured plays the same frames as a game that is not. The words are the game's docs/Glossary.md.

local class = require("common.lib.class")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")

-- how many frames up to a death its snapshot shows
local HISTORY = 30

-- What holds a topped-out frame up, the first of these that applies, and the letter a death snapshot shows it as.
-- A frame that is not topped out shows as a dot.
local COVERS = {"stop", "shake", "active", "swap", "none"}
local LETTERS = {stop = "S", shake = "K", active = "A", swap = "W", none = "!"}

---What holds a topped-out stack up, read after a frame, and how many more frames that is guaranteed for.
---
---Stop is stop time itself, the only stop the health drain reads. Pre-stop holds the stack up through the panels it
---is popping, so a frame in pre-stop counts as active, but it does guarantee its frames and the stop after them, so
---it counts toward cover. Active panels and a queued swap on their own promise nothing past the next frame.
---
---Read after the frame, so it is what the next frame starts from: that frame counts its stop or shake down by one
---before it decides whether to drain health, and it takes its rise lock from the active panels and the queued swap
---as they stand here.
---@param stack table
---@return string by one of ChallengeMeter.COVERS
---@return integer cover pre-stop and stop together, or shake, whichever is longer
local function getCover(stack)
  local cover = math.max(stack.pre_stop_time + stack.stop_time, stack.shake_time)
  if stack.stop_time > 0 then
    return "stop", cover
  elseif stack.shake_time > 0 then
    return "shake", cover
  elseif stack:hasActivePanels() then
    return "active", cover
  elseif stack:swapQueued() then
    return "swap", cover
  end

  return "none", cover
end

---The colored panels on the board that can still be matched: garbage, and panels already matched and on their way
---out, are not stock.
---@param stack table
---@return integer
local function countPanelStock(stack)
  local stock = 0
  for row = 1, stack.height do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.color ~= 0 and not panel.isGarbage and panel.state ~= "matched" and panel.state ~= "popping"
      and panel.state ~= "popped" then
        stock = stock + 1
      end
    end
  end

  return stock
end

---@class ChallengeMeter
---@field stack table the player's stack
---@field challenger table the stage's SimulatedStack
---@field closeCover integer the cover at or under which a topped-out frame is a close call
---@field frames integer
---@field toppedOut integer
---@field by table<string, integer> topped-out frames by what held them up
---@field thin integer topped-out frames with no cover, held up only by active panels or a queued swap
---@field closeCalls integer topped-out frames with closeCover or less, thin and unprotected ones included
---@field lowestCover integer? the least cover of a topped-out frame that was not thin
---@field stretch integer the topped-out frames in a row up to this one
---@field longestStretch integer
---@field stockMin integer
---@field stockSum integer
---@field stockMinToppedOut integer?
---@field sent number garbage lines sent, counted as the client's analytics count them
---@field received number lines the challenger's health took from that garbage
---@field wasted integer frames the challenger ran below the height it starts losing at
---@field history {by: string?, cover: integer}[] the last HISTORY frames, oldest first
---@overload fun(stack: table, challenger: table, closeCover: integer): ChallengeMeter
local ChallengeMeter = class(
  ---Starts measuring a game. Make it after match:start(), before the first frame.
  ---@param meter ChallengeMeter
  ---@param stack table
  ---@param challenger table
  ---@param closeCover integer
  function(meter, stack, challenger, closeCover)
    meter.stack, meter.challenger, meter.closeCover = stack, challenger, closeCover
    meter.frames, meter.toppedOut, meter.by, meter.thin, meter.closeCalls = 0, 0, {}, 0, 0
    meter.stretch, meter.longestStretch, meter.stockMin, meter.stockSum = 0, 0, math.huge, 0
    meter.sent, meter.received, meter.wasted, meter.history = 0, 0, 0, {}
    for _, by in ipairs(COVERS) do
      meter.by[by] = 0
    end

    -- client/src/analytics.lua: a combo's pieces, a 3 wide one half a line; one line a metal piece; an xN chain N-1
    -- lines when it ends
    stack:connectSignal("matched", meter, function(_, _, _, _, comboSize, metalCount)
      meter.sent = meter.sent + (comboSize > 3 and stack.getEstimatedGarbageLinesForCombo(comboSize) or 0)
                   + math.max(0, metalCount - 2)
    end)
    stack.outgoingGarbage:connectSignal("chainEnded", meter, function(_, chain)
      meter.sent = meter.sent + #chain.linkTimes
    end)

    -- The health engine takes its garbage in the middle of the challenger's frame, and the queue it takes it from is
    -- empty again by the end of it, so what each piece added is read around the call instead. The wrapper hands the
    -- call on unchanged.
    local health = challenger.healthEngine
    local receiveGarbage = health.receiveGarbage
    health.receiveGarbage = function(self, frameToReceive, garbage)
      local before = self.currentLines
      receiveGarbage(self, frameToReceive, garbage)
      meter.received = meter.received + self.currentLines - before
    end
  end
)

ChallengeMeter.COVERS = COVERS

---Reads one frame. Call it after every HeadlessMatch.runFrame.
function ChallengeMeter:measure()
  local stack = self.stack
  self.frames = self.frames + 1
  local stock = countPanelStock(stack)
  self.stockMin, self.stockSum = math.min(self.stockMin, stock), self.stockSum + stock

  local by, cover
  if stack:isToppedOut() then
    by, cover = getCover(stack)
    self.toppedOut = self.toppedOut + 1
    self.by[by] = self.by[by] + 1
    if cover > 0 then
      self.lowestCover = math.min(self.lowestCover or cover, cover)
    elseif by ~= "none" then
      self.thin = self.thin + 1
    end
    if cover <= self.closeCover then
      self.closeCalls = self.closeCalls + 1
    end
    self.stretch = self.stretch + 1
    self.longestStretch = math.max(self.longestStretch, self.stretch)
    self.stockMinToppedOut = math.min(self.stockMinToppedOut or stock, stock)
  else
    self.stretch = 0
  end
  self.history[#self.history + 1] = {by = by, cover = cover or 0}
  if #self.history > HISTORY then
    table.remove(self.history, 1)
  end

  local health = self.challenger.healthEngine
  if self.challenger.stopWatchIsRunning and health.currentLines < health.height then
    self.wasted = self.wasted + 1
  end
end

---The last frames as one token each, oldest first: what held the stack up and the cover it had, or a dot for a
---frame it was not topped out.
---@return string
function ChallengeMeter:describeProtection()
  local tokens = {}
  for index, frame in ipairs(self.history) do
    tokens[index] = frame.by and (LETTERS[frame.by] .. frame.cover) or "."
  end

  return table.concat(tokens, " ")
end

---What the game measured, for its line and the run's JSON. A death snapshot is only taken for a game the stack lost.
---@param died boolean
---@return table
function ChallengeMeter:report(died)
  local stack, health = self.stack, self.challenger.healthEngine
  local stock = countPanelStock(stack)
  local report = {
    toppedOut = self.toppedOut,
    by = self.by,
    thin = self.thin,
    closeCalls = self.closeCalls,
    lowestCover = self.lowestCover,
    longestToppedOut = self.longestStretch,
    stock = {min = self.stockMin, mean = self.stockSum / self.frames, minToppedOut = self.stockMinToppedOut,
             atEnd = stock},
    sent = self.sent,
    -- GPM counts the countdown, as the client's does
    gpm = self.sent / (stack.clock / 3600),
    received = self.received,
    wasted = self.wasted,
    challengerLeft = health.framesToppedOutToLose,
  }
  if died then
    report.death = {frame = self.frames, clock = stack.clock, protection = self:describeProtection(), stock = stock,
                    incoming = stack.incomingGarbage:len(), board = picture(stack)}
  end

  return report
end

return ChallengeMeter
