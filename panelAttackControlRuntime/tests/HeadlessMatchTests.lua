local HeadlessMatch = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMatch")
local FakeComputerPlayers = require("common.tests.engine.FakeComputerPlayers")

-- DummyCpu is the one CPU folder the game ships and a CPU cannot play itself, so the other side is a fake loaded by
-- name the way ComputerPlayer.load finds a folder.
local LEFT_CPU = "DummyCpu"
local RIGHT_CPU = "IdleTestCpu"
package.loaded["common.engine.computerPlayers." .. RIGHT_CPU .. "." .. RIGHT_CPU] = setmetatable({}, {
  __call = function()
    return FakeComputerPlayers.implementation({name = RIGHT_CPU})
  end,
})

-- Two computer players from the game's own folder, played against each other headlessly. What is
-- under test is that the harness drives two named players to a result the way a client would, not
-- who wins: a short match may well be a draw.
local outcome = HeadlessMatch.play(LEFT_CPU, RIGHT_CPU, 20260826, 1200)
assert(outcome == "left" or outcome == "right" or outcome == "draw", "got " .. tostring(outcome))

-- A name that is not a folder under computerPlayers is refused by name rather than played by
-- something else.
local ok, message = pcall(HeadlessMatch.play, "NoSuchCpu", LEFT_CPU, 1, 10)
assert(ok == false)
assert(tostring(message):find("NoSuchCpu", 1, true), "the refusal names the missing player")

-- A caller can watch the match after every frame it runs, to read how each side played rather than only who won.
local watched, lastClock = 0, nil
HeadlessMatch.play(LEFT_CPU, RIGHT_CPU, 20260826, 30, nil, function(match)
  watched = watched + 1
  lastClock = match.stacks[1].clock
end)
assert(watched == 30, "watched every frame, got " .. watched)
assert(lastClock == 30, "watched the match after the frame ran, got clock " .. tostring(lastClock))
