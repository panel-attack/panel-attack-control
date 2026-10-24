#!/usr/bin/env python3
"""Static simplicity scoreboard for the StateBasedCPU (StateBasedCPU/docs/ReviewPlan.md, "How we know it is simpler").

Usage:
  cpuReviewScore.py <game checkout> [--ref <rev>] [--json]
  cpuReviewScore.py <game checkout> --compare <revA> <revB> [--json]

Reads the working tree, or a git revision through `git ls-tree` / `git show`. Runs no games.
"""

import argparse
import fnmatch
import json
import os
import re
import subprocess
import sys

CPU_DIR = "common/engine/computerPlayers/StateBasedCPU"
CPU_PACKAGE = "common.engine.computerPlayers.StateBasedCPU"
TOP_MODULE = "StateBasedCPU"
VERIFICATION = ("verification/", "verification.lua")
# Folders inside the CPU folder that are not production code.
NOT_PRODUCTION = ("docs/",)
TEST_GLOBS = [
  "common/tests/engine/StateBasedCPU*.lua",
  "common/tests/engine/CpuSituations.lua",
  "client/tests/StateBasedCPU*.lua",
  CPU_DIR + "/verification/*.lua",
  CPU_DIR + "/verification.lua",
]

# Layers, lowest first. A require from a module into a module of a higher layer is a back-edge. Ranking sits under
# search because search hands plans to ranking (Chains -> Priority), so ranking requiring search is a back-edge too.
# Modules missing from the map are reported as unlayered.
LAYERS = [
  ("model", ["Board", "Frames", "Move", "MoveResolver", "Fall", "Census", "Matches", "PotentialMatchLines", "PlannedWalks",
             "PanelRoute", "Rise", "Survival", "Shortfall", "Telegraph",
             "Cascade", "Snapshot", "Health"]),
  ("ranking", ["Priority", "Runway", "Mode", "Raise", "OfferedPlans", "Goals", "Rules", "Stance"]),
  ("search", ["PlanFinders", "Chains", "Reach", "Coming", "Downstack", "Shoguns", "GarbageRevealedPanels", "Offer",
             "Hold", "AfterLanding"]),
  ("player", ["StateBasedCPU", "Allowance", "SwapCheck", "Shadow", "Outlook", "BlindSource", "Retrace", "WarmUp",
              "ClaimAudit", "Think", "Watchers"]),
]

# Each mechanic and the implementations of it, as "Module.name" (a function defined in that module, local or not) or
# "file:<path>" (a file that exists). A mechanic is modelled once when one implementation is left.
DUPLICATED_MECHANICS = {
  "fall": ["Fall.project", "MoveResolver.settle", "GarbageRevealedPanels.landedBoard", "Cascade.afterFall",
           "Coming.landSent", "Shadow.settle"],
  "fall timing": ["Priority.fallsAt", "PlanFinders.framesUntilItStands", "PlanFinders.framesUntilTheRowIsDown",
                  "Chains.framesUntilFall", "Board.airborneLandsIn"],
  "top-out": ["Coming.framesUntilToppedOut", "Health.framesUntilToppedOut", "Survival.diesAt"],
  "match marking": ["Board.markStandingMatch", "Board.markMatchThrough", "MoveResolver.markMatches"],
  "board after the queue": ["StateBasedCPU.boardAfterTheQueue", "StateBasedCPU.planPastTheQueue",
                            "StateBasedCPU.withTheBlocksDownBy"],
  "input allowance": ["file:" + CPU_DIR + "/Allowance.lua", "file:common/engine/computerPlayers/InputBudget.lua"],
}

