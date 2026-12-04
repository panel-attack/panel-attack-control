local consts = require("common.engine.consts")
local ui = require("client.src.ui")

-- whether the checkout places ui elements with the layout solver, by their layoutRules, rather than by x, y, width and
-- height, as checkouts from before it do
local placesByLayoutRules = love.filesystem.getInfo("client/src/ui/LayoutSolver.lua") ~= nil

-- The one element the debugger puts in the game's ui tree: it covers the canvas and hands every touch to the debugger,
-- which draws and lays out its panes itself. It is where the debugger meets the game's ui, which places elements one
-- way on checkouts with the layout solver and another on the beta-based CPU branches.
local DebuggerSurface = {}

---@class DebuggerTouchHandlers
---@field onTouch fun(x: number, y: number)
---@field onDrag fun(x: number, y: number)
---@field onRelease fun(x: number, y: number)

-- A canvas-sized ui element that passes its touches, in canvas pixels, to the handlers
---@param handlers DebuggerTouchHandlers
---@return UiElement
function DebuggerSurface.create(handlers)
  local surface
  if placesByLayoutRules then
    local Layout = require("client.src.ui.Layout")
    surface = ui.UiElement({layoutRules = {sizing = Layout.fixedSize(consts.CANVAS_WIDTH, consts.CANVAS_HEIGHT)}})
  else
    surface = ui.UiElement({x = 0, y = 0, width = consts.CANVAS_WIDTH, height = consts.CANVAS_HEIGHT})
  end
  surface.onTouch = function(_, x, y)
    handlers.onTouch(x, y)
  end
  surface.onDrag = function(_, x, y)
    handlers.onDrag(x, y)
  end
  surface.onRelease = function(_, x, y)
    handlers.onRelease(x, y)
  end
  return surface
end

return DebuggerSurface
