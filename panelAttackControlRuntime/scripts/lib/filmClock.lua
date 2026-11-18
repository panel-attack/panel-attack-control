-- Holds the game's clock to a film's: one 60th of a second passes per frame filmed, however long a shot takes,
-- so what is filmed moves on film as it does when played
local FRAME_SECONDS = 1 / 60

-- Holds the clock until the returned function is called
---@return fun() release lets the clock run free again
return function()
  local realGetTime = love.timer.getTime
  local gameUpdate = GAME.update
  local filmTime = realGetTime()
  love.timer.getTime = function()
    return filmTime
  end
  GAME.update = function(self)
    filmTime = filmTime + FRAME_SECONDS
    return gameUpdate(self, FRAME_SECONDS)
  end
  return function()
    love.timer.getTime = realGetTime
    GAME.update = nil
  end
end