# Modules that are instrumentation through and through: all of their lines count.
INSTRUMENTATION_MODULES = ["ClaimAudit"]
LEVEL_CONSTANTS = ["FLASH_FRAMES", "FACE_FRAMES", "POP_FRAMES", "HOVER_FRAMES"]
ENV_FLAG = re.compile(r"os\.getenv\s*\(\s*[\"']([^\"']+)[\"']")
INSTRUMENTATION = re.compile(r"os\.getenv|logger\.(?:trace|debug)\b|\btrac(?:e|es|ed|ing)\b|\btrace[A-Z]|[a-z]Trac(?:e|es|ing)\b"
                             r"|[Aa]udit|[Vv]erif|\bclaims?\b|[a-z]Claims?\b|ClaimAudit|\.found\b")
MODE_CHECK = re.compile(r"#\s*[\w.:]*\bstacks\s*(?:==|~=|>=|<=|>|<)\s*[12]\b|[12]\s*(?:==|~=|>=|<=|>|<)\s*#\s*[\w.:]*\bstacks\b")
# A player's fields, bar getInput: what the arena asks every computer player for, which a test may wrap.
INTERNAL_FIELDS = re.compile(r"\bimplementation\.(?!getInput\b)|\blastDecision\b|\blastSwapPlan\b|\bplannedInputs\b|\bBoard\.passes\b")
KNOB = re.compile(r"(?:^|[^\w.])(?:local\s+)?(?:[A-Za-z_]\w*\.)?([A-Z][A-Z0-9_]*[A-Z0-9])\s*=\s*[-(]*\s*\d")
CRITERION = re.compile(r"\{\s*field\s*=\s*[\"'](\w+)[\"']")
SELF_FIELD = re.compile(r"\bself\.(\w+)\s*=[^=]")
LONG_LINE = 140
TOP_N = 10

KEYWORDS = {"and", "break", "do", "else", "elseif", "end", "false", "for", "function", "goto", "if", "in", "local",
            "nil", "not", "or", "repeat", "return", "then", "true", "until", "while"}
OPENERS = {"function", "if", "do", "repeat"}
CLOSERS = {"end", "until"}


def longBracketLevel(text, i):
  """Return the level of a long bracket opening at text[i] ('[', '[=[', ...), or -1 if there is none."""
  if text[i] != "[":
    return -1
  j = i + 1
  while j < len(text) and text[j] == "=":
    j += 1
  if j < len(text) and text[j] == "[":
    return j - i - 1
  return -1


def tokenize(text):
  """Lua tokens as (kind, value, line, endLine, offset); kind is name, keyword, string, number, comment or op."""
  tokens = []
  i, line, n = 0, 1, len(text)
  while i < n:
    c = text[i]
    if c == "\n":
      line += 1
      i += 1
      continue
    if c in " \t\r\f\v":
      i += 1
      continue
    start, startLine = i, line
    if text.startswith("--", i):
      level = longBracketLevel(text, i + 2) if i + 2 < n else -1
      if level >= 0:
        close = "]" + "=" * level + "]"
        end = text.find(close, i + 2)
        end = n if end < 0 else end + len(close)
      else:
        end = text.find("\n", i)
        end = n if end < 0 else end
      kind = "comment"
    elif c == "[" and longBracketLevel(text, i) >= 0:
      level = longBracketLevel(text, i)
      close = "]" + "=" * level + "]"
      end = text.find(close, i)
      end = n if end < 0 else end + len(close)
      kind = "string"
    elif c in "\"'":
      j = i + 1
      while j < n and text[j] != c and text[j] != "\n":
        j += 2 if text[j] == "\\" else 1
      end = min(j + 1, n)
      kind = "string"
    elif c.isalpha() or c == "_":
      j = i + 1
      while j < n and (text[j].isalnum() or text[j] == "_"):
        j += 1
      end = j
      kind = "keyword" if text[i:j] in KEYWORDS else "name"
    elif c.isdigit() or (c == "." and i + 1 < n and text[i + 1].isdigit()):
      m = re.compile(r"0[xX][0-9a-fA-F.]+(?:[pP][-+]?\d+)?|\d*\.?\d+(?:[eE][-+]?\d+)?\.?").match(text, i)
      end = m.end()
      kind = "number"
    else:
      three, two = text[i:i + 3], text[i:i + 2]
      if three == "...":
        end = i + 3
      elif two in ("==", "~=", "<=", ">=", "..", "::", "//", "<<", ">>"):
        end = i + 2
      else:
        end = i + 1
      kind = "op"
    value = text[start:end]
    line += value.count("\n")
    tokens.append((kind, value, startLine, line, start))
    i = end
  return tokens


