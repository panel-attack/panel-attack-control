-- Checks the LÖVE version before the runtime tries to mount the repository.
local loveVersion = {}

loveVersion.REQUIRED_MAJOR = 12

-- Why this LÖVE cannot run the runtime, or nil when it can
---@param major integer
---@param minor integer
---@return string?
function loveVersion.problem(major, minor)
  if major >= loveVersion.REQUIRED_MAJOR then
    return nil
  end

  return string.format("tools/panelAttackControl needs LÖVE %d or later, but this is LÖVE %d.%d. "
                       .. "Put a LÖVE %d build first on PATH, or name one: LOVE=/path/to/love tools/panelAttackControl ...",
                       loveVersion.REQUIRED_MAJOR, major, minor, loveVersion.REQUIRED_MAJOR)
end

return loveVersion
