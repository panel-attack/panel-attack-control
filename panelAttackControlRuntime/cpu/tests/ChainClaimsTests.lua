local ChainClaims = require("tools.panelAttackControlRuntime.scripts.cpu.chainClaims")

-- Time attack seed 20260927 frame 1357: Modem claimed x4, a later plan pressed into the chain and the game made x5, and
-- the claimed plan's queue pressed alone made x4.
local function testAChainALaterPlanExtendedIsTheLaterPlansNotAnOverClaim()
  local verdict = ChainClaims.getVerdict(4, 5, 4, false)
  assert(verdict == "laterPlan", verdict)
end

-- Time attack seed 20260927 frame 6741: claimed x2, the game made x3, the queue alone x2.
local function testAChainALaterPlanExtendedFromX2IsTheLaterPlans()
  local verdict = ChainClaims.getVerdict(2, 3, 2, false)
  assert(verdict == "laterPlan", verdict)
end

-- A later plan that cut the chain short of a claim its queue alone made is the later plan's too.
local function testAChainALaterPlanCutShortIsTheLaterPlans()
  local verdict = ChainClaims.getVerdict(4, 3, 4, false)
  assert(verdict == "laterPlan", verdict)
end

-- Time attack seed 20260927 frame 854: claimed x5, the game and the queue alone both made x3, so the plan was wrong.
local function testAClaimTheQueueAloneMissedIsShort()
  local verdict = ChainClaims.getVerdict(5, 3, 3, false)
  assert(verdict == "short", verdict)
end

-- Versus seed 20261129 frame 2107: claimed x7, the game made x6 and the queue alone x5.
local function testAClaimNeitherTheGameNorTheQueueAloneMadeIsShort()
  local verdict = ChainClaims.getVerdict(7, 6, 5, false)
  assert(verdict == "short", verdict)
end

local function testAClaimTheGameMadeIsRight()
  local verdict = ChainClaims.getVerdict(3, 3, nil, false)
  assert(verdict == "right", verdict)
end

local function testPastTheClaimOnUnshownColoursIsUnseen()
  local verdict = ChainClaims.getVerdict(2, 4, 3, true)
  assert(verdict == "unseen", verdict)
end

testAChainALaterPlanExtendedIsTheLaterPlansNotAnOverClaim()
testAChainALaterPlanExtendedFromX2IsTheLaterPlans()
testAChainALaterPlanCutShortIsTheLaterPlans()
testAClaimTheQueueAloneMissedIsShort()
testAClaimNeitherTheGameNorTheQueueAloneMadeIsShort()
testAClaimTheGameMadeIsRight()
testPastTheClaimOnUnshownColoursIsUnseen()