def lineKinds(text):
  """Count the code, comment and blank lines of a Lua source. A line holding any code is a code line."""
  lines = text.split("\n")
  if lines and lines[-1] == "":
    lines.pop()
  code, comment = set(), set()
  for kind, _, first, last, _ in tokenize(text):
    target = comment if kind == "comment" else code
    target.update(range(first, last + 1))
  comment -= code
  total = len(lines)
  blank = sum(1 for number in range(1, total + 1) if number not in code and number not in comment)
  return {"code": len(code & set(range(1, total + 1))), "comment": len(comment & set(range(1, total + 1))),
          "blank": blank, "total": total}


def functionName(tokens, index):
  """Name of the function whose `function` keyword is tokens[index]: a.b:c, a local's name, or the assigned name."""
  significant = [t for t in tokens[index + 1:index + 12] if t[0] != "comment"]
  parts = []
  for kind, value, _, _, _ in significant:
    if kind == "name" and (not parts or parts[-1] in (".", ":")):
      parts.append(value)
    elif kind == "op" and value in (".", ":") and parts and parts[-1] not in (".", ":"):
      parts.append(value)
    else:
      break
  if parts:
    return "".join(parts)
  j = index - 1
  while j >= 0 and tokens[j][0] == "comment":
    j -= 1
  if j >= 1 and tokens[j][1] == "=" and tokens[j - 1][0] == "name":
    k = j - 1
    parts = [tokens[k][1]]
    while k >= 2 and tokens[k - 1][1] in (".", ":") and tokens[k - 2][0] == "name":
      parts[:0] = [tokens[k - 2][1], tokens[k - 1][1]]
      k -= 2
    return "".join(parts)
  return "<anonymous>"


def functions(text, tokens=None):
  """Every function defined in a Lua source: name, first and last line, and its deepest block nesting below itself."""
  tokens = tokenize(text) if tokens is None else tokens
  found, stack = [], []
  for index, (kind, value, line, _, _) in enumerate(tokens):
    if kind != "keyword":
      continue
    if value in OPENERS:
      if value == "do" and stack and stack[-1]["kind"] == "loop":
        stack[-1]["kind"] = "do"
        continue
      entry = {"kind": value, "line": line}
      if value == "function":
        entry["record"] = {"name": functionName(tokens, index), "start": line, "end": line, "depth": 0}
        found.append(entry["record"])
      stack.append(entry)
      for depth, outer in enumerate(reversed(stack[:-1]), start=1):
        if outer["kind"] == "function":
          outer["record"]["depth"] = max(outer["record"]["depth"], depth)
          break
    elif value in ("for", "while"):
      stack.append({"kind": "loop", "line": line})
      for depth, outer in enumerate(reversed(stack[:-1]), start=1):
        if outer["kind"] == "function":
          outer["record"]["depth"] = max(outer["record"]["depth"], depth)
          break
    elif value in CLOSERS and stack:
      entry = stack.pop()
      if entry["kind"] == "function":
        entry["record"]["end"] = line
  for record in found:
    record["lines"] = record["end"] - record["start"] + 1
  return found


def instrumentationLines(module, total, defined, referencing):
  """Every line of an instrumentation module, of a function named for instrumentation, and each other line referencing
  it."""
  if module in INSTRUMENTATION_MODULES:
    return set(range(1, total + 1))
  lines = set(referencing)
  for record in defined:
    if INSTRUMENTATION.search(record["name"]):
      lines.update(range(record["start"], record["end"] + 1))
  return lines


