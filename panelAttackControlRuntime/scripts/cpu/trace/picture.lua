-- The stack drawn as text, top row first, each cell's colour beside the first letter of its state.
--
-- Every trace command draws the board this way, and the command that explains a run drawing it
-- differently to the command that measured the run is worse than no picture at all.
---@param stack table
---@param options {converting: boolean?, rowDigits: integer?}? converting shows a block's cells as
---the colour they turn into once past their flash, rather than as a block; rowDigits pads the row
---number, for a board tall enough to reach two digits
---@return string
return function(stack, options)
  options = options or {}
  local rowFormat = "  row %" .. (options.rowDigits and tostring(options.rowDigits) or "") .. "d  %s  %s"
  local lines = {}
  for row = stack.height, 1, -1 do
    local cells, states, any = "", "", false
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      local isBlock = panel.isGarbage and not (options.converting and panel.state ~= "normal")
      cells = cells .. (isBlock and "#" or tostring(panel.color))
      states = states .. (panel.state == "normal" and "." or panel.state:sub(1, 1))
      if panel.color ~= 0 then any = true end
    end
    if any then lines[#lines + 1] = string.format(rowFormat, row, cells, states) end
  end

  return table.concat(lines, "\n")
end
