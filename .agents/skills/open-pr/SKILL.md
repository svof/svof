---
name: open-pr
description: >-
  Publish the current branch and open a pull request against svof/svof's in-client-svof (or the branch below it in a
  stack), with the plain sentence title and the body sections svof's pull requests use. Use when asked to open a PR,
  create a pull request, or push changes for review - whether that is asked for by a person, or reached at the end of
  an agent's task.
license: CC-BY-NC-SA-4.0
argument-hint: Optional hint about what this PR does (e.g. "track voice balance from GMCP")
user-invocable: true
---

## When to use

Use when the user asks to open a pull request, create a PR, or send their changes for review. This publishes the
current branch, then opens a PR against `in-client-svof` in svof/svof, the trunk. `master` holds the old class-based
svof and takes no new work.

Agents opening a pull request at the end of their own task use this too; steps 4 and 5 say what to do when there is
nobody to ask. Either way the branch must be finished first, because every push after the PR opens re-runs the build:

- It has been through the `review-own-change` loop, and the last round found nothing left to fix.
- The package builds, and every gate and Lua test that `.github/workflows/build.yml` runs passes, with the numbers
  they printed to hand (`CLAUDE.md`, "Build and verify"). The tests run under Lua 5.1 on CI; under a newer local Lua
  use the shim in `CLAUDE.md`, "CI".
- A difference the change means to make is in `tools/verify_baseline.json` (and `tools/derived_lists_baseline.json`
  where it applies), regenerated with `--write-baseline` in the same commit that causes it, never edited by hand.
- A new test has been seen to fail with the fix taken out, and the count of failures noted for step 4.
- Every file a scripted edit touched has been diffed. Nothing under the root `svo (*.xml)` files changed: they are the
  reference the build is verified against.

## Procedure

1. **Gather context.** Run `git status --porcelain` first. If anything is uncommitted, stop: ask the user to commit
   what belongs in the PR, or to confirm explicitly that it should be left out. A pull request is built from commits,
   so uncommitted work is silently absent from it.

   Then settle the base. It is `in-client-svof`, or for a change that needs another open PR's work, that PR's branch
   (a stack). `git fetch origin <base>` and run `git log origin/<base>..HEAD --oneline` for the commit messages,
   `git diff origin/<base>...HEAD` to see what actually changed, and `git branch --show-current` for the branch name.
   An empty commit list means there is nothing to open a pull request for; commits that are not yours in the list
   mean the base is wrong.

   `git branch --show-current` prints nothing on a detached HEAD. If it is empty, stop and ask the user to check out
   a named branch - every later step needs that name, and an empty one produces a malformed push and an unusable
   `--head`.

   List the open PRs (`gh api 'repos/svof/svof/pulls?state=open&per_page=100' --jq '.[] | "\(.number) \(.head.ref) -> \(.base.ref): \(.title)"'`)
   and note any that touch the same files. Almost every PR edits `build.yml` and the baselines, so two open at once
   usually conflict there; step 4's "Merge order" says how to land them.

2. **Write the title.** One sentence in the imperative, sentence case, no prefix and no full stop, saying what the
   change does in words a player of Achaea would use:

   ```
   Track voice balance from GMCP
   Send no serverside priority for lust
   Leave the game's curing settings to the player in custom mode
   Derive the herb and smoke cure-line maps from the dictionary
   ```

   Name the affliction, defence, skill or setting the player knows, not the function that changed, unless the change
   is only about code (the last example). Keep it short: PRs are squashed, so the title becomes the commit's subject
   on `in-client-svof`, and should stay true to what is merged.

3. **Draft the body.** There is no template. svof's PRs share this shape; leave out a section with nothing in it:

   - **No heading first:** a short paragraph saying what was wrong or missing, and how a player met it. Quote the game
     line or the GMCP message where that is the evidence. For a stacked PR, the first line is "Stacked on #<n>."
   - `## What changes`: bullets, one per behaviour or file, naming the file, the function or the trigger.
   - `## Behaviour` or `## What to know`: what a player will see differ, assumptions about the game's output, and
     plainly what has not been checked in the game ("Not tested in game yet.").
   - `## Verification`: each tool and what it printed: the test file and its checks and failures, the sabotage
     (the fix taken out, so many checks fail), the accepted differences before and after and which digests moved, and
     the gates. Say which gate failed locally and why, if any did.
   - `## Merge order`: which open PRs to merge before this one, and that whichever merges later regenerates the
     baselines and takes the next free gate number.
   - `## Not in this PR`: what was found and left for its own change.

   Write plainly: short sentences, what is true now rather than the story of the work. Use a table where it is the
   clearest form, as for a rule with cases.

