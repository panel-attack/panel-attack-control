-- Finds the instances of given classes that the game still holds, and how it holds each one.
-- It walks everything strongly reachable from the Lua registry: table keys and values, metatables and
-- function upvalues. Weak keys and weak values are skipped since they keep nothing alive, but a strong
-- value in a weakly keyed table is followed, because LuaJIT has no ephemerons: a signal callback that
-- closes over its subscriber keeps that subscriber alive however weak the key is.
---@class LeakCheck
local LeakCheck = {}

-- class tables point their __index at themselves, which tells them apart from their instances
---@param value table
---@return boolean
local function isClassTable(value)
  return rawget(value, "__index") == value
end

-- The name of the first of the classes that value is an instance of, by walking its metatable chain
---@param value table
---@param classes table<string, ClassTable> class tables by the name to report them under
---@return string?
local function findClassName(value, classes)
  if isClassTable(value) then
    return nil
  end
  local metatable = getmetatable(value)
  for _ = 1, 32 do
    if type(metatable) ~= "table" then
      return nil
    end
    for name, classTable in pairs(classes) do
      if metatable == classTable then
        return name
      end
    end
    metatable = getmetatable(metatable)
  end
end

---@param key any
---@return string
local function describeKey(key)
  if type(key) == "string" then
    return "." .. key
  elseif type(key) == "number" then
    return "[" .. key .. "]"
  end
  return "[" .. type(key) .. "]"
end

---@class LeakCheckFinding
---@field class string the name the instance's class was given under
---@field object table
---@field path string the first strong path from the registry the walk found to it

-- Collects garbage, then lists the instances of the classes that are still strongly reachable
---@param classes table<string, ClassTable> class tables by the name to report them under
---@param ignore table? objects that are expected to be alive, as keys; they and everything only they reach are skipped
---@return LeakCheckFinding[]
function LeakCheck.find(classes, ignore)
  collectgarbage("collect")
  collectgarbage("collect")

  local findings = {}
  local seen = {}
  local queue = {}
  seen[seen] = true
  seen[queue] = true
  seen[findings] = true
  seen[classes] = true
  if ignore then
    seen[ignore] = true
    for object in pairs(ignore) do
      seen[object] = true
    end
  end
  -- the script's own thread holds whatever its callers have in hand, which is not the game holding it
  seen[coroutine.running() or seen] = true

  -- each queued object keeps the index of the object that reached it and the step taken, so a path is only
  -- spelled out for the few objects that turn out to be leaks
  local parents, steps = {}, {}
  local function describePath(index)
    local parts = {}
    while index do
      table.insert(parts, 1, steps[index])
      index = parents[index]
    end
    return table.concat(parts)
  end

  local function visit(value, parent, step)
    local valueType = type(value)
    if (valueType ~= "table" and valueType ~= "function" and valueType ~= "userdata") or seen[value] then
      return
    end
    seen[value] = true
    queue[#queue + 1] = value
    parents[#queue], steps[#queue] = parent, step
    if valueType == "table" then
      local class = findClassName(value, classes)
      if class then
        findings[#findings + 1] = {class = class, object = value, index = #queue}
      end
    end
  end

  visit(debug.getregistry(), nil, "registry")
  local head = 1
  while head <= #queue do
    local value = queue[head]
    local metatable = debug.getmetatable(value)
    if metatable then
      visit(metatable, head, ".<metatable>")
    end
    if type(value) == "table" then
      local mode = type(metatable) == "table" and rawget(metatable, "__mode")
      mode = type(mode) == "string" and mode or ""
      local weakKeys, weakValues = mode:find("k") ~= nil, mode:find("v") ~= nil
      for key, entry in next, value do
        if not weakKeys and type(key) ~= "string" and type(key) ~= "number" then
          visit(key, head, ".<key>")
        end
        if not weakValues and type(entry) ~= "string" and type(entry) ~= "number" and type(entry) ~= "boolean" then
          visit(entry, head, describeKey(key))
        end
      end
    elseif type(value) == "function" then
      local index = 1
      while true do
        local name, upvalue = debug.getupvalue(value, index)
        if not name then
          break
        end
        if type(upvalue) == "table" or type(upvalue) == "function" or type(upvalue) == "userdata" then
          local info = debug.getinfo(value, "S")
          visit(upvalue, head, ".<upvalue " .. name .. " of " .. info.short_src .. ":" .. info.linedefined .. ">")
        end
        index = index + 1
      end
    end
    head = head + 1
  end

  for _, finding in ipairs(findings) do
    finding.path = describePath(finding.index)
    finding.index = nil
  end

  return findings
end

return LeakCheck
