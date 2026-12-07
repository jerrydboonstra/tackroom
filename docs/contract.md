# The tackroom contract

What a caller (a script, or another tool) can rely on. The words used here are in the [glossary](glossary.md). The contract tests, `tests/integration/contract-get.sh` and `tests/integration/contract-run.sh`, hold tackroom to it.

## Exit codes and lines

Each row is an exit code, a name and the fixed line on stderr, separated by tabs (the `deprecated` row is a warning, shown with the code of a `get` that works):

```contract
0	value	
3	not-set-up	tackroom: scope <scope> not set up
1	error	tackroom: store <store> scope <scope>: <reason>
1	internal	tackroom: internal error at <file>:<line>
1	code-lost	tackroom: store - scope -: the command's exit code was not read
0	deprecated	tackroom: scope <scope> uses deprecated store <store>; move it to <replacement>
1	usage	tackroom: usage: tackroom get <scope> | tackroom run <scope>[,<scope>...] -- <command> | tackroom status | tackroom capture
```

- **Not set up:** neither the config nor the environment says anything about the scope. This is the one case where your tool should fall back to its own setting, also when tackroom is not installed.
- **The error shape:** anything else that goes wrong exits 1, never 3, with one line on stderr naming the store and the scope (`-` stands for a store that is not known). The line never holds the value or anything the store said. The wording of `<reason>` is not part of the contract. Your tool should stop. `status` can also exit 1 without this line: see [status](#status).
- **An internal error, the one exception to the error shape:** a failure tackroom's own code did not catch exits 1 with the one stderr line `tackroom: internal error at <file>:<line>`, which names no store and no scope, since none is known, and no value, argument or command. It is a bug in tackroom, so report it with the line. The file and line are not part of the contract.
- **A wrong command line:** the usage line, and exit 1.

## Config

Say where a scope's secret lives in `~/.config/tackroom/config`, which only you may write:

```
scope.<scope>.store=command
scope.<scope>.ref=<a command that prints the value>
scope.<scope>.env=<VARIABLE, for run>
scope.<scope>.login-env=<VARIABLE holding the store's login token>
scope.<scope>.login-file=<path of a file holding the store's login token, instead of login-env>
store.<store>.deprecated=<replacement store>
```

The last key marks a store as on its way out: see [deprecated stores](#deprecated-stores). An empty value marks nothing; a value that is not a store name (lower-case letters, digits and `-`, starting with a letter) gets the error shape for the scopes on that store.

`env` takes a variable name the shell can set, except one that starts with `tk_` in any case (tackroom's own) and one the shell will not hold as given, such as `RANDOM`: those get the error shape. Give the one your command reads, and never one such as `PATH` that changes how programs run.

`login-env` names the variable that holds the token a store logs in with, for a store that takes one: letters, digits and `_`, not starting with a digit, with `tk_` in any case or with `TACKROOM_`, and not `PATH` or `HOME`. Any other name gets the error shape, and an empty one names nothing. That holds for every configured scope, asked for or not: while any scope's `login-env` (or `TACKROOM_<SCOPE>_LOGIN_ENV`) is not such a name, no store is asked, and the error shape names that scope. The command store takes no token; the [onepassword store](#the-onepassword-store) can, and the [proton-pass store](#the-proton-pass-store) needs one. `run` removes every configured scope's login variables from the command's environment; a variable that is also some scope's `env` holds that scope's value instead. A shell variable that cannot be unset, such as `UID`, is left as it is.

**A token reaches only the store program that uses it.** tackroom takes every configured scope's login variables out of the environment before any store is asked: no command store's `ref`, no other store's program and not `run`'s command gets one. It does the same with an `OP_SERVICE_ACCOUNT_TOKEN` or `PROTON_PASS_PERSONAL_ACCESS_TOKEN` that you set, which no `ref` gets; `op` and `pass-cli` never get each other's, and `run`'s command gets them as the [onepassword](#the-onepassword-store) and [proton-pass](#the-proton-pass-store) sections say. A `login-env` makes its variable a login variable whatever its name: a scope whose `login-env` is `OP_SERVICE_ACCOUNT_TOKEN` keeps it from every other scope's `op`, and a onepassword scope whose `login-env` is `PROTON_PASS_AGENT_REASON` keeps it from `pass-cli`, which gets the default reason instead. A store session reads its token only from a variable that was in the environment tackroom started with, never from one of tackroom's own. Variables named `tk_...` are tackroom's own: one you export reaches no program tackroom starts.

`login-file` names a file that holds that token instead, as hosts that run unattended often keep it. The path is absolute. The file is yours, a regular file and not a link, with no permission for your group or others (mode 600 or 400), [private](#private-files) as below. Its first line is the token, with or without a newline after it, a trailing carriage return removed, and later lines are ignored; an empty first line is no token, and neither is a file that cannot be read. The error line names the path, with characters other than letters, digits, `_ . / + -` shown as `?`, and never what the file holds; a value that is not an absolute path is not named, since it may be the token itself. Only the call that logs in gets the token: nothing in `run`'s command has it. A scope sets `login-env` or `login-file`, and both is the error shape. The command store takes no token and does not look at the file. A token made with 'Use for AI agent' ticked makes pass-cli require PROTON_PASS_AGENT_REASON on every call; tackroom sets it for you (to your own value if you set one, else `tackroom: scope <scope>`). When a scope names PROTON_PASS_AGENT_REASON as its `login-env` (a onepassword scope's token, say), your value is that token, so pass-cli gets `tackroom: scope <scope>` instead.

Each line is `key=value`, split at the first `=`, with no quoting: what follows the `=` is the whole value, quotes included. A line that starts with `#` is a comment, a line tackroom does not know is ignored, and when a key repeats, the last one counts. tackroom refuses a config that another user owns or that its group or others can write, or that is not [private](#private-files) as below, even when the environment sets everything. The config may be a link (a dotfile manager's, say): each link on the way, and the file it leads to, is checked where it is.

The environment variables `TACKROOM_<SCOPE>_STORE`, `_REF`, `_ENV`, `_LOGIN_ENV` and `_LOGIN_FILE` (the scope in capitals, `-` as `_`) win over the file, key by key. A scope name is lower-case letters, digits and `-`, and starts with a letter. It may not end in `-login`, because the `_ENV` variable of a scope `x-login` would be the same variable as the `_LOGIN_ENV` one of scope `x`: such a name gets the error shape, with `-` for the store, wherever the config or the environment names it.

## Your shell options

Run tackroom by name: its installed link, or its path. Then it runs as it would with none of your shell options: its first line starts bash with `-p`, so an exported `SHELLOPTS` or `BASHOPTS`, `BASH_ENV` and exported shell functions do not change it. Neither `SHELLOPTS` nor `BASHOPTS` is passed on to a store program or to the command `run` starts: a store program starts with bash's defaults, not your options.

Running it as `bash tackroom` under an exported `SHELLOPTS` is outside this contract: that goes round the first line, and with `onecmd` or `noexec` tackroom then exits 0 having done nothing.

## capture

```sh
tackroom capture
```

macOS only, and in the bash build only. Copy the whole block Proton Pass shows when you make a personal access token, then run it. It reads the clipboard, finds the one `PROTON_PASS_PERSONAL_ACCESS_TOKEN="..."` assignment whose value is a token (`pst_...::...`), and leaves only that token on the clipboard, with no newline: paste it where you keep it. It says how many characters the token has, never the token, and exits 0.

- **No token, or more than one:** one stderr line saying which, exit 1, and the clipboard is left as it was. A line of `capture` names no store or scope, so it is not the error shape.
- **Clearing:** 60 seconds later `capture` clears the clipboard, if it still holds the token; anything you copied in between stays. A helper that holds the token's sha256 alone waits for that, and lasts after your terminal closes.
- **Where the block goes:** nowhere. Neither it nor the token is written to a file or a log, printed, or put in a program's arguments or environment.
- **What it cannot do:** a clipboard history app, or Apple's Universal Clipboard, may keep or copy what was on the clipboard, and `capture` cannot take it back from them.

## get

```sh
tackroom get <scope>
```

On exit 0 it prints the value and one newline on stdout and nothing on stderr, so a script takes it with `value=$(tackroom get <scope>)`. On any other exit it prints nothing on stdout.

If the value cannot be written, because stdout is closed or its reader has gone, get exits 1 with its one line, whether SIGPIPE is ignored or not. If stderr's reader has gone too, that line is lost and the exit code stays.

## run

```sh
tackroom run <scope>[,<scope>...] -- <command> [arguments]
```

- **Order:** `get`, `run` and `status` each check a scope the same way before its store is asked: what the config and the host alone show (the reference's shape, for `proton-pass` that a login variable or login file is set, and that the store's program, `op` or `pass-cli`, is on the PATH); a scope set up wrong gets the error shape. `run` does this as a full first pass over every scope; `status` checks each scope as its listing reaches it. Then, if any scope is not set up, tackroom prints that line and exits 3 before any store is asked. Only then are the stores read. A value with a newline in it is refused.
- **The command:** it gets each value in the variable its scope names, without the variables any configured scope names as `login-env`, and reads your stdin. What it prints on stdout and stderr is passed through with every value replaced by `***`. File descriptors 6 to 9 are not passed to it. Any other descriptor you open (3, 4 or 5) reaches it as it is, and what it writes there is not masked. A scope whose store keeps a [store session](#store-sessions) (`proton-pass`) takes its session lock on one of tackroom's own descriptors, so fd 5 reaches the command like the others.
- **Exit code:** the command's own, 3 included. So after `run`, treat 3 as "not set up" only when the "not set up" line came: it comes only before the command starts. A signal gives 128 plus its number, and a command that is not found gives 127. If the command can't start for another reason, you see your shell's error and its exit code, which can differ between bash versions. If tackroom cannot read the command's code, because the process that reports it was killed, run fails closed: exit 1 and the line `tackroom: store - scope -: the command's exit code was not read`.
- **A closed stdout or stderr:** if you start `tackroom run` with one closed, it is treated as `/dev/null`: that output is dropped and the command's own code passes through.
- **A reader that stops early:** with `| head` and the like, the command meets a broken pipe as it would without tackroom, its code passes through and tackroom says nothing. Where SIGPIPE is ignored by whatever calls tackroom, it may report lost output instead and exit 1.

What the masking does not do:

- **Text, line by line:** output is treated as text. A line without its newline, such as a prompt, appears when the line ends, and some systems' `awk` passes output on in blocks. A zero byte may cut a line short.
- **Short values:** every place a value appears is masked, so a value of one or two characters masks much ordinary text.
- **Overlaps:** values that overlap or sit side by side show as one `***`.
- **Changed values:** a value the command encodes, splits or writes straight to the terminal device is not masked.
- **Order and waiting:** the order between stdout and stderr lines may change, and tackroom waits for a background process that keeps the output open.
- **Signals:** tackroom does not pass a signal on. A signal sent to tackroom alone stops tackroom and leaves the command running; Ctrl-C in a terminal reaches both.

## status

```sh
tackroom status
```

It prints one line on stdout for each scope that the config or a `TACKROOM_<SCOPE>_STORE` variable names, `<scope> <store> <state>`:

- **ok:** the store is neither deprecated nor a replacement. The value is not read.
- **deprecated:** the store is deprecated. The warning line comes on stderr; nothing else about the scope is checked, and the value is not read.
- **moved-ok** or **moved-failed:** the store is a deprecated store's replacement, and not deprecated itself. The value is read and thrown away; `moved-failed` also covers a scope set up wrong. Nothing the store says is shown.

`status` runs the same checks as `run` on every scope that is not deprecated, a missing `op` or `pass-cli` included. A scope set up wrong that is neither deprecated nor moved, a config key whose scope name breaks the name rule, and a name that ends in `-login`, get the error shape on stderr instead of a status line; `status` still lists the rest. If checking a scope hits an [internal error](#exit-codes-and-lines), that error's line replaces the scope's status line. `status` exits 1 when any scope is deprecated, moved-failed or set up wrong, or ended in an internal error, and otherwise exits 0, with nothing set up too.

## Private files

The config, a `login-file` and a store session's files and folders are refused unless all of these hold:

- **The file itself:** yours, not a link, a regular file with one hard link (or, for a session, a folder), and with no ACL entry. The config may be readable by your group or others; nothing else may be.
- **The folders above it:** the path is followed one part at a time, as the system follows it, through every linked folder and every link those lead to. Each link on the way is yours or root's (whoever owns a link can replace it, even in a sticky folder), and every folder reached is yours or root's, has no ACL entry that grants anything, and neither your group nor others can write it, unless it has the sticky bit (as `/tmp` does), which keeps them from renaming or removing what is yours in it. (macOS puts an entry on every home folder that only denies: that one passes.) A folder your group can write is refused even when you are the group's only member, as with a umask of 002, which makes new folders mode 775: `chmod g-w` it.
- **The read:** for the config and a `login-file`, tackroom notes the file's inode and device before it checks it, opens it once, and reads it only when the open descriptor is that same file, so a file swapped in between the check and the read is refused. A store session's own small files are read by name: the folder checks above keep anyone else from swapping them. On Linux it asks `/proc/self/fd`; on macOS it asks `lsof`, which takes about 40 ms for each file read this way (the config, and a `login-file`). A system with neither, or an `lsof` that fails, gets the error shape. ACL entries are read with `ls`.

## Store sessions

A store that logs in keeps one store session on disk for each store and `login-env` name or `login-file` path, so every scope that names the same one shares it. The command store keeps none, and neither does the [onepassword store](#the-onepassword-store): `op` keeps its own. The [proton-pass store](#the-proton-pass-store) keeps one.

- **Where:** `tackroom/sessions/<store>.<login-env>/`, or `<store>.f-<the first 16 hex digits of the path's SHA-256>/` for a `login-file`, under `XDG_STATE_HOME` when that is an absolute path, else under `~/.local/state`, with a `.lock` and a `.stamp` file beside it. Folders and files are yours alone; one that is a link, another user's, open to your group or others, or otherwise not [private](#private-files), gets the error shape, and so does a folder above the state folder that another user can change.
- **How long:** the session stays on disk for up to the store's session lifetime, and is made again shortly before that ends, when the store no longer accepts it, or when the token differs from the one it was made with. A rotated token therefore takes over at once, and the old session's folder is removed then.
- **The token:** read from the variable `login-env` names or the file `login-file` names; unset or empty is the error shape. So give each store its own login variable: in `run`, a onepassword scope read after a store-session scope that names the same one gets the error shape.
- **Waiting:** callers take turns to check and log in. A caller waits up to 150 seconds for its turn, for each scope, then gets the error shape. Logging in needs system `perl`, with its core modules only.

## Deprecated stores

`get` and `run` work as before on a scope whose store is deprecated, with the same exit codes, and first print this line on stderr: `tackroom: scope <scope> uses deprecated store <store>; move it to <replacement>`. `run` prints it for each such scope, after the exit 3 check and before any store is asked.

## The command store

`store=command` makes `ref` a template that is run with `sh -c` in your home folder, with no input. Its output with trailing newlines removed is the value; other whitespace is kept, and zero bytes are lost, so it cannot carry binary data. A non-zero exit, or output that is empty or only whitespace, is an error. What it writes to stderr is thrown away, so to find out why it fails, run it yourself.

## The onepassword store

`store=onepassword` reads `ref`, a 1Password secret reference that starts with `op://`, with `op read`. The `op` program must be on your `PATH`; the error line says so when it is not. Its output with trailing newlines removed is the value. A failure, empty or whitespace-only output, or a `ref` of any other kind is an error. What `op` writes to stderr is thrown away, so to find out why it fails, run `op read` yourself.

It signs in one of two ways, and tackroom never runs `op signin`:

- **With `login-env` or `login-file`:** the variable or the file holds a 1Password service account token. That one `op` call gets it as `OP_SERVICE_ACCOUNT_TOKEN`. An unset or empty one is an error.
- **Without either:** `op` uses its own sign-in, and its desktop app may ask you to approve the read. tackroom checks nothing first. If you set `OP_SERVICE_ACCOUNT_TOKEN` yourself and no scope names it as its `login-env`, `op` signs in with it and gets it unchanged.

When any scope in a `run` is on this store, the command does not get `OP_SERVICE_ACCOUNT_TOKEN`, whoever set it, unless it is a scope's `env`: then it holds that scope's value. Each scope is one `op read`.

## The proton-pass store

`store=proton-pass` reads `ref`, a Proton Pass reference of the form `pass://<share-id>/<item-id>/<field>` or `pass://<vault name>/<item title>/<field>` (`pass-cli`'s help shows only the ID form, but names work too), with `pass-cli item view`. The field is required, and any other `ref` is an error. The `pass-cli` program must be on your `PATH`. Its output with trailing newlines removed is the value; empty or whitespace-only output is an error. A read that fails is tried once more, after a new login only if the session no longer works. What `pass-cli` writes to stderr is thrown away.

- **Signing in:** `login-env` or `login-file` is required and names the variable or file holding a personal access token; `login-env` may not be `PROTON_PASS_AGENT_REASON`. Only `pass-cli login` gets it, as `PROTON_PASS_PERSONAL_ACCESS_TOKEN`.
- **Where its session lives:** in the [store session](#store-sessions) folder for `proton-pass` and that variable's name or file's path, made again every two hours or sooner. tackroom sets `PROTON_PASS_KEY_PROVIDER=fs`, so `pass-cli`'s key is a file in that folder and your own `pass-cli` login is not touched. A login replaced this way is removed from this machine only, with `pass-cli logout --force` or by removing the folder: your token is not revoked.

When any scope in a `run` is on this store, the command does not get `PROTON_PASS_PERSONAL_ACCESS_TOKEN`, whoever set it, unless it is a scope's `env`: then it holds that scope's value.
