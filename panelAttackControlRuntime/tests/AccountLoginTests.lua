local AccountLogin = require("tools.panelAttackControlRuntime.scripts.account.AccountLogin")

-- The server refuses these names at login, so the command refuses them before connecting
assert(AccountLogin.findNameProblem("Sample_name") == nil, "letters, digits and underscores are a name")
assert(AccountLogin.findNameProblem("") ~= nil, "a blank name is refused")
assert(AccountLogin.findNameProblem("Sample name") ~= nil, "a space is refused")
assert(AccountLogin.findNameProblem("Anonymous") ~= nil, "anonymous is refused in any case")
assert(AccountLogin.findNameProblem("DefaultName") ~= nil, "defaultname is refused")
assert(AccountLogin.findNameProblem("ddeffaultnam") ~= nil, "variations of defaultname are refused")
assert(AccountLogin.findNameProblem(string.rep("a", 16)) == nil, "sixteen characters is the limit")
assert(AccountLogin.findNameProblem(string.rep("a", 17)) ~= nil, "seventeen characters is over the limit")

-- Logging in as another account changes only the ID and name the login sends, and restoring puts
-- the profile's own back, so nothing of the other account is left behind in the profile
-- the game reads the ID it logs in with for a server, which this stand-in ignores
local save = {read_user_id_file = function(_)
  return "111"
end}
local configuration = {name = "ProfileName"}
local restore = AccountLogin.loginAs(save, configuration, "123456789", "Sample_name")
assert(save.read_user_id_file("any server") == "123456789", "the login sends the account's ID")
assert(configuration.name == "Sample_name", "the login sends the new name")
restore()
assert(save.read_user_id_file("any server") == "111", "the profile's own ID is back")
assert(configuration.name == "ProfileName", "the profile's own name is back")
