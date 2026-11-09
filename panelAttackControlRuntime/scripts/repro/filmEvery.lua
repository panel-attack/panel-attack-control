-- Films the game into out from now until the returned stop is called: a PNG every few frames, with
-- frames.tsv beside them holding each shot's scene, net client state, love.timer time and caption.
-- Does nothing without out.
---@param bot ScriptBot
---@param out string?
---@param every integer frames between shots
---@param caption (fun(): string)? what each shot's caption says
---@return fun() stop
return function(bot, out, every, caption)
  if not out then
    return function() end
  end
  os.execute("mkdir -p '" .. out .. "'")
  local tsv = io.open(out .. "/frames.tsv", "w")
  local recording = true
  local frame = 0
  local shots = 0
  bot:watch(function()
    if not recording then
      return
    end
    frame = frame + 1
    if frame % every == 0 then
      shots = shots + 1
      bot:shot(string.format("%s/%05d.png", out, shots))
      tsv:write(shots, "\t", tostring(bot:scene()), "\t", tostring(GAME.netClient.state), "\t",
        string.format("%.3f", love.timer.getTime()), "\t", caption and caption() or "", "\n")
      if shots % 10 == 0 then
        collectgarbage("collect")
      end
    end
  end)
  return function()
    recording = false
    tsv:close()
    bot:log("filmed " .. shots .. " shots into " .. out)
  end
end
