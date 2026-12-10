# Geist typeface

Source: https://github.com/vercel/geist-font, tag `v1.9.2` (commit `ef2597cfc42f4797676df105517ccc0a1cfa6569`), files `fonts/Geist/variable/Geist[wght].ttf`, `fonts/Geist/variable/Geist-Italic[wght].ttf`, `fonts/GeistMono/variable/GeistMono[wght].ttf` and `fonts/GeistMono/variable/GeistMono-Italic[wght].ttf`.
Copyright 2024–2026 The Geist Project Authors, SIL Open Font License 1.1. License: `LICENSES/geist-OFL-1.1.txt`.

Pentad ships the two variable fonts unmodified as `quickshell/assets/fonts/Geist-Variable.ttf` and `Geist-Italic-Variable.ttf` (only the file names changed). `quickshell/theme/Theme.qml` loads them with `FontLoader`, so the default `Geist` family works without a system font. Geist Mono ships the same way as `GeistMono-Variable.ttf` and `GeistMono-Italic-Variable.ttf`. `packaging/install.sh` links them into `share/fonts/pentad` of the install prefix, so terminals can use them: the `kitty.conf` that `tools/pentad_terminal_theme.py` writes asks for `Geist Mono`. The fonts are not sold on their own and keep their names and copyright notices, as the license asks.

SHA-256:

- `Geist-Variable.ttf`: `73894e0448cae90a92b6c2f8732b7bb9acb7b94c418bff559dad4a18e1de9659`
- `Geist-Italic-Variable.ttf`: `a464348abe41a6392f18d04c0ac2ad3c26619357ff5fdd76aff3059116f45e62`
- `GeistMono-Variable.ttf`: `87c2aff9723544a9adaea19d92e42a33705c9723624801b6e0224c2206a6af0d`
- `GeistMono-Italic-Variable.ttf`: `632bed258f849dec44d33b3cd2b0c8399821d530c087ed95ac7131016f7f895f`
