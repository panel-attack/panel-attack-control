"""The sets the guide shows, in the order the game gives them.

Categories hold sets. A set's path is where the study and the capture file its puzzles, and its
count is how many puzzles that path holds; what the guide says about a set or a puzzle comes from
the game's puzzle file, not from here.
"""

CATEGORIES = [
{
 "name": "Classic",
 "sets": [
  {"name": "Classic Set 1", "path": "classic/set-1", "count": 10},
  {"name": "Classic Set 2", "path": "classic/set-2", "count": 10},
  {"name": "Classic Set 3", "path": "classic/set-3", "count": 10},
  {"name": "Classic Set 4", "path": "classic/set-4", "count": 10},
  {"name": "Classic Set 5", "path": "classic/set-5", "count": 10},
  {"name": "Classic Set 6", "path": "classic/set-6", "count": 10},
 ],
},
{
 "name": "Missions",
 "sets": [
  {"name": "Beginner · Combos", "path": "missions/beginner/combos", "count": 6},
  {"name": "Beginner · Chains", "path": "missions/beginner/chains", "count": 4},
  {"name": "Novice · Combos", "path": "missions/novice/combos", "count": 8},
  {"name": "Novice · Chains", "path": "missions/novice/chains", "count": 4},
  {"name": "Novice · Convert Horizontal Chains", "path": "missions/novice/convert-horizontal-chains", "count": 4},
  {"name": "Novice · Earthquake Chains", "path": "missions/novice/earthquake-chains", "count": 18},
  {"name": "Novice · Horizontal Chain From Tower", "path": "missions/novice/horizontal-chain-from-tower", "count": 3},
  {"name": "Novice · Clear Puzzles 1", "path": "missions/novice/clear-puzzles-1", "count": 9},
  {"name": "Novice · Clear Puzzles 2", "path": "missions/novice/clear-puzzles-2", "count": 8},
  {"name": "Intermediate · Chains", "path": "missions/intermediate/chains", "count": 2},
  {"name": "Intermediate · Extended Chains", "path": "missions/intermediate/extended-chains", "count": 3},
  {"name": "Intermediate · Chains From Huge Tower", "path": "missions/intermediate/chains-from-huge-tower", "count": 3},
  {"name": "Intermediate · Horizontal Chain From the Side", "path": "missions/intermediate/horizontal-chain-from-the-side", "count": 2},
  {"name": "Intermediate · Pre Setup Combo Chains", "path": "missions/intermediate/pre-setup-combo-chains", "count": 1},
  {"name": "Intermediate · Combo Chain", "path": "missions/intermediate/combo-chain", "count": 4},
  {"name": "Intermediate · Pre Setup Inserts", "path": "missions/intermediate/pre-setup-inserts", "count": 3},
  {"name": "Intermediate · Change Side Inserts", "path": "missions/intermediate/change-side-inserts", "count": 3},
  {"name": "Intermediate · Intermediate Inserts", "path": "missions/intermediate/inserts", "count": 9},
  {"name": "Intermediate · Combo Chain Inserts", "path": "missions/intermediate/combo-chain-inserts", "count": 2},
  {"name": "Intermediate · Removes", "path": "missions/intermediate/removes", "count": 2},
  {"name": "Intermediate · Openers", "path": "missions/intermediate/openers", "count": 3},
  {"name": "Intermediate · Clear Puzzles 1", "path": "missions/intermediate/clear-puzzles-1", "count": 8},
  {"name": "Intermediate · Clear Puzzles 2", "path": "missions/intermediate/clear-puzzles-2", "count": 3},
  {"name": "Advanced · Shogun", "path": "missions/advanced/shogun", "count": 10},
  {"name": "Advanced · Transitions 1", "path": "missions/advanced/transitions-1", "count": 6},
  {"name": "Advanced · Transitions 2", "path": "missions/advanced/transitions-2", "count": 3},
  {"name": "Advanced · Clear Puzzles 1", "path": "missions/advanced/clear-puzzles-1", "count": 8},
  {"name": "Advanced · Clear Puzzles 2", "path": "missions/advanced/clear-puzzles-2", "count": 8},
  {"name": "Advanced · Clear Puzzles 3", "path": "missions/advanced/clear-puzzles-3", "count": 8},
  {"name": "Advanced · Clear Puzzles 4", "path": "missions/advanced/clear-puzzles-4", "count": 10},
  {"name": "Advanced · Clear Puzzles 5", "path": "missions/advanced/clear-puzzles-5", "count": 6},
  {"name": "Advanced · Clear Puzzles 6", "path": "missions/advanced/clear-puzzles-6", "count": 4},
 ],
},
]
