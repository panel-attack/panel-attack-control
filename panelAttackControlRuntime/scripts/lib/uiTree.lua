-- Finds UI elements in a tree of them and asks what has the focus, on the UI of every checkout.
local uiTree = {}

-- The first element in the tree the predicate accepts, parents before children
---@param element table the tree's root
---@param predicate fun(element: table): boolean
---@return table?
function uiTree.findElement(element, predicate)
  if predicate(element) then
    return element
  end
  for _, child in ipairs(element.children or {}) do
    local found = uiTree.findElement(child, predicate)
    if found then
      return found
    end
  end
end

-- The element findElement finds, for one the screen is known to have
---@param element table the tree's root
---@param predicate fun(element: table): boolean
---@return table
function uiTree.getElement(element, predicate)
  return assert(uiTree.findElement(element, predicate), "no element of the tree is the one looked for")
end

-- Whether an element has the focus of the input source, on the per input source API or the older boolean field
---@param element table
---@param inputSource table?
---@return boolean
function uiTree.isFocused(element, inputSource)
  if type(element.hasFocus) == "function" then
    return element:hasFocus(inputSource)
  end
  return element.hasFocus == true
end

return uiTree
