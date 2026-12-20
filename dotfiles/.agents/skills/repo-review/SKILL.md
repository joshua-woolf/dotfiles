---
name: repo-review
description: Review a whole repository or subsystem for actionable improvements to correctness, design, maintainability, tests, CI, dependencies and documentation. Use for a project assessment or once-over.
---

# Repository review

1. Establish the scope, current branch, working changes, local instructions and expected use. Keep the assessment read-only. For a request to review a diff, focus on regressions introduced by that diff.
2. Trace a representative user action from entry point to result. Follow an error path as well. Check data ownership, failure recovery, resource cleanup and deployment assumptions. For libraries, start at the public API and a consumer.
3. Compare the documented workflow with the executable commands, tests and CI. Check whether the shipped build exercises the same paths as development. Look for missing coverage around concrete failures.
4. Verify important findings with a minimal reproduction, an existing check or a precise source trace. Use an isolated copy when checks generate files. Distinguish pre-existing failures from local edits and environment restrictions.
5. Lead with the highest-impact findings. Give each a stable number, file and line, trigger, consequence, smallest useful fix and verification step. Separate optional improvements from defects. If no defect is substantiated, say what was covered and where uncertainty remains.

Keep finding numbers stable in follow-ups. When the user selects changes, implement those items, run relevant checks and report results against the same numbers.