def requires(text, tokens=None):
  """Each require's module path, the variable it is appended to if any, its line, and whether it comes before any
  block opens."""
  tokens = [t for t in (tokenize(text) if tokens is None else tokens) if t[0] != "comment"]
  result, seenBlock = [], False
  for index, (kind, value, line, _, _) in enumerate(tokens):
    if kind == "keyword" and (value in OPENERS or value in ("for", "while")):
      seenBlock = True
    if kind != "name" or value != "require":
      continue
    rest = tokens[index + 1:index + 6]
    if rest and rest[0][1] in ("(", ","):
      rest = rest[1:]
    prefix = None
    if len(rest) >= 3 and rest[0][0] == "name" and rest[1][1] == "..":
      prefix, rest = rest[0][1], rest[2:]
    if rest and rest[0][0] == "string" and rest[0][1][:1] in "\"'":
      result.append({"path": rest[0][1][1:-1], "prefix": prefix, "line": line, "atTop": not seenBlock})
  return result


def requiredModule(entry, moduleNames):
  """The CPU module a require names, or None for one outside the CPU."""
  path = entry["path"]
  if path.startswith(CPU_PACKAGE + "."):
    name = path[len(CPU_PACKAGE) + 1:]
  elif entry["prefix"]:
    name = path.lstrip(".")
  else:
    return None
  return name if name in moduleNames else None


def codeOnly(text, tokens=None):
  """The source's lines with comments blanked out."""
  tokens = tokenize(text) if tokens is None else tokens
  chars = list(text)
  for kind, value, _, _, offset in tokens:
    if kind == "comment":
      for i in range(offset, offset + len(value)):
        if chars[i] != "\n":
          chars[i] = " "
  return "".join(chars).split("\n")


def numericKnobs(code):
  """Distinct ALL_CAPS names assigned a number."""
  names = set()
  for line in code:
    if "==" in line and not re.search(r"[^=~<>]=[^=]", line):
      continue
    for match in KNOB.finditer(line):
      names.add(match.group(1))
  return names


def cycles(graph):
  """Strongly connected components with more than one module, or a module requiring itself."""
  index, low, onStack, stack, out, counter = {}, {}, set(), [], [], [0]

  def visit(node):
    index[node] = low[node] = counter[0]
    counter[0] += 1
    stack.append(node)
    onStack.add(node)
    for nxt in sorted(graph.get(node, ())):
      if nxt not in index:
        visit(nxt)
        low[node] = min(low[node], low[nxt])
      elif nxt in onStack:
        low[node] = min(low[node], index[nxt])
    if low[node] == index[node]:
      component = []
      while True:
        member = stack.pop()
        onStack.discard(member)
        component.append(member)
        if member == node:
          break
      if len(component) > 1 or node in graph.get(node, ()):
        out.append(sorted(component))

  for node in sorted(graph):
    if node not in index:
      visit(node)
  return out


def layerOf(module):
  for rank, (_, members) in enumerate(LAYERS):
    if module in members:
      return rank
  return None


class WorkingTree:
  def __init__(self, root):
    self.root = root

  def files(self, directory):
    base = os.path.join(self.root, directory)
    out = []
    for folder, _, names in os.walk(base):
      for name in names:
        out.append(os.path.relpath(os.path.join(folder, name), self.root))
    return sorted(out)

  def read(self, path):
    with open(os.path.join(self.root, path), encoding="utf-8", errors="replace") as handle:
      return handle.read()

  def exists(self, path):
    return os.path.exists(os.path.join(self.root, path))


class GitRevision:
  def __init__(self, root, rev):
    self.root, self.rev = root, rev
    listing = self.git("ls-tree", "-r", "--name-only", rev)
    self.all = set(listing.splitlines())

  def git(self, *args):
    return subprocess.run(["git", "-C", self.root] + list(args), check=True, capture_output=True).stdout.decode(
      "utf-8", errors="replace")

  def files(self, directory):
    prefix = directory.rstrip("/") + "/"
    return sorted(path for path in self.all if path.startswith(prefix))

  def read(self, path):
    return self.git("show", self.rev + ":" + path)

  def exists(self, path):
    return path in self.all


