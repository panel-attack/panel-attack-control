# Contributing

The runtime is Lua that runs inside the game, so it follows the game's rules: [panel-game's
CONTRIBUTING.md](https://github.com/panel-attack/panel-game/blob/main/CONTRIBUTING.md) for design, annotations and
formatting. The ones reviews most often catch are below, with what checks each.

## Lua

### Naming

- A function's name starts with a verb or a question word, never a noun or an adjective (`scene`, `pressed`), so a
  call alone tells whether it answers or acts. The first word promises:
  - `get`, `find`, `count`, `list`: returns a value and changes nothing a caller can see; filling a cache doesn't count
  - `is`, `has`, `can`, `should`, `does`: returns a boolean
  - `set`: stores the value given; `show`, `hide`: changes what is visible now; `start`: begins something that ends
    later
  - `on`: runs when the named event happens; `to`: returns the value converted; `create`, `new`: returns a new object
  - any other verb: does what the verb says to what the rest of the name says
- The verb names everything a caller sees happen, not one step of it.
- Function names are camelCase with no `_`, except Lua's metamethods such as `__index`.
- Class names are nouns starting with a capital, like `ScriptRunner`; constants are `ALL_CAPS`; everything else is
  `camelCase`. A file is named after what it returns: `Track.lua` returns the `Track` class, `filming.lua` a table of
  functions, and a command's file is the command's name (`verify/offline/options.lua`).
- Name things by what they mean, in the words the game already uses, with American spelling (center, color).

`lint/` checks the first four rules on every function, in the whole repository on every pull request. A real verb
missing from the check's list goes into `VERBS` in `lint/FunctionNameLint.lua` in the commit that first uses it.

### Code

- Anything with instances is a `class()` from `common.lib.class`, never a hand-made metatable.
- Every `require` is at the top of its file, assigned to a local. A game module that only some checkouts have, such as
  a computer player's, is loaded with `pcall(require, ...)` there, and the code that needs it says so when it is
  missing.
- Log with `logger` from `common.lib.logger`. A command talks to the command line tool through `bot:log` and
  `bot:fail`.
- Every function gets a short comment saying what it does, and annotations for its parameters and return values;
  classes get `@class` and `@field`.
- 2 spaces, no tabs, lines up to 140 characters, and every `if` and function on multiple lines.
- An assignment uses at most one `and` or `or`. `x = a and b or c` makes the reader work out which operator binds first;
  write an `if`, or name the parts with locals.
- A state our own code should never reach is a bug: let it error, with `assert` or `error` saying what was wrong, rather
  than carry on with a fallback value. `pcall` is only for a failure that comes from outside our code, or from a game
  module some checkouts lack, and is then reported.

### Values that may be nil

- **Nil is normal**, such as the match while a menu is open: mark the type with `?`, copy the value to a local and check
  the local with `if`.
- **Nil would be a bug**: leave the `?` off and fix the source, so the value is always set there. A helper that can come
  up empty is a `find`; where a script can't go on without the value, a `get` beside it asserts it is there, as
  `gameState.getBattleRoom` does.
- **In a test**, assert a part the test set up once, where you copy it to a local: `local job = assert(queue:claim())`.
- **Don't hide a nil** with `@cast`, `@as`, `@diagnostic disable` or a fallback such as `or {}`.

### Casting to a class

Don't cast a value to a class with `@cast` or `@as` to reach what only that class has: nothing checks a cast when the
script runs, and it stays quiet when the value turns out to be another class. Fix where the type was lost: keep the
object the code made in a local, or declare the type a function or field really holds. Data from outside our code, such
as decoded JSON, has no type of its own: declare it once with `---@type` on the local that receives it. The same goes
for a field only some game checkouts have.

### Comments

These hold for the Python and shell files too. A comment says what no name, test or commit message can, and stays true
after the commit that adds it. Four kinds are worth writing:

- A file header: what the file is for, and how to run it. A command's is the text `help` prints.
- A class doc: a short overview of what the class is for, in three lines or fewer.
- A function doc: what the function does and what its callers must know, in three lines or fewer. A test's doc says the
  behavior the test holds.
- Why code that looks wrong is right because of something outside this repository: LÖVE, a library, a platform, or a
  game checkout that does it differently.

Anything else goes: what a value holds goes in its name, why the change was made goes in the commit message, and a
workaround for a bug becomes a fix or an issue. So do the next line in prose, commented-out code, and details the next
refactor breaks.

### What checks them

`sh lint/setupHooks.sh`, once per clone, makes git refuse a commit that adds a function name, a chain of `and` and `or`,
a cast to a class or a hidden nil breaking these rules, that drops a section of the commit message, or that adds a
comment nobody judged. For the last, git lists each comment a commit adds, other than short class and function docs:
delete it, or keep it with the command git prints and the reason it is necessary. It needs Lua and node 20 or later.

These rules, from the game's `tools/lint`, hold for new lines; older code that breaks them is fixed when it is changed.
A pull request that adds a cast to a class or a hidden nil fails, and one that adds a chain gets a warning.

`panelAttackControl diagnostics --runtime`, run from a game checkout, checks the runtime with lua-language-server and
that checkout's `.luarc.json`, the check the game's pull requests pass; it must report no problems. From a checkout
without a computer player, add `--withoutCpu` to leave out `cpu/` and `scripts/cpu/`.

### Tests

`panelAttackControl --window=none selfTest`, run from a game checkout, runs every test file in
`panelAttackControlRuntime/tests/` and `cpu/tests/`; `--withoutCpu` leaves out the CPU's. A test file is a module
whose loading runs its tests and raises an error when one fails, named `<Something>Tests.lua`; it needs nothing a
test file before it set up.

## Python

The command line tool and the reports in `cpu/`, `guides/` and `regressionChecks/` are Python 3, following PEP 8 with
lines up to 140 characters, like the Lua. They use only the standard library, apart from the guide scripts that read and
write images (`guides/glossaryClips/encode.py`, `guides/puzzleGuide/`), which need Pillow, as does
`panelAttackControl translationBuild`. Tests go in a `<name>Tests.py` beside the file, which runs on its own:
`python3 panelAttackControlTests.py`. A change to a file that has none yet (`cpu/challengeSweep.py`,
`cpu/compareSweeps.py`, `cpu/coverageReport.py`) starts its tests.

## Commits

A commit is one logical change, its message in the sections of `.gitmessage`: Problem, Solution, Why this approach and
Testing, which become the pull request's description. `sh lint/setupHooks.sh` makes git start each message from it and
refuse one with a section missing or empty.

## Pull requests

`.github/workflows/checks.yml` runs on every pull request: the Python tests, Lua syntax, the lint rules,
`diagnostics --runtime --withoutCpu` and `selfTest --withoutCpu`, against the game's `main`. The CPU folders
need a checkout with a computer player, so a change to them also runs `diagnostics --runtime` and `selfTest` from one
and says so in the pull request.
