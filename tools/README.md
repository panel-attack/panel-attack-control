# tools

Scripts run from a game checkout, outside the game. Each one's `--help` says the rest.

| Tool | What it does |
|---|---|
| `challengeSweep.py` | Plays `cpu/challenge --seeds=N` for several difficulties at once, a game each, and merges them into `ledger.md` and `ledger.json` |
| `compareSweeps.py` | Compares a base run with a candidate game by game: `challenge` (two sweeps), `missions` (two `cpu/missions` logs), `versus` (two `cpu/fingerprint` logs) |
| `coverageReport.py` | Reads one or more `cpu/coverage` runs and lists the CPU code no game executed |

## Did a CPU change keep its play?

Every game of `cpu/challenge` records the md5 of the CPU's confirmed inputs (`inputs`) and its think time
(`thinkSeconds`), so two checkouts can be compared game by game. `challengeSweep.py` starts one game per difficulty, so
keep `--difficulties` to two at a time on a shared machine.

```sh
# in the base checkout, then again in the candidate's into /tmp/candidate, a pair of difficulties at a time
python3 <harness>/tools/challengeSweep.py --cpu=StateBasedCPU --seeds=10 --difficulties=1,2 --out=/tmp/base/d12
python3 <harness>/tools/challengeSweep.py --cpu=StateBasedCPU --seeds=10 --difficulties=3,4 --out=/tmp/base/d34
python3 <harness>/tools/compareSweeps.py challenge /tmp/base /tmp/candidate

panelAttackControl --window=none cpu/missions --cpu=StateBasedCPU > /tmp/base-missions.log
python3 <harness>/tools/compareSweeps.py missions /tmp/base-missions.log /tmp/candidate-missions.log

panelAttackControl --window=none cpu/fingerprint --cpu=StateBasedCPU --opponent=Haste17 --seeds=10 > /tmp/base-vs.log
python3 <harness>/tools/compareSweeps.py versus /tmp/base-vs.log /tmp/candidate-vs.log
```

`compareSweeps.py challenge` reads every ledger in the folders under the one it is given, so a sweep played two
difficulties at a time still compares as one. A results folder or log works wherever a file does. A loss is any game not
won; the flips are paired by (difficulty, stage, seed). `Haste17` stands for a league entry seated as an opponent
folder, the way the cpu-hillclimb skill's `seatChampion.sh` seats one.

## What code does no game run?

```sh
panelAttackControl --window=none cpu/coverage --cpu=StateBasedCPU --opponent=Haste17
python3 <harness>/tools/coverageReport.py <results folder> [<another results folder> ...]
```

`cpu/coverage` loads the CPU's folder with a counter at the head of every block and plays the missions, one seed of each
challenge difficulty and two versus games; its flags pick a smaller or larger mix. Runs merge, so a mix can be split
over two games side by side (`--missions=none --difficulties=5,6,7,8` in one, `--difficulties=1,2,3,4` in the other).
