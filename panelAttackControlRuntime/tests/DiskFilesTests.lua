local json = require("common.lib.dkjson")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

-- a scratch folder outside the save directory, the kind of place these helpers are for
local root = assert(os.tmpname()):gsub("%.tmp$", "") .. " it's"

local function testAFileWrittenWholeIsReadBackWhole()
  diskFiles.makeDirectory(root .. "/nested")
  local path = root .. "/nested/text.txt"

  assert(diskFiles.writeFile(path, "first\nsecond\n"), "cannot write " .. path)
  assert(diskFiles.readFile(path) == "first\nsecond\n", tostring(diskFiles.readFile(path)))
  assert(diskFiles.writeFile(path, "replaced"), "cannot write " .. path)
  assert(diskFiles.readFile(path) == "replaced", "a write replaces what the file held")
  assert(diskFiles.readFile(root .. "/never-written.txt") == nil, "a missing file reads as nil")
  assert(not diskFiles.writeFile(root .. "/no-such-folder/text.txt", "x"), "a file in a missing folder is not written")
end

-- a debug build's JSON encoder raises an error on a number with more digits than JSON text keeps, which a measurement has
local function testAMeasurementIsWrittenAsJSONRoundedToWhatTheTextKeeps()
  local path = root .. "/nested/measured.json"
  local measured = {frames = 1200, updateMs = {p99 = 43 / 68}, shares = {{name = "update", share = 1 / 3}}, lowest = math.huge}

  assert(diskFiles.writeJSON(path, measured), "cannot write " .. path)

  local written = json.decode(diskFiles.readFile(path))
  assert(written.frames == 1200, tostring(written.frames))
  assert(written.updateMs.p99 == 0.63235294117647, string.format("%.17g", written.updateMs.p99))
  assert(written.shares[1].name == "update" and written.shares[1].share == 0.33333333333333, "a nested list is rounded too")
  assert(written.lowest == nil, "JSON has no infinity, so it is written as null")
  assert(measured.updateMs.p99 == 43 / 68, "the caller's numbers are left as they were")
end

-- a host's stop file is asked about this way, and a host given none is never asked to stop
local function testOnlyAFileThatIsThereExists()
  assert(diskFiles.doesFileExist(root .. "/nested/text.txt"), "a file written is there")
  assert(diskFiles.doesFileExist(root .. "/nested"), "so is a folder")
  assert(not diskFiles.doesFileExist(root .. "/never-written.txt"), "a file never written is not")
  assert(not diskFiles.doesFileExist(nil), "nor is a file never named")
end

local function testAFolderListsTheNamesMatchingThePatternInOrder()
  for _, name in ipairs({"b.json", "a.json", "notes.txt"}) do
    assert(diskFiles.writeFile(root .. "/" .. name, ""), "cannot write " .. name)
  end

  assert(table.concat(diskFiles.listFileNames(root, "%.json$"), ",") == "a.json,b.json",
         table.concat(diskFiles.listFileNames(root, "%.json$"), ","))
  assert(table.concat(diskFiles.listFileNames(root), ",") == "a.json,b.json,nested,notes.txt",
         table.concat(diskFiles.listFileNames(root), ","))
  assert(#diskFiles.listFileNames(root .. "/never-made") == 0, "a missing folder lists nothing")
end

-- paths go to the shell, and a quote in one must not end the argument early
local function testAPathIsQuotedForTheShellWithItsOwnQuotesEscaped()
  local quoted = diskFiles.quoteForShell("/a b/it's")

  assert(quoted == [['/a b/it'\''s']], quoted)
end

testAFileWrittenWholeIsReadBackWhole()
testAMeasurementIsWrittenAsJSONRoundedToWhatTheTextKeeps()
testOnlyAFileThatIsThereExists()
testAFolderListsTheNamesMatchingThePatternInOrder()
testAPathIsQuotedForTheShellWithItsOwnQuotesEscaped()
os.execute("rm -rf " .. diskFiles.quoteForShell(root))
