--- Open General, Graphics and Audio under Settings and change a setting on each with the keyboard
--- Each shows its settings in the pane beside the Settings list and opening it moves into that pane. Flips Show FPS with select,
--- steps Save replays publicly with right, raises the master volume with right, checks each reached config and puts it back,
--- photographing every menu. Needs a checkout whose settings menus change settings in place.
--- @arg language a language code such as GE or JP to show the menus in, the profile's language by default
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

---@param bot ScriptBot
---@param entry string
local function selectRow(bot, entry)
  if not bot:selectEntry(entry, {exact = true}) then
    bot:fail("no row " .. entry .. ", highlighted: " .. tostring(bot:selectedText()))
  end
end

---@param bot ScriptBot
---@param entry string
local function openRow(bot, entry)
  selectRow(bot, entry)
  bot:tap("return", 20)
end

return function(bot)
  menus.toMainMenu(bot)
  local language = bot:arg("language")
  if language then
    GAME:setLanguage(language)
    bot:wait(5)
  end
  openRow(bot, "menu_settings")

  selectRow(bot, "op_general")
  bot:shot("general-previewed")
  bot:tap("return", 20)
  bot:shot("general")
  selectRow(bot, "op_fps")
  local fps = config.show_fps
  bot:tap("return", 10)
  bot:log("Show FPS went from " .. tostring(fps) .. " to " .. tostring(config.show_fps))
  if config.show_fps == fps then
    bot:fail("select didn't flip Show FPS")
  end
  bot:shot("general-fps-flipped")
  bot:tap("return", 10)
  selectRow(bot, "op_replay_public")
  local replays = config.save_replays_publicly
  bot:tap("right", 10)
  bot:log("Save replays publicly went from " .. tostring(replays) .. " to " .. tostring(config.save_replays_publicly))
  if config.save_replays_publicly == replays then
    bot:fail("right didn't change Save replays publicly")
  end
  bot:shot("general-replays-changed")
  bot:tap("left", 10)
  bot:tap("escape", 20)

  openRow(bot, "op_graphics")
  bot:shot("graphics")
  selectRow(bot, "op_shakeIntensity")
  bot:shot("graphics-shake-selected")
  bot:tap("escape", 20)

  openRow(bot, "op_audio")
  selectRow(bot, "op_vol")
  local volume = config.master_volume
  bot:tap("right", 10)
  bot:log("Master volume went from " .. tostring(volume) .. " to " .. tostring(config.master_volume))
  if config.master_volume <= volume and volume < 100 then
    bot:fail("right didn't raise the master volume")
  end
  bot:shot("audio")
  bot:tap("left", 10)
  bot:tap("escape", 20)
  bot:quit()
end
