-- Finds the functions a diff defines whose names break the naming rules in CONTRIBUTING.md: a name starts with a verb or
-- a question word, so a reader tells from a call alone whether it acts or answers, and has no _ in it. A name the diff
-- also removes is an edited or moved function and keeps its name. The rules and this check are the game's own
-- (panel-game's tools/lint); fed a diff of every file, it checks the whole repository.
local FunctionNameLint = {}

-- Words a name may start with that say it answers rather than acts; CONTRIBUTING.md says what each promises
local QUESTION_WORDS = {
  "get", "find", "count", "list", "is", "has", "can", "should", "was", "were", "are", "does", "did", "will", "needs",
  "contains", "exists", "supports", "to", "from",
}

-- Words a name may start with that say when it runs or what it makes
local KIND_WORDS = {"on", "new", "custom", "test"}

-- Verbs a name may start with. A verb missing here is added in the commit that first uses it; a word that is mostly a noun
-- (title, score, color, icon, size of a thing) stays out, since a name starting with it reads as the thing, not the act.
local VERBS = {
  "abandon", "abort", "accept", "access", "accumulate", "acquire", "activate", "adapt", "add", "adjust", "advance",
  "aim", "align", "allocate", "allow", "alter", "analyze", "animate", "annotate", "announce", "append", "apply",
  "approve", "archive", "arrange", "ask", "assemble", "assert", "assign", "attach", "attempt", "authenticate",
  "authorize", "await", "award", "bake", "ban", "beat", "begin", "bind", "blend", "blink", "block", "boot", "bounce",
  "break", "bring", "broadcast", "browse", "build", "bump", "bundle", "cache", "calculate", "call", "cancel", "capture",
  "carry", "cast", "catch", "center", "challenge", "change", "charge", "check", "choose", "claim", "clamp", "clean",
  "cleanup", "clear", "click", "clip", "clone", "close", "collapse", "collect", "combine", "commit", "compare",
  "compile", "complete", "compose", "compress", "compute", "concat", "configure", "confirm", "connect", "consume",
  "continue", "convert", "copy", "correct", "cover", "crash", "create", "crop", "cut", "deactivate", "debounce",
  "decide", "declare", "decode", "decompress", "decrement", "deduplicate", "defeat", "defer", "define", "deinit",
  "deinitialize", "delay", "delete", "deliver", "deny", "deregister", "derive", "describe", "deserialize", "destroy",
  "detach", "detect", "determine", "dim", "disable", "discard", "disconnect", "discover", "dismiss", "dispatch",
  "dispose", "distribute", "divide", "do", "download", "drag", "drain", "draw", "drop", "dump", "duplicate", "ease",
  "edit", "eject", "emit", "empty", "enable", "encode", "end", "enforce", "enqueue", "ensure", "enter", "enumerate",
  "erase", "escape", "estimate", "evaluate", "evict", "exchange", "exclude", "execute", "exit", "expand", "expect",
  "expire", "explain", "explore", "export", "expose", "extend", "extract", "fade", "fail", "fall", "feed", "fetch",
  "fill", "film", "filter", "finalize", "finish", "fire", "fit", "fix", "flash", "flatten", "flip", "flush", "focus",
  "fold", "follow", "force", "forget", "format", "forward", "freeze", "gather", "generate", "give", "go", "grab",
  "grant", "group", "grow", "guard", "guess", "halt", "handle", "hash", "hide", "highlight", "hit", "hold", "hook",
  "ignore", "import", "include", "increase", "increment", "infer", "init", "initialize", "inject", "insert", "inspect",
  "install", "instrument", "interpolate", "invalidate", "invert", "invoke", "isolate", "iterate", "join", "jump",
  "keep", "kick", "kill", "land", "launch", "lay", "leave", "lerp", "let", "limit", "load", "localize", "locate",
  "lock", "log", "login", "logout", "look", "loop", "lower", "make", "manage", "map", "mark", "measure", "merge",
  "migrate", "mirror", "mix", "modify", "mount", "move", "multiply", "mute", "navigate", "normalize", "note", "notify",
  "observe", "obtain", "occupy", "offer", "open", "order", "override", "overwrite", "pack", "pad", "paint", "park",
  "parse", "pass", "paste", "patch", "pause", "peek", "perform", "persist", "photograph", "pick", "pin", "place",
  "plan", "play", "poll", "pop", "populate", "precompute", "prefer", "prefetch", "preload", "prepare", "prepend",
  "preserve", "press", "prettify", "prevent", "print", "printf", "process", "produce", "promote", "prompt", "propagate",
  "protect", "provide", "prune", "publish", "pull", "pump", "push", "put", "quantize", "queue", "quit", "quote",
  "raise", "randomize", "reach", "react", "read", "readback", "ready", "rearrange", "reassign", "rebuild",
  "recalculate", "receive", "reconcile", "reconnect", "record", "recover", "redirect", "redraw", "reduce", "refresh",
  "refuse", "regenerate", "register", "reject", "release", "reload", "remember", "remove", "rename", "render",
  "reorder", "repair", "repeat", "replace", "report", "request", "require", "rerun", "reserve", "reset", "resign",
  "resize", "resolve", "respond", "restart", "restore", "restrict", "resume", "retry", "return", "reveal", "reverse",
  "revert", "rewind", "rewrite", "roll", "rollback", "rotate", "route", "run", "sample", "sanitize", "save", "scale",
  "scan", "schedule", "scroll", "search", "seat", "seek", "select", "send", "separate", "serialize", "serve", "set",
  "settle", "setup", "shake", "share", "shift", "shoot", "show", "shrink", "shuffle", "shutdown", "sign", "silence",
  "simulate", "skip", "sleep", "slice", "slide", "snap", "solve", "sort", "spawn", "spectate", "split", "squash",
  "start", "step", "stop", "store", "stretch", "strip", "submit", "subscribe", "substitute", "subtract", "suggest",
  "sum", "summarize", "supply", "suppress", "swap", "switch", "sync", "synchronize", "take", "tally", "tap", "taunt",
  "tell", "terminate", "throttle", "tick", "toggle", "trace", "track", "train", "transfer", "transform", "translate",
  "trap", "traverse", "trigger", "trim", "truncate", "try", "turn", "tween", "undo", "unfold", "uninstall", "unload",
  "unlock", "unmount", "unmute", "unpack", "unpause", "unregister", "unrestrict", "unsubscribe", "update", "upgrade",
  "upload", "use", "validate", "verify", "visit", "wait", "wake", "walk", "warn", "watch", "win", "withdraw", "wrap",
  "write", "yield",
}

-- Names LÖVE calls by, all lowercase, which a table forwarding them keeps
local LOVE_CALLBACKS = {
  "draw", "update", "load", "keypressed", "keyreleased", "textinput", "textedited", "mousepressed", "mousereleased",
  "mousemoved", "wheelmoved", "joystickpressed", "joystickreleased", "joystickaxis", "joystickhat", "joystickadded",
  "joystickremoved", "gamepadpressed", "gamepadreleased", "gamepadaxis", "touchpressed", "touchreleased", "touchmoved",
  "resize", "focus", "mousefocus", "visible", "quit", "filedropped", "directorydropped", "lowmemory", "displayrotated",
  "threaderror", "errorhandler", "errhand", "run", "conf",
}

-- Files whose functions are tests, which name their helpers as they read best
local SKIPPED_PATHS = {
  "^panelAttackControlRuntime/tests/", "^panelAttackControlRuntime/cpu/tests/", "^lint/FunctionNameLintTests%.lua$",
}

-- What the game's state-based CPU tells the observers it is given, by name (StateBasedCPU/Watchers.lua), so the
-- observers in OBSERVER_FOLDER have to keep them
local OBSERVER_CALLBACKS = {"offered", "ranked", "decided", "committed", "projected", "refused", "pressed"}
local OBSERVER_FOLDER = "panelAttackControlRuntime/scripts/cpu/stateBased/"

local isStartingWord = {}
for _, list in ipairs({QUESTION_WORDS, KIND_WORDS, VERBS}) do
  for _, word in ipairs(list) do
    isStartingWord[word] = true
  end
end
local isLoveCallback = {}
for _, name in ipairs(LOVE_CALLBACKS) do
  isLoveCallback[name] = true
end
local isObserverCallback = {}
for _, name in ipairs(OBSERVER_CALLBACKS) do
  isObserverCallback[name] = true
end

---@class FunctionNameProblem
---@field path string the file, from the repository's root
---@field line integer the line of the function in the file after the change
---@field name string the function's own name, without the table it is on
---@field message string what is wrong and what to do

---@param path string
---@return boolean
local function isSkipped(path)
  if not path:find("%.lua$") then
    return true
  end
  for _, pattern in ipairs(SKIPPED_PATHS) do
    if path:find(pattern) then
      return true
    end
  end
  return false
end

-- The name a line of code defines a function by, without the table it is on, if it defines one
---@param code string
---@return string?
local function findDefinedName(code)
  local fullName = code:match("^%s*local%s+function%s+([%w_]+)%s*%(") or code:match("^%s*function%s+([%w_.:]+)%s*%(")
  return fullName and fullName:match("([%w_]+)$")
end

-- The first word of a camelCase name, lowercased
---@param name string
---@return string
local function getFirstWord(name)
  local bare = name:gsub("^_+", "")
  return (bare:match("^[a-z]+") or bare:match("^[A-Z][a-z]*") or bare):lower()
end

-- What is wrong with the name, nil when nothing is
---@param name string
---@param path string the file it is in, from the repository's root
---@return string?
local function findProblemWith(name, path)
  local isObserver = path:sub(1, #OBSERVER_FOLDER) == OBSERVER_FOLDER and isObserverCallback[name]
  if name:find("^__") or isLoveCallback[name] or isObserver then
    return nil
  elseif name:find("_") then
    return "has _ in it; name it in camelCase"
  elseif not isStartingWord[getFirstWord(name)] then
    return "doesn't start with a verb: start a query with get, find, is, has, can or should, an action with the verb for "
      .. "what it does. If \"" .. getFirstWord(name) .. "\" is a verb, add it to VERBS in lint/FunctionNameLint.lua"
  end
end

---@class FunctionDefinition
---@field path string
---@field line integer
---@field name string

-- Reads the functions the diff defines on its added lines and the names it defines on its removed ones
---@param diff string the output of git diff -U0
---@return FunctionDefinition[] added
---@return table<string, boolean> isRemovedName
local function readDefinitions(diff)
  local added = {}
  local isRemovedName = {}
  local path
  local line = 0
  for text in (diff .. "\n"):gmatch("([^\n]*)\n") do
    local newPath = text:match("^%+%+%+ b/(.+)$")
    local newStart = text:match("^@@ %-%d+,?%d* %+(%d+)")
    if newPath or text:find("^%+%+%+ /dev/null") then
      path = newPath
    elseif text:find("^%-%-%- ") or text:find("^diff ") then
      path = nil
    elseif newStart then
      line = tonumber(newStart)
    elseif text:find("^%+") then
      local name = findDefinedName(text:sub(2))
      if name and path then
        added[#added + 1] = {path = path, line = line, name = name}
      end
      line = line + 1
    elseif text:find("^%-") then
      local name = findDefinedName(text:sub(2))
      if name then
        isRemovedName[name] = true
      end
    elseif text:find("^ ") then
      line = line + 1
    end
  end
  return added, isRemovedName
end

-- Returns the functions the diff adds that break a naming rule, in the diff's order. A name the diff also removes is an
-- edited or moved function, and is left alone, as are tests.
---@param diff string the output of git diff -U0
---@return FunctionNameProblem[]
function FunctionNameLint.findProblems(diff)
  local added, isRemovedName = readDefinitions(diff)
  local problems = {}
  for _, definition in ipairs(added) do
    if not isRemovedName[definition.name] and not isSkipped(definition.path) then
      local message = findProblemWith(definition.name, definition.path)
      if message then
        problems[#problems + 1] = {path = definition.path, line = definition.line, name = definition.name, message = message}
      end
    end
  end
  return problems
end

return FunctionNameLint