def isProduction(relative):
  return relative.endswith(".lua") and not isVerification(relative) and not relative.startswith(NOT_PRODUCTION)


def isVerification(relative):
  return relative.startswith(VERIFICATION[0]) or relative == VERIFICATION[1]


def testFiles(source):
  candidates = set(source.files("common/tests/engine")) | set(source.files("client/tests")) | set(source.files(CPU_DIR))
  return sorted(path for path in candidates if any(fnmatch.fnmatch(path, glob) for glob in TEST_GLOBS))


def moduleAliases(text, moduleNames, tokens=None, code=None):
  """The local names a file binds to CPU modules other than the top one, by a require or from a Support table."""
  tokens = tokenize(text) if tokens is None else tokens
  code = codeOnly(text, tokens) if code is None else code
  aliases = {}
  for entry in requires(text, tokens):
    module = requiredModule(entry, moduleNames)
    if module is None and entry["prefix"] and entry["path"].lstrip(".") in moduleNames:
      module = entry["path"].lstrip(".")
    bound = re.match(r"\s*local\s+(\w+)\s*=", code[entry["line"] - 1])
    if module is not None and module != TOP_MODULE and bound:
      aliases[bound.group(1)] = module
  others = "|".join(sorted(moduleNames - {TOP_MODULE}))
  for line in code:
    bound = re.match(r"\s*local\s+(\w+)\s*=\s*[\w.]+\.(" + others + r")\s*$", line)
    if bound:
      aliases[bound.group(1)] = bound.group(2)
  return aliases


def memberUses(line, aliases):
  """Each (module, member) a line names through an alias."""
  if not aliases:
    return []
  pattern = r"(?<![\w.])(" + "|".join(sorted(aliases)) + r")\s*[.:]\s*(\w+)"
  return [(aliases[m.group(1)], m.group(2)) for m in re.finditer(pattern, line)]


def publicMembers(sources, moduleNames):
  """For each module, the members production code in other modules uses: its public interface."""
  public = {}
  for name, text in sources.items():
    aliases = {alias: module for alias, module in moduleAliases(text, moduleNames).items() if module != name}
    for line in codeOnly(text):
      for module, member in memberUses(line, aliases):
        public.setdefault(module, set()).add(member)
  return public


def internalLines(text, moduleNames):
  """Lines of a test file that reach into the CPU's internals: a replaced module function, or a private field of the
  player. Calling what a module exports is its public interface."""
  tokens = tokenize(text)
  code = codeOnly(text, tokens)
  aliases = moduleAliases(text, moduleNames, tokens, code)
  replaced = re.compile(r"(?<![\w.])(?:" + "|".join(sorted(aliases)) + r")\s*\.\s*\w+\s*=[^=]") if aliases else None
  return {number for number, line in enumerate(code, start=1)
          if INTERNAL_FIELDS.search(line) or (replaced and replaced.search(line))}


def testOnlyMembers(testTexts, moduleNames, public):
  """The module members tests name that no other production module uses: exported for the tests alone."""
  members = set()
  for text in testTexts:
    aliases = moduleAliases(text, moduleNames)
    for line in codeOnly(text):
      for module, member in memberUses(line, aliases):
        if member not in public.get(module, ()):
          members.add("%s.%s" % (module, member))
  return members


