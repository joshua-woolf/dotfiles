---
name: upgrade
description: Assess or upgrade versions across a project's application dependencies, runtimes, CI, images, Helm charts and services. Use for dependency refreshes and stack upgrades.
---

# Upgrade a project

1. Determine whether the user wants an inventory, a plan or changes. Respect a narrower target. For the whole stack, inventory manifests and locks, workspace packages, tool pins, CI actions, base images, charts, operators, CRDs and deployed services where relevant.
2. Check current stable releases against upstream registries and release notes. Record pinned, resolved and running versions separately. Identify runtime requirements, compatibility ranges, removed APIs and required intermediate releases. Distinguish chart versions from application versions.
3. Before applying changes, establish a baseline and a rollback route. For stateful upgrades, identify backup and restore requirements. Rehearse migrations on disposable data with fixture checks before and after. Never reset a user's environment to make tests pass.
4. Use the project's package manager and lockfile tooling. Group interdependent changes together. Update corresponding CI pins, examples and documentation. Avoid changing package manager or rewriting unrelated configuration during a version refresh.
5. Verify a clean locked install, relevant checks and the built artefact. Test integration boundaries affected by upgrades. For deployments, distinguish rendered configuration, a successful rollout and verified application behaviour.
6. Summarise old and new versions, tests performed, remaining gaps and any user action needed for rollout. For each deferred update, explain the actual constraint and the next compatible step.
