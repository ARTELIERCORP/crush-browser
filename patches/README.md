# Crush Patch Queue

Place numbered unified diff patches (`0001-description.patch`, `0002-description.patch`, ...) in this directory.

During `scripts/sync-source.ps1`, every `*.patch` file in `patches/` is validated with `git apply --check` and applied in lexical filename order on top of the extracted Firefox release source tree.

Keep patches focused and minimal so rebasing between bi-weekly Firefox releases stays clean.