def score(source):
  everything = source.files(CPU_DIR)
  production = [p for p in everything if isProduction(p[len(CPU_DIR) + 1:])]
  productionSources = {os.path.basename(p)[:-4]: source.read(p) for p in production}
  moduleNames = {os.path.basename(p)[:-4] for p in everything if p.endswith(".lua") and "/" not in p[len(CPU_DIR) + 1:]}
  totals = {"code": 0, "comment": 0, "blank": 0, "total": 0}
  modules, allFunctions, graph = [], [], {}
  knobs, envFlags, criteria, criteriaNames = 0, set(), 0, set()
  instrumentLines, instrumentFunctions, instrumentBodies = 0, 0, 0
  levelUses, levelFiles, modeChecks = 0, set(), []
  prints, longLines, lateRequires = [], [], []
  for path in production:
    name = os.path.basename(path)[:-4]
    text = source.read(path)
    tokens = tokenize(text)
    kinds = lineKinds(text)
    for key in totals:
      totals[key] += kinds[key]
    defined = functions(text, tokens)
    code = codeOnly(text, tokens)
    fields = set()
    for line in code:
      fields.update(SELF_FIELD.findall(line))
    modules.append({"module": name, "lines": kinds["total"], "code": kinds["code"], "functions": len(defined),
                    "selfFields": len(fields)})
    for record in defined:
      allFunctions.append(dict(record, module=name))
    graph[name] = set()
    for entry in requires(text, tokens):
      target = requiredModule(entry, moduleNames)
      if target is not None:
        graph[name].add(target)
      if not entry["atTop"]:
        lateRequires.append("%s:%d" % (name, entry["line"]))
    knobs += len(numericKnobs(code))
    instrumented = set()
    for number, line in enumerate(code, start=1):
      envFlags.update(ENV_FLAG.findall(line))
      if INSTRUMENTATION.search(line):
        instrumented.add(number)
      for constant in LEVEL_CONSTANTS:
        hits = len(re.findall(r"(?<![\w])" + constant + r"\b", line))
        if hits:
          levelUses += hits
          levelFiles.add(name)
      if MODE_CHECK.search(line):
        modeChecks.append("%s:%d" % (name, number))
      if re.search(r"(?<![\w.:])print\s*\(", line):
        prints.append("%s:%d" % (name, number))
      for match in CRITERION.finditer(line):
        criteria += 1
        criteriaNames.add(match.group(1))
    for number, raw in enumerate(text.split("\n"), start=1):
      if len(raw) > LONG_LINE:
        longLines.append("%s:%d" % (name, number))
    instrumentLines += len(instrumented)
    instrumentBodies += len(instrumentationLines(name, kinds["total"], defined, instrumented))
    for record in defined:
      if record["name"] != "<anonymous>" and any(record["start"] <= n <= record["end"] for n in instrumented):
        instrumentFunctions += 1
  return {
    "production": totals,
    "modules": len(modules),
    "functions": len(allFunctions),
    "largestModules": sorted(modules, key=lambda m: -m["lines"])[:TOP_N],
    "longestFunctions": [{"function": "%s %s" % (f["module"], f["name"]), "line": f["start"], "lines": f["lines"]}
                         for f in sorted(allFunctions, key=lambda f: -f["lines"])[:TOP_N]],
    "maxNesting": max(({"depth": f["depth"], "function": "%s %s" % (f["module"], f["name"])} for f in allFunctions),
                      key=lambda d: d["depth"], default={"depth": 0, "function": "-"}),
    "largestClasses": [{"module": m["module"], "functions": m["functions"], "selfFields": m["selfFields"]}
                       for m in sorted(modules, key=lambda m: (-m["functions"], -m["selfFields"]))[:5]],
    "requires": requireReport(graph),
    "numericKnobs": knobs,
    "rankingCriteria": criteria,
    "rankingCriteriaDistinct": len(criteriaNames),
    "instrumentation": {"lines": instrumentLines, "functions": instrumentFunctions, "bodyLines": instrumentBodies, "envFlags": sorted(envFlags)},
    "levelConstants": {"uses": levelUses, "files": sorted(levelFiles)},
    "modeChecks": modeChecks,
    "duplicatedMechanics": mechanicsReport(source, allFunctions),
    "tests": testReport(source, moduleNames, publicMembers(productionSources, moduleNames)),
    "style": {"print": prints, "longLines": len(longLines), "lateRequires": lateRequires},
  }


