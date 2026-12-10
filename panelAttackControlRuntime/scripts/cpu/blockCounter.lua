-- Counts which blocks of a folder's Lua run, by loading each file with a counter written at the head of every block:
-- each function body, each branch of an if, each loop body, each do and repeat. A line hook counting every line made
-- play some 30 times slower and a full mix take hours; a counter a block costs one table write, so the JIT stays on and
-- play runs at nearly its own speed. A line counts as run when the innermost block holding it ran, which cannot see a
-- block left early by a return, or the right side of an `and` never reached.
--
-- The counters go on the same line as the token they follow, so every line keeps its number and an error still points
-- at the source.

local blockCounter = {}

-- the global the counters write to: a global rather than an upvalue, which a function at the upvalue limit has no room for
blockCounter.GLOBAL = "__CPU_BLOCK_COUNTER"

---Every token of a Lua source that the block structure needs: keywords and names, with strings, comments and numbers
---stepped over so a keyword inside one is never taken for code.
---@param source string
---@return {text: string, line: integer, stop: integer}[]
local function listTokens(source)
  local tokens = {}
  local position, line, length = 1, 1, #source
  local function skipTo(stop)
    local _, newlines = string.gsub(string.sub(source, position, stop), "\n", "")
    line = line + newlines
    position = stop + 1
  end
  local function findLongBracketEnd(at)
    local level = string.match(source, "^%[(=*)%[", at)
    if not level then
      return nil
    end
    local _, stop = string.find(source, "]" .. level .. "]", at, true)

    return stop or length
  end
  while position <= length do
    local character = string.sub(source, position, position)
    if character == "\n" then
      line, position = line + 1, position + 1
    elseif string.find(character, "%s") then
      position = position + 1
    elseif string.sub(source, position, position + 1) == "--" then
      skipTo(findLongBracketEnd(position + 2) or (string.find(source, "\n", position, true) or length + 1) - 1)
    elseif character == "[" and findLongBracketEnd(position) then
      skipTo(findLongBracketEnd(position))
    elseif character == "\"" or character == "'" then
      local at = position + 1
      while at <= length do
        local inside = string.sub(source, at, at)
        if inside == "\\" then
          at = at + 2
        elseif inside == character then
          break
        else
          at = at + 1
        end
      end
      skipTo(at)
    elseif string.find(character, "[%a_]") then
      local word = string.match(source, "^[%w_]+", position)
      tokens[#tokens + 1] = {text = word, line = line, stop = position + #word - 1}
      position = position + #word
    elseif string.find(character, "%d") or (character == "." and string.find(string.sub(source, position + 1, position + 1), "%d")) then
      local number = string.match(source, "^[%w_%.]*[eEpP][%+%-][%w_%.]*", position) or string.match(source, "^[%w_%.]+", position)
      position = position + #number
    else
      tokens[#tokens + 1] = {text = character, line = line, stop = position}
      position = position + 1
    end
  end

  return tokens
end

---Splices a counter after each block's opening token, and returns the source with them and every block found.
---@param source string
---@param firstIndex integer the counter the file's first block takes
---@return string instrumented, table[] blocks each {index, kind, defined, first, last}
function blockCounter.instrument(source, firstIndex)
  local tokens = listTokens(source)
  local blocks, open, inserts = {}, {}, {}
  local function openBlock(kind, after, defined)
    local block = {index = firstIndex + #blocks, kind = kind, defined = defined or after.line, first = after.line}
    blocks[#blocks + 1] = block
    open[#open + 1] = block
    inserts[#inserts + 1] = {at = after.stop, text = " " .. blockCounter.GLOBAL .. "[" .. block.index .. "]=true; "}
  end
  local function closeBlock(token)
    local block = table.remove(open)
    if not block then
      error("unbalanced block closed by " .. token.text .. " on line " .. token.line)
    end
    block.last = token.line
  end
  local index = 1
  while index <= #tokens do
    local token = tokens[index]
    local text = token.text
    if text == "function" then
      local params = index + 1
      while tokens[params].text ~= ")" do
        params = params + 1
      end
      openBlock("function", tokens[params], token.line)
      index = params
    elseif text == "then" or text == "do" or text == "repeat" then
      openBlock(text, token)
    elseif text == "else" then
      closeBlock(token)
      openBlock(text, token)
    elseif text == "elseif" or text == "end" or text == "until" then
      closeBlock(token)
    end
    index = index + 1
  end
  if #open > 0 then
    error("a block opened on line " .. open[#open].first .. " is never closed")
  end

  local parts, from = {}, 1
  for _, insert in ipairs(inserts) do
    parts[#parts + 1] = string.sub(source, from, insert.at)
    parts[#parts + 1] = insert.text
    from = insert.at + 1
  end
  parts[#parts + 1] = string.sub(source, from)

  return table.concat(parts), blocks
end

---Loads every module under folder through the counters from now on. Modules already loaded are dropped so the next
---require loads them counted; what still holds the old ones is not counted, which is why this goes in before any game.
---@param folder string a folder of the game's filesystem, ending in a slash
---@param counted fun(path: string): boolean which files of the folder to count
---@return {files: table<string, table[]>, ran: table<integer, true>, dropped: string[]} counter
function blockCounter.install(folder, counted)
  local counter = {files = {}, ran = {}, dropped = {}, next = 1}
  rawset(_G, blockCounter.GLOBAL, counter.ran)
  local prefix = string.gsub(string.sub(folder, 1, -2), "/", ".") .. "."
  for name in pairs(package.loaded) do
    if string.sub(name, 1, #prefix) == prefix then
      package.loaded[name] = nil
      counter.dropped[#counter.dropped + 1] = name
    end
  end

  local function loadCountedModule(name)
    if string.sub(name, 1, #prefix) ~= prefix then
      return nil
    end
    local path = string.gsub(name, "%.", "/") .. ".lua"
    if not counted(path) or not love.filesystem.getInfo(path, "file") then
      return nil
    end
    local instrumented, blocks = blockCounter.instrument(love.filesystem.read(path), counter.next)
    counter.next = counter.next + #blocks
    counter.files[path] = blocks

    return assert(loadstring(instrumented, "@" .. path))
  end
  table.insert(package.loaders, 2, loadCountedModule)
  counter.loader = loadCountedModule

  return counter
end

---Stops loading modules through the counters.
---@param counter table what install returned
function blockCounter.uninstall(counter)
  for index, loadCountedModule in ipairs(package.loaders) do
    if loadCountedModule == counter.loader then
      table.remove(package.loaders, index)
      break
    end
  end
end

---The lines of a file that ran, from its executable lines and its blocks: a line belongs to the innermost block it sits
---strictly inside, and lines in no block are the file's own, run when it was loaded.
---@param counter table what install returned
---@param path string
---@param executable integer[]
---@return integer[] hit
---@return integer[][] functions each as {defined, last}
---@return integer[] entered
function blockCounter.findLinesRun(counter, path, executable)
  local blocks = counter.files[path]
  local hit, functions, entered = {}, {}, {}
  for _, block in ipairs(blocks or {}) do
    if block.kind == "function" then
      functions[#functions + 1] = {block.defined, block.last}
      if counter.ran[block.index] then
        entered[#entered + 1] = block.defined
      end
    end
  end
  if not blocks then
    return hit, functions, entered
  end
  for _, line in ipairs(executable) do
    local owner
    for _, block in ipairs(blocks) do
      if block.first < line and line < block.last and (not owner or block.first >= owner.first) then
        owner = block
      end
    end
    if not owner or counter.ran[owner.index] then
      hit[#hit + 1] = line
    end
  end

  return hit, functions, entered
end

return blockCounter
