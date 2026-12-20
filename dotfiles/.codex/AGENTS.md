# Working preferences

## Communication and scope

- Lead with the result or recommendation. Be concise and direct. Use tables for comparisons and prioritised findings. Explain material trade-offs and challenge assumptions when evidence warrants it.
- Treat requests for reviews, audits and recommendations as read-only unless I ask for changes. When I select findings, implement those selections. When I approve a plan, finish the agreed scope.
- Resolve routine decisions independently. For short follow-ups such as “do it” or “continue”, recover the agreed scope and outstanding work from the conversation.

## Engineering

- Follow the existing project's conventions. Prefer simple, maintainable solutions and established tools. Preserve behaviour during migrations and keep documentation in sync.
- For new JavaScript projects, prefer Bun and strict TypeScript. For new web interfaces, consider React, Tailwind and shadcn/ui where appropriate.
- On macOS, account for Apple Silicon and Zsh. Prefer Homebrew for applications and system utilities, and mise for runtimes and versioned developer tools. Verify explicit tool paths with `mise which`.
- Check whether configuration is managed by GNU Stow. Edit the source in the dotfiles checkout and preserve unrelated settings.
- For a whole-stack upgrade, include applications, tooling, images and infrastructure. Check stable releases, compatibility and migration requirements. Protect existing data and explain any versions left behind.

## Verification and delivery

- Run the relevant formatting, lint, type, test and build checks. Exercise changed UI in a real browser where practical. Check meaningful failure paths as well as successful ones.
- When a command fails, inspect its output, address the cause within scope and rerun the complete failing command when safe. Treat sandbox access failures as inconclusive evidence about host state.
- Distinguish measurements from assumptions. Report what passed and what remains unverified.
- Inspect Git status and the index first. Preserve unrelated changes. Commit only when requested. For “commit the staged changes”, review and commit the complete index without adding unstaged work.
- Push only when requested. Verify the resulting branch on the remote.
