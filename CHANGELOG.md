# Changelog

## 0.3.5 (2026-12-29)

### Commands
- On a Mac with GNU coreutils first on PATH, `get`, `run` and `status` work again: tackroom's file checks use macOS's own `ls` and `stat`.
- `run` masks a very long line quickly. A 640 KB line holding a value took about 30 seconds on a Mac and now takes under one.
- `run` given the same scope twice now says the scope is named twice, not that another scope names the same variable.

### Install
- `install.sh` copies from `lib/tackroom` only `.sh` and `.pl` files, none starting with a dot, so it no longer copies an editor backup or a `.DS_Store` there.

## 0.3.4 (2026-12-11)

### Repository
- REVIEW.md tells a code review of tackroom to read docs/contract.md first, and counts as Important any change that breaks a promise there or in the README. It also lists what a review skips and what it always checks.

## 0.3.2 (2026-12-06)

### Stores
- `proton-pass`: a read that fails logs in again only if the session no longer works. A wrong reference no longer costs a login each time, or interrupts other calls' reads.

### Safety
- A `login-env` named `lower`, `upper` or `digits` gets "no login token". tackroom used to send text of its own as the token.

### Install
- `install.sh` works from another folder when `CDPATH` is set.

### Repository
- The social preview image shows the repository's address under the tagline.

## 0.3.1 (2026-12-05)

### Commands
- `get` and `status` exit 1 with one line when stdout is closed or nothing reads it, and never print the value, on bash 3.2 too.
- `run` exits 127 for a missing command and 126 for one that can't run, on bash 3.2 as on bash 5.
- When the process that reports the command's exit code is killed, `run` exits 1 with "the command's exit code was not read", where it printed bash's job line and an internal error. When its masking filter is killed, bash no longer prints a job line beside tackroom's own.
- `run` checks that awk is installed before it asks any store.
- On a scope whose store keeps a session (proton-pass), `run`'s command gets the caller's file descriptor 5 as it is, not a closed one.
- Closing the terminal right after `tackroom capture` returns no longer leaves the token on the clipboard.

### Safety
- A login variable reaches only its own scope's store: never another store's program, `op`'s token or `pass-cli`'s agent reason.
- A `login-env` that isn't a variable name, or that names a `TACKROOM_` setting, stops every command, and a `login-file` error never shows a value that isn't a path.
- `get`, `run` and `status` check each scope's config before they ask any store, and `status` lists what is wrong, a missing `op` included.
- tackroom refuses a config, a login file or a store session's files when a folder, link, hard link or ACL entry lets anyone else change them, and reads each one only through the file it checked.
- Variables named `tk_*` that a caller exports, `tk_env` included, no longer survive tackroom's start-up, so none can choose the program that gets a token.

### Docs
- The README is shorter and explains why each script or agent gets its own access token. Each store's settings move to docs/config.md, and moving between stores to docs/moving-stores.md.
- A new page, Where this holds, says what tackroom guards in each Claude Code and Codex mode, in a plain script and under cron, and what it leaves to your setup.
- The setup page saves a raw Proton Pass token directly on every system, and keeps `tackroom capture` for a Mac agent-token block.

### Repository
- The bash 3.2 test runs on a GitHub-hosted macOS runner, where /bin/bash is 3.2, on each pull request.
- Workflow guards also refuse NEL, U+2028 and U+2029, which GitHub's YAML parser reads as line breaks.
- tackroom's perl moves from inline one-liners into two checked files, and the contributor notes say a new language needs the maintainer's OK.

## 0.3.0 (2026-11-30)

### Install
- A published copy of tackroom now has a Makefile, so `make install` works from it.

### Docs
- The README leads with the password managers tackroom supports, shows how to use the others through the command store, and gathers one manager's features in their own section.
- The README has badges, says what tackroom runs on and where to clone it, and shows `run` with several scopes.

### Repository
- The published repo runs its tests on pull requests and on pushes to main, and CodeQL scans its GitHub Actions workflows.

## 0.2.0 (2026-11-30)

### Commands
- `tackroom capture` takes the token out of a copied Proton Pass token block, leaves only it on the clipboard and clears it after 60 seconds (macOS).

### Errors
- tackroom runs in strict mode, and a failure it did not expect now prints one line, `tackroom: internal error at <file>:<line>`, and exits 1.
- `tackroom status` now reports an unexpected failure while checking a scope instead of passing over it.
- On bash 3.2, a missing tackroom file now gives the usual error line instead of bash's own message.

### Install
- `install.sh` now stops at the first failure with one `install:` line and leaves no temporary file behind.

### Safety
- `get` and `run` now keep every configured scope's login variable away from command stores and from the command `run` starts, not only those of the scopes you asked for.

## 0.1.1 (2026-11-29)

### Install
- `make install`, or `./install.sh`, installs tackroom for your user and links it into `~/.local/bin`.

### Stores
- `login-file`: a scope can read its login token from a private file, so a host no longer has to put the token in the environment.

### Safety
- A login token now reaches only the store program that uses it, not a command store's program or another store's.
- tackroom now ignores your shell options: an exported SHELLOPTS or BASHOPTS can no longer make `get` succeed with no value or loosen its name checks, and neither is passed to the programs it starts.

## 0.1.0 (2026-11-29)

The first release. tackroom gives your scripts and agents one way to ask for a secret, whichever password manager holds it.

### Commands
- `tackroom get <scope>` prints one secret from the store the scope names, and exits 3 when the scope isn't set up, so a caller can fall back.
- `tackroom run <scope>[,<scope>] -- <command>` starts the command with each value in its own variable, and prints `***` wherever a value shows up in its output.
- `tackroom status` lists each scope and its store, and says which are on a deprecated store or have moved off one. `get` and `run` warn when a scope's store is deprecated.

### Stores
- `command`: a command of your own whose output is the value.
- `onepassword`: reads an `op://` reference with 1Password's `op`, signed in through the desktop app or a service account token.
- `proton-pass`: reads a `pass://` reference with `pass-cli`, logging in with a personal access token and keeping that login for up to two hours, so scopes that share a token log in once. A token made with 'Use for AI agent' ticked makes pass-cli require PROTON_PASS_AGENT_REASON on every call; tackroom sets it for you (to your own value if you set one, else `tackroom: scope <scope>`).

### Safety
- With a caller's allexport on (`set -a` in an exported SHELLOPTS), tackroom no longer passes one scope's value, or its own variables, to the store programs and commands it starts.
- A login token reaches only the store's login call, and `run` keeps it out of the command's environment.
- Each scope's `login-env` must be a plain variable name, and a scope name may not end in `-login`.
- Only the store files under `lib/tackroom/stores/` may call a store's own program. A test holds that.

### Docs
- `docs/contract.md` gives the exit codes and lines a caller can rely on, and `docs/glossary.md` gives the words.
