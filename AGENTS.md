# Working on the macOS dotfiles

- Edit the source in `dotfiles/`. Stow links individual files into the home directory. Keep private overrides in `~/.zshrc.local` and generated state outside the package. Stow can see Git-ignored files.
- Homebrew owns apps and system utilities. Use `dotfiles/.config/mise/config.toml` for runtimes and versioned CLIs. Check package ownership and transitive dependencies before removing a formula.
- Preserve existing VS Code settings and explicit executable paths. For a migrated binary, verify the path with `mise which <command>` and update only the affected settings and documentation.
- Keep Codex instructions, profiles and personal skills portable. Leave local trust, authentication, hooks and runtime state on the machine.
- Maintain Zsh startup order and idempotence. Test cleanup, pruning and VM operations with mocks in a temporary home. Use dry runs for previews. Avoid running real cleanup commands to validate changes.

Run `./scripts/doctor --repo-only` before delivery. For focused tests use `zsh -f scripts/test-cleanup.zsh` and `python3 scripts/test-behaviour.py`. After changing the set of managed files, run `./stow.sh --preflight` before applying links. Preserve existing targets on conflicts. For requested installation, run `./stow.sh` and verify the links.
