---
name: ship
description: Prepare a change for delivery, verify staged content, commit on request and verify a requested Git push. Use for shipping, committing or pushing repository changes.
---

# Verify and deliver Git changes

Determine the requested operations from the conversation. A bare skill invocation prepares and verifies the change. Commit and push each require the user's instruction. A request to push existing commits does not authorise a new commit.

1. Inspect the repository root, branch, upstream, recent commit style, `git status --short --branch`, staged and unstaged diffs, and relevant untracked files. Avoid printing credentials.
2. For “commit staged changes”, use the complete existing index without staging anything else. For a task-scoped commit, include only the requested work. Preserve unrelated staged and unstaged edits, including partially staged files. If mixed edits make the intended scope ambiguous, resolve that before committing.
3. Review the exact proposed change for generated files, secrets, unintended removals and missing tests. Run `git diff --cached --check` and relevant project checks. If other working changes affect results, verify the intended tree in isolation or explain the limitation.
4. If requested, commit with a concise message consistent with local history. Respect hooks. If a hook changes files, inspect the result before retrying. Verify the commit contents and remaining status.
5. For a requested push, confirm the destination and outgoing commits. Use a normal push to that branch. On rejection, inspect divergence and preserve others' work. Compare `git rev-parse HEAD` with `git ls-remote --heads <remote> refs/heads/<branch>` for the pushed branch.

Report the commit ID, verification outcome, remote branch if pushed and anything left in the working tree. Distinguish a verified remote revision from a CI result.
