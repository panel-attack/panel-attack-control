local AccountLogin = require("tools.panelAttackControlRuntime.scripts.account.AccountLogin")

-- The server refuses these names at login, so the command refuses them before connecting
assert(AccountLogin.nameProblem("Sample_name") == nil, "letters, digits and underscores are a name")
assert(AccountLogin.nameProblem("") ~= nil, "a blank name is refused")
assert(AccountLogin.nameProblem("Sample name") ~= nil, "a space is refused")
assert(AccountLogin.nameProblem("Anonymous") ~= nil, "anonymous is refused in any case")
assert(AccountLogin.nameProblem("DefaultName") ~= nil, "defaultname is refused")
assert(AccountLogin.nameProblem("ddeffaultnam") ~= nil, "variations of defaultname are refused")
assert(AccountLogin.nameProblem(string.rep("a", 16)) == nil, "sixteen characters is the limit")
assert(AccountLogin.nameProblem(string.rep("a", 17)) ~= nil, "seventeen characters is over the limit")

-- Logging in as another account changes only the ID and name the login sends, and restoring puts
-- the profile's own back, so nothing of the other account is left behind in the profile
local save = {read_user_id_file = function()
  return "111"
end}
local configuration = {name = "ProfileName"}
local restore = AccountLogin.loginAs(save, configuration, "123456789", "Sample_name")
assert(save.read_user_id_file("any server") == "123456789", "the login sends the account's ID")
assert(configuration.name == "Sample_name", "the login sends the new name")
restore()
assert(save.read_user_id_file("any server") == "111", "the profile's own ID is back")
assert(configuration.name == "ProfileName", "the profile's own name is back")
