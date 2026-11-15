-- The folder holding every unfused game's save directory, one per identity: ~/Library/Application Support/LOVE on
-- macOS, ~/.local/share/love on Linux. The runtime itself runs unfused, so it is the parent of this game's own.
---@return string
return function()
  return (string.match(love.filesystem.getSaveDirectory(), "^(.*)/[^/]+$"))
end
