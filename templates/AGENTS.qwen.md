<!-- qwen-local-coding:begin -->
## Coding with the qwen-local profile

- Confirm signatures, configuration keys and call sites with Serena, the project's symbol graph or targeted `rg` reads before editing. Use small, complete `apply_patch` edits.
- For a bug, first run a failing reproduction when feasible. After the fix, run the project's applicable build, typecheck, lint and test commands. Report the commands, exit codes and verbatim result lines. Identify unavailable checks.
- In the `qwen-local` profile, delegate broad code investigation to `architect` and an independent diff audit to a fresh `critic`. Use the read-only runner in `$flagship-code` for these roles when the parent is writable. Give each role scoped paths, an observable question and a short evidence budget. Use the full skill for difficult bugs and multi-file refactors.
- After two attempts produce the same failure, stop editing, inspect the full error and current state, then ask a fresh `architect` to diagnose the cause before another patch.
<!-- qwen-local-coding:end -->