def requireReport(graph):
  edges = sorted((a, b) for a, targets in graph.items() for b in targets)
  backEdges, unlayered = [], sorted(m for m in graph if layerOf(m) is None)
  for a, b in edges:
    la, lb = layerOf(a), layerOf(b)
    if la is not None and lb is not None and lb > la:
      backEdges.append("%s->%s" % (a, b))
  return {"edges": len(edges), "cycles": cycles(graph), "backEdges": backEdges, "unlayered": unlayered}


def mechanicsReport(source, allFunctions):
  defined = {(f["module"], f["name"].split(".")[-1].split(":")[-1]) for f in allFunctions}
  report = {}
  for mechanic, implementations in DUPLICATED_MECHANICS.items():
    present = []
    for implementation in implementations:
      if implementation.startswith("file:"):
        if source.exists(implementation[5:]):
          present.append(os.path.basename(implementation[5:])[:-4])
        continue
      module, name = implementation.split(".", 1)
      if (module, name) in defined:
        present.append(implementation)
    report[mechanic] = {"present": present, "listed": len(implementations)}
  return report


def testReport(source, moduleNames, public):
  total, reaching, reachingFiles, files = 0, 0, 0, testFiles(source)
  texts = [source.read(path) for path in files]
  for text in texts:
    lines = lineKinds(text)["total"]
    hits = internalLines(text, moduleNames)
    total += lines
    reaching += len(hits)
    if hits:
      reachingFiles += lines
  return {"files": len(files), "lines": total, "reachingLines": reaching, "linesInReachingFiles": reachingFiles,
          "testOnlyMembers": sorted(testOnlyMembers(texts, moduleNames, public))}


def summary(result):
  """The scalar rows of the scoreboard, in print order."""
  p, r, t = result["production"], result["requires"], result["tests"]
  mechanics = result["duplicatedMechanics"]
  largest = result["largestClasses"][0]
  return [
    ("Production lines", p["total"]),
    ("  code + blank (ReviewPlan's 'code')", p["code"] + p["blank"]),
    ("  code", p["code"]),
    ("  comment", p["comment"]),
    ("  blank", p["blank"]),
    ("Modules", result["modules"]),
    ("Functions", result["functions"]),
    ("Max nesting depth", result["maxNesting"]["depth"]),
    ("Largest class functions (%s)" % largest["module"], largest["functions"]),
    ("Largest class self fields (%s)" % largest["module"], largest["selfFields"]),
    ("Require edges", r["edges"]),
    ("Require cycles", len(r["cycles"])),
    ("Require back-edges", len(r["backEdges"])),
    ("Mechanics modelled more than once", sum(1 for m in mechanics.values() if len(m["present"]) > 1)),
    ("  implementations beyond one", sum(max(0, len(m["present"]) - 1) for m in mechanics.values())),
    ("Mode-specific play paths", len(result["modeChecks"])),
    ("Level constants: uses", result["levelConstants"]["uses"]),
    ("Level constants: files", len(result["levelConstants"]["files"])),
    ("Numeric knobs", result["numericKnobs"]),
    ("Ranking criteria entries", result["rankingCriteria"]),
    ("Ranking criteria distinct", result["rankingCriteriaDistinct"]),
    ("Instrumentation lines referencing it", result["instrumentation"]["lines"]),
    ("  + its functions and modules whole", result["instrumentation"]["bodyLines"]),
    ("Functions touching instrumentation", result["instrumentation"]["functions"]),
    ("Env flags", len(result["instrumentation"]["envFlags"])),
    ("Test lines", t["lines"]),
    ("Test lines reaching internals", t["reachingLines"]),
    ("  % of test lines", round(100.0 * t["reachingLines"] / t["lines"], 1) if t["lines"] else 0),
    ("Test lines in files reaching internals", t["linesInReachingFiles"]),
    ("  % of test lines", round(100.0 * t["linesInReachingFiles"] / t["lines"], 1) if t["lines"] else 0),
    ("Members only tests use", len(t["testOnlyMembers"])),
    ("print( calls", len(result["style"]["print"])),
    ("Lines > %d chars" % LONG_LINE, result["style"]["longLines"]),
    ("Requires not at top", len(result["style"]["lateRequires"])),
  ]


