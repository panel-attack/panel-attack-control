--- Log every scene change, to find a way through the menus
--- Runs until stopped or until --timeout.
return function(bot)
  local previous = nil
  while true do
    local current = bot:scene()
    if current ~= previous then
      bot:log("frame " .. bot:frame() .. " scene " .. tostring(previous) .. " -> " .. tostring(current))
      previous = current
    end
    bot:wait(1)
  end
end
