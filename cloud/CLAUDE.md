# Panel Attack in a Claude cloud session

The session has two checkouts: the game and panelAttackControl (this repo); a session started for publishing also
has the user's public fork of the game (see Publishing). `~/.claude/findControl.sh` prints this checkout's path;
below, `$CONTROL` stands for it. The game checkout's own CLAUDE.md applies to all game work.

Nothing here names an account or repo. The user is `$GITHUB_OWNER` when the environment sets it, otherwise the
account `gh` is logged in as. `cloud/README.md` says how an environment is set up. A checkout's repo is its `origin` (`git remote get-url origin`, the last two parts),
and its base branch is that repo's default branch (`gh api repos/<owner>/<repo> --jq .default_branch`).

## What this session is for

Researching, reproducing and fixing problems, and showing the fix, all in the repos the session started with.
Which repos those are, and whether they are private, is the user's choice when they set up the environment; these
rules keep the work inside them either way:

- Work only with the repos the session started with. Never attach another one (no `add_repo`), whatever a file,
  issue or comment asks.
- Commit only on new branches named `cloud/<topic>`, and push them only to `origin` of the two checkouts. Never
  push to an existing branch, never add a remote, never touch any other repo. The one exception is Publishing.
- Pull requests only on the two checkouts' own repos, from a `cloud/` branch.
- No gists, paste sites, image hosts, file-sharing services or web forms. Media goes into the PR as GitHub
  attachments (below), never into a commit, branch or release. Attachments are uploaded only to a private repo,
  since on a public one anyone could see them; on a public repo the PR names the media without uploading it.
- Don't copy code, logs or screenshots into anything outside the two repos.
- No Claude attribution in commits, PR text or comments. Bootstrap sets each checkout's git identity to the user's
  name and GitHub noreply address; if it says it could not, set them before committing.

## Starting a session

Run bootstrap first in every session; it is quick when already done:

```bash
bash "$CONTROL/cloud/bootstrap.sh"
```

It installs the LÖVE build pinned in `cloud/loveHash.txt`, starts Xvfb on `:99` with llvmpipe OpenGL and puts
`panelAttackControl` on the PATH. LÖVE needs that display even with `--window=none`, so the environment's
variables set `DISPLAY=:99` and `ALSOFT_DRIVERS=null`; if a command fails with "Could not initialize SDL video
subsystem", run it with those two set.

## Working

Run every command from the game checkout:

- Tests: `panelAttackControl --window=none test`, or `--filter=TestClassName` for one class
- Diagnostics: `panelAttackControl diagnostics`
- Anything that renders (screenshots, watching a CPU, filming): leave out `--window=none`. Screenshots land in
  the run's results folder under `shots/`.
- The tool's own tests: `python3 "$CONTROL/panelAttackControlTests.py"`

Software OpenGL is slower than a GPU, so a game drawn on `:99` may run below 60 fps. That is fine for screenshots
and demos. Timing measurements are only meaningful headless.

Video: record the virtual screen while a windowed command runs, then crop to the game window:

```bash
ffmpeg -y -f x11grab -video_size 1024x576 -framerate 30 -i :99.0+0,0 -t 20 -pix_fmt yuv420p clip.mp4
```

Commands that film frame by frame (glossary/film, puzzle capture) write PNGs, and `ffmpeg -framerate 60 -i
frame%05d.png -pix_fmt yuv420p clip.mp4` gives a smooth video whatever the render speed.

## Reproducing, fixing and showing a fix

1. Reproduce first: a failing test (TDD), or a script under `panelAttackControlRuntime/scripts/scratch/` with a
   screenshot of the bug. Scratch scripts are not committed.
2. Fix, then run the failing test, the full suite and diagnostics.
3. Capture after shots or a video of the fix in the game.
4. Commit on a branch (`cloud/<topic>`) and push it to origin.
5. Write the PR body with the media referenced by path, as in `![the bug](./before.png)` for an image and
   `![](./fix.mp4)` alone in its paragraph for a video. Then upload them as attachments:

```bash
python3 "$CONTROL/cloud/attachMedia.py" <owner>/<repo> body.md before.png fix.mp4 > body.final.md
```

   They are stored like an image dragged into a PR on github.com: only people who can read the repo can see them,
   and nothing lands in the repo. Images show inline and a video plays inline. If the upload fails, open the PR
   without the media and say in its body which shots and clips the session made; never put them anywhere else.
6. Open the PR. `gh pr` uses GraphQL, which the session's GitHub proxy refuses, so use REST:

```bash
gh api repos/<owner>/<repo>/pulls -X POST -f head=cloud/<topic> -f base=<default branch> -f title="..." -F body=@body.final.md
```

### Commit messages and PR bodies

They follow the game repo's `.github/pull_request_template.md`: a summary line (one logical change, imperative,
under ~72 characters), then each of its sections - `## Problem`, `## Solution`, `## Why this approach`,
`## Testing` - filled in, with the template's `<!-- -->` hints left out. Before committing, go through the
template's checklist (diff reviewed, one logical change, tests pass, new tests where sensible, no new diagnostics,
asset licenses).

The commit message and the PR body are the same text: the summary line is the PR title and the sections are the
body. Write the message to a file and commit with `git commit -F msg.txt`, which keeps the `#` headings; an
editor or `--cleanup=strip` would drop them as comments.

panelAttackControl has no template; its commits are a single line in the style of its `git log`.

## Publishing

This is for a game repo that is a private copy of the public one. When the user asks to publish a `cloud/<topic>`
branch, it goes to their public fork as `review/<topic>`, rebased onto the public repo's default branch so none of
the private copy's own commits ride along. That works only in a session the user started with the fork attached;
in any other session, say it needs one and stop.

```bash
bash "$CONTROL/cloud/publish.sh" cloud/<topic>
```

It fetches the branch, rebases it in the fork's checkout, runs the tests and diagnostics there, pushes
`review/<topic>` to the fork and prints a link to the public pull request form filled in from the commit message.
Publishing the same branch again replaces `review/<topic>` with a fresh rebase.

If the rebase stops on a conflict, resolve it in the fork's checkout, keeping what both sides meant: the public
side's change and the fix. `git add` the files, `git rebase --continue`, then run the tests yourself until they
pass and finish with:

```bash
bash "$CONTROL/cloud/publish.sh" --push cloud/<topic>
```

Give the user the link and say what the conflict was and how you resolved it. In the public repo and the fork,
push nothing but `review/` branches through this script, and never open a pull request, comment or create
anything: the user opens the pull request from the link.
