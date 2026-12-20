---
name: modernise
description: Plan or implement a project migration to modern tooling or a new web stack while preserving existing behaviour. Use for rewrites, stack migrations and legacy application modernisation.
---

# Modernise an existing project

1. Identify the outcome, constraints and whether the user wants recommendations or implementation. Map the current build, runtime, deployment and supported platforms. Explain which changes solve a concrete problem and which can wait.
2. Capture the behaviour users depend on. Include endpoints, CLI flags, persisted state, file formats, keyboard interaction, responsive layouts and error states where applicable. Reproduce a representative journey and establish regression checks before replacing its implementation.
3. Respect the selected stack. For a new web layer with no stated preference, evaluate Bun, strict TypeScript, React, Tailwind and shadcn/ui against runtime compatibility, offline needs and project size. Preserve static deployment when it is a requirement.
4. Migrate a working path end to end, then extend it. Keep boundaries testable and data migrations reversible. Update scripts, locks, CI, containers and setup instructions together. Retire obsolete dependencies only after verifying their replacements.
5. Compare the production build with the baseline using realistic inputs. Exercise browser behaviour at supported screen sizes and verify reloads, failure handling and accessibility. For performance claims, compare the same workload and settings before and after.

Report preserved behaviour, intentional differences, verification results, migration steps and remaining risks. Keep deployment and publication separate from local implementation unless requested.
