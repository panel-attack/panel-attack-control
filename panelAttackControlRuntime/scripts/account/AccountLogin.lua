-- Logging the game in as an account other than the profile's own, which is how an account gets a
-- new name: the server renames whichever account's ID a login sends to the name that login sends.
local AccountLogin = {}

-- matches NAME_LENGTH_LIMIT in the game's globals and the server's
local NAME_LENGTH_LIMIT = 16

-- Why the server would refuse this name at login, mirroring Server:canLogin, or nil when it would
-- accept it. A name another account already holds is only known to the server.
---@param name string
---@return string? problem
function AccountLogin.findNameProblem(name)
  if name == "" then
    return "Name cannot be blank"
  elseif name:lower() == "anonymous" then
    return 'Username cannot be "anonymous"'
  elseif name:lower():match("d+e+f+a+u+l+t+n+a+m+e?") then
    return 'Username cannot be "defaultname" or a variation of it'
  elseif name:find("[^_%w]") then
    return "Usernames are limited to alphanumeric and underscores"
  elseif #name > NAME_LENGTH_LIMIT then
    return "The name length limit is " .. NAME_LENGTH_LIMIT .. " characters"
  end

  return nil
end

-- Makes the next login send this account's ID and name instead of the profile's, without writing
-- either to the profile's files. Returns the function that puts the profile's own back.
---@param save table the client's save module
---@param configuration table the client's config
---@param userId string the account's private ID
---@param name string
---@return fun() restore
function AccountLogin.loginAs(save, configuration, userId, name)
  local readUserId = save.read_user_id_file
  local profileName = configuration.name
  save.read_user_id_file = function()
    return userId
  end
  configuration.name = name

  return function()
    save.read_user_id_file = readUserId
    configuration.name = profileName
  end
end

return AccountLogin
