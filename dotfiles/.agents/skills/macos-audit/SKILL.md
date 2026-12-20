---
name: macos-audit
description: Perform a read-only macOS health, configuration, privacy, performance or software residue review. Use for a Mac audit or hardening recommendations.
---

# Audit a Mac

Keep the audit read-only. Select checks relevant to the requested scope. Avoid collecting credentials, private document contents, full environment dumps or unrelated personal data.

- Establish the macOS version, architecture and execution restrictions. If a sandbox masks host state, corroborate it with an authorised native read or give a precise local verification step. Treat inaccessible settings as unknown.
- For system protection and recovery, check FileVault, Gatekeeper, firewall state and exceptions, software updates, and backup destinations and recent successful backups. For privacy, distinguish an installed app, a permission request and an actual grant.
- For services and residue, correlate login items, launch agents, daemons and system extensions with installed applications and running processes. Distinguish pending removal after reboot from active components. A listening socket alone does not establish external reachability.
- For performance and storage, sample actual pressure or utilisation. Distinguish sparse VM disk capacity from allocated host blocks. Preserve user data, backups, containers and volumes.
- For developer tools, compare live paths and versions with Homebrew, mise and Stow sources. Check ownership before recommending removal. Reconcile dependencies and explicitly installed packages.

Rank findings by impact. Give the evidence, practical consequence, recommended fix, trade-off and verification step. Separate confirmed issues from optional preferences. If asked for commands, provide scoped steps with side effects and rollback where applicable. Apply only explicitly requested changes.
