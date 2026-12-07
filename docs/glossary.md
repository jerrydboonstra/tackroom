# Glossary

The words tackroom's documents and messages use.

## secrets store
The place that keeps your secrets and hands one out when asked, such as a password manager.
Not: tackroom itself, which keeps no secret.

## store adapter
The file under `lib/tackroom/stores/` that reads a value from one kind of secrets store.
Not: a plugin you install, or the store's own program.

## store CLI
A secrets store's own command-line program, such as `op` or `pass-cli`, which only a store adapter may call.
Not: tackroom's command line.

## store program
The program a store adapter runs to read one scope's value: a store CLI, or a command store's `sh -c` template.
Not: the command you give to `run`.

## inheritable option
A shell option a caller's exported `SHELLOPTS` or `BASHOPTS` sets in tackroom's process; bash 3.2 inherits `SHELLOPTS` only.
Not: an option on tackroom's command line.

## secret reference
What a scope's `ref` key holds: how its store finds the secret.
Not: the secret itself.

## scope
The name you give one secret and how to get it.
Not: a permission, or the folder you are in.

## get
The command that prints one scope's value on stdout.
Not: a way to list or change secrets.

## run
The command that starts another command with values in its variables and masks them in what it prints.
Not: a shell that keeps the values set after the command ends.

## status
The command that lists each scope, its store and whether it is on a deprecated store or moved off one.
Not: a test of every scope: only a moved one is read.

## error shape
Exit 1, never 3, with one stderr line naming the store and the scope, and no value in it; an internal error is the one exception.
Not: the "not set up" answer.

## internal error
A failure tackroom's code did not catch: exit 1 with one stderr line naming a file and a line of tackroom's, no store or scope.
Not: a failing secrets store, which gets the error shape.

## command store
A store whose reference is an `sh -c` template: its output without trailing newlines is the value.
Not: the command you give to `run`.

## onepassword store
A store whose reference is an `op://` secret reference, which 1Password's `op` program reads.
Not: a login or session that tackroom keeps: `op` signs in by itself or with a token you name.

## masking filter
The part of `run` that prints `***` wherever a value appears in the command's output.
Not: a guarantee that a value cannot leak: a changed or encoded value passes.

## deprecated store
A store the config marks as on its way out, naming its replacement.
Not: a store that no longer works: get and run still read it.

## moved scope
A scope whose store is a deprecated store's replacement and is not itself deprecated.
Not: a scope still on the deprecated store.

## login-env
The config key `scope.<scope>.login-env`, or `TACKROOM_<SCOPE>_LOGIN_ENV`, that names the variable holding a store's login token.
Not: the token.

## login variable
The variable a scope's `login-env` names, which tackroom takes out of the environment before any store is asked.
Not: the token.

## login-file
The config key `scope.<scope>.login-file`, or `TACKROOM_<SCOPE>_LOGIN_FILE`, naming a file that holds a store's login token.
Not: the token.

## bootstrap names
`TK_BOOTSTRAP`, `TK_PROTON_TOKEN` and `TK_SESSION_DIR`, which tackroom keeps for itself and clears when it starts.
Not: settings of yours: a value you give them is dropped.

## store session
A secrets store's login, kept on disk by tackroom between calls.
Not: a coding agent's session.

## store login
The one store CLI call that signs in with a bootstrap token.
Not: the calls that follow it, which get no token.

## personal access token
Proton Pass's [bootstrap token](#bootstrap-token), with provider permissions that control its vault access.
Not: a tackroom scope, which names one secret, not provider permissions.

## service account
1Password's sign-in for scripts: it reads only the vaults it is given, and its token is the [service account token](#service-account-token).
Not: a person's 1Password account.

## service account token
1Password's [bootstrap token](#bootstrap-token), with provider permissions that control its vault access.
Not: a tackroom scope, which names one secret, not provider permissions.

## vault
A container in a secrets store that you can grant a [bootstrap token](#bootstrap-token) access to.
Not: a tackroom scope, which names one secret.

## bootstrap token
The token a store session logs in with, read from the variable a scope's `login-env` names or the file its `login-file` names.
Not: the secret a scope reads.

## stamp
The file beside a store session holding its login time and a SHA-256 of its token.
Not: the token, which tackroom never writes.

## proton-pass store
A store whose reference is a `pass://` reference with a field, which Proton's `pass-cli` program reads.
Not: your own `pass-cli` login: tackroom keeps a store session of its own.

## agent reason
The `PROTON_PASS_AGENT_REASON` value `pass-cli` needs on every call for a token marked for AI agents; your own value, else `tackroom: scope <scope>`, which it also gets when some scope names `PROTON_PASS_AGENT_REASON` as its `login-env`.
Not: the token or the ref.

## test tier
One of four kinds of test, each a folder of tests/: unit (in one process on the code's own files, or a repo check), integration (one command against real local things, with fakes for anything remote), functional (a whole use case end to end, offline), live (real stores or hosts, only with TACKROOM_LIVE=1).
Not: how much a change has to be tested.

## TACKROOM_BIN
The program the integration, functional and live tiers run; unset, it is the repo's bin/tackroom.
Not: a setting tackroom itself reads.

## build
One implementation of tackroom, such as the bash one.
Not: a compile step; tackroom has none.

## canary
A planted fake value that a test checks never reaches a command's output, logs, argv or a child's environment.
Not: a real secret.

## token block
The text Proton Pass shows when you make a personal access token, copied whole.
Not: the token alone.

## token
The Proton Pass personal access token inside a token block, which `capture` keeps.
Not: a secret reference, or a store session.

## sample block
A token block with its token replaced by a made-up one of the same shape, which the test of `capture` reads.
Not: a real token block.

## capture
The command that keeps only the token of a copied token block on the clipboard, and clears it later.
Not: a way to save a token: you paste it where you keep it.

## environment input
A variable or PATH lookup from the caller's environment that tackroom reads, or lets reach a program it starts; docs/where-this-holds.md lists each one it honours.
Not: a scope's value from a secrets store.