4. **Settle draft versus ready for review.** With a person in the conversation, show them the draft title and body
   and ask which to open, and wait for both answers. Unattended, open ready for review and report the title and body
   with the URL - draft only when the branch is knowingly unfinished, or waits on a PR below it in a stack.
   `gh pr ready <number>` promotes a draft later, so draft is the reversible choice.

5. **Confirm where the branch goes before pushing anything.** Maintainers' branches live in svof/svof itself, which
   is also what lets a stack work (`gh stack` does not support stacks across forks); anyone else pushes to their
   fork. Derive the owner from the URL `git push` will use, as a checkout can have several remotes and a `pushurl`
   that differs from the fetch URL:

   ```bash
   BRANCH=$(git branch --show-current)
   PUSH_OWNER=$(printf '%s' "$(git remote get-url --push origin)" \
     | sed -E 's#\.git$##; s#^[a-zA-Z+]+://##; s#^[^@/]+@##;
               s#^[^/:]+(:[0-9]+)?/##; s#^[^/:]+:##; s#/[^/]*$##')
   ```

   This handles the `https://`, `ssh://` and `git@host:owner/repo` forms, with or without a port. If `$PUSH_OWNER`
   is empty or still contains `/`, `:` or `@`, the URL was not in a form this understands - stop and report it
   rather than building a malformed `--head`.

   - `svof`: the branch goes to the upstream repository. Check `gh api repos/svof/svof --jq .permissions.push` is
     `true`; if not, stop and ask for a fork. Never push to `in-client-svof`, `master`, or a branch someone else
     opened a PR from.
   - Anything else is a fork, and must be the account `gh` acts as (`gh api user --jq .login`). If it is not, show
     both values and ask before pushing; unattended, a match is confirmation enough. A fork cannot hold a stacked PR's
     base, so a stacked change from a fork waits for the PR below it to merge.

6. **Publish the branch** with `git push -u origin "$BRANCH"`. Do this every time, not only when the branch lacks an
   upstream - a branch that already tracks `origin` can still hold local commits that have not been pushed, and those
   would be missing from the pull request. A branch rebased since its last push (as every layer above an edited one in
   a stack is) needs `git push --force-with-lease origin "$BRANCH"`; never a bare `--force`.

   The push must succeed before continuing. If it fails, stop and report the error; do not open a pull request
   against a branch whose commits are not pushed.

7. **Open the PR** against the base from step 1, adding `--draft` if that is what step 4 settled on:

   ```bash
   gh pr create --repo svof/svof --base in-client-svof \
     --head "${PUSH_OWNER}:${BRANCH}" \
     --title "Do the thing the player will notice" \
     --body "$(cat <<'EOF'
   <the body from step 3>
   EOF
   )"
   ```

   Where `gh pr create` is unavailable (it needs GraphQL), the REST API opens the same PR:
   `gh api repos/svof/svof/pulls -f base=in-client-svof -f head="${PUSH_OWNER}:${BRANCH}" -f title=... -f body=...`
   (`-F draft=true` for a draft).

8. **Report the result** - the PR URL on success, the error output on failure - and watch the `build` workflow on it.
   CI runs Lua 5.1 and Linux line endings, so a gate that passed locally can still fail there: fix it with a new
   commit, never by loosening or skipping the gate.

9. **Ask a person to test it by hand.** This is the step that matters most: the gates and Lua tests prove the code
   does what its tests say, not that it cures, defends or tracks right in a real fight. Ask the human to install the
   `svof.mpackage` from the `build` run's artifact (or a local build) in Mudlet, log in to Achaea with a class the
   change reaches, and play through what the PR changes. Give them the exact steps: the class, what to do or what
   affliction to take, and what svof should echo or send. Never fake that test, and never call the change finished
   without it; unattended, end the report by saying it is still owed, as the body's "Not tested in game yet." does.

## Notes

- Never force-push without `--force-with-lease`, and never to a branch you did not open.
- Releases are cut by hand from the `build` workflow, never by opening or merging a PR.
