# Contributing

The runtime is Lua that runs inside the game, so it follows the game's rules: [panel-game's
CONTRIBUTING.md](https://github.com/panel-attack/panel-game/blob/beta/CONTRIBUTING.md) for design, annotations and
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

`lint/` checks the first four rules on every function: `sh lint/setupHooks.sh` makes git refuse a commit that adds a
function breaking them, and every pull request checks the whole repository. A real verb missing from the check's list
goes into `VERBS` in `lint/FunctionNameLint.lua` in the commit that first uses it.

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
Testing, which become the pull request's description. `sh lint/setupHooks.sh` makes git start each message from it.

## Pull requests

`.github/workflows/checks.yml` runs on every pull request: the Python tests, Lua syntax, the function names,
`diagnostics --runtime --withoutCpu` and `selfTest --withoutCpu`, against the game's public `alpha`. The CPU folders
need a checkout with a computer player, so a change to them also runs `diagnostics --runtime` and `selfTest` from one
and says so in the pull request.
