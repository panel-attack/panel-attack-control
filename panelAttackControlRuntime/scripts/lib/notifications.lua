-- Reads the game's notifications the same way on every branch: the one UI system's notification keeps its slide in a
-- field, the earlier one answers it from a method
local notifications = {}

-- How many pixels right of its place the notification is drawn, 0 once it has slid in
---@param notification table a Notification of the running game
---@return number
function notifications.getSlideOffset(notification)
  if notification.getSlideOffset then
    return notification:getSlideOffset()
  end
  return notification.slideOffset
end

return notifications