def printOne(result, label):
  rows = summary(result)
  width = max(len(name) for name, _ in rows)
  print("%-*s  %s" % (width, "Metric", label))
  for name, value in rows:
    print("%-*s  %s" % (width, name, value))
  print("\nLargest modules (lines / code / functions / self fields):")
  for m in result["largestModules"]:
    print("  %-24s %5d %5d %4d %4d" % (m["module"], m["lines"], m["code"], m["functions"], m["selfFields"]))
  print("\nLongest functions:")
  for f in result["longestFunctions"]:
    print("  %-56s line %5d  %4d lines" % (f["function"], f["line"], f["lines"]))
  print("\nDeepest nesting: %d in %s" % (result["maxNesting"]["depth"], result["maxNesting"]["function"]))
  print("\nLargest classes (functions / self fields):")
  for c in result["largestClasses"]:
    print("  %-24s %4d %4d" % (c["module"], c["functions"], c["selfFields"]))
  r = result["requires"]
  print("\nRequire back-edges: %s" % (", ".join(r["backEdges"]) or "none"))
  print("Require cycles: %s" % ("; ".join(" ".join(c) for c in r["cycles"]) or "none"))
  if r["unlayered"]:
    print("Unlayered modules (add to LAYERS): %s" % ", ".join(r["unlayered"]))
  print("\nDuplicated mechanics (present / listed):")
  for mechanic, m in result["duplicatedMechanics"].items():
    print("  %-22s %d/%d  %s" % (mechanic, len(m["present"]), m["listed"], ", ".join(m["present"])))
  print("\nMode-specific checks: %s" % (", ".join(result["modeChecks"]) or "none"))
  print("Level constant files: %s" % ", ".join(result["levelConstants"]["files"]))
  print("Env flags: %s" % ", ".join(result["instrumentation"]["envFlags"]))
  if result["style"]["print"]:
    print("print( calls: %s" % ", ".join(result["style"]["print"]))
  if result["style"]["lateRequires"]:
    print("Requires not at top: %s" % ", ".join(result["style"]["lateRequires"]))


def printCompare(a, b, labelA, labelB):
  rowsA, rowsB = summary(a), summary(b)
  width = max(len(name) for name, _ in rowsA + rowsB)
  print("%-*s  %10s  %10s  %8s" % (width, "Metric", labelA[:10], labelB[:10], "delta"))
  for (name, valueA), (_, valueB) in zip(rowsA, rowsB):
    delta = valueB - valueA
    print("%-*s  %10s  %10s  %+8g" % (width, name, valueA, valueB, delta))


def sourceFor(root, rev):
  return GitRevision(root, rev) if rev else WorkingTree(root)


def main(argv):
  parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
  parser.add_argument("checkout")
  parser.add_argument("--ref")
  parser.add_argument("--compare", nargs=2, metavar=("REV_A", "REV_B"))
  parser.add_argument("--json", action="store_true")
  args = parser.parse_args(argv)
  if args.compare:
    a = score(sourceFor(args.checkout, args.compare[0]))
    b = score(sourceFor(args.checkout, args.compare[1]))
    if args.json:
      print(json.dumps({args.compare[0]: a, args.compare[1]: b}, indent=2))
    else:
      printCompare(a, b, args.compare[0], args.compare[1])
    return 0
  result = score(sourceFor(args.checkout, args.ref))
  if args.json:
    print(json.dumps(result, indent=2))
  else:
    printOne(result, args.ref or "working tree")
  return 0


if __name__ == "__main__":
  sys.exit(main(sys.argv[1:]))
