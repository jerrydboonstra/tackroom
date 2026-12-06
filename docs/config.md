# Configuration

Say where a scope's secret lives in `~/.config/tackroom/config`, which only you may write:

```
scope.<scope>.store=command
scope.<scope>.ref=<a command that prints the value>
scope.<scope>.env=<VARIABLE, for run>
```

A scope name is lower-case letters, digits and `-`, starts with a letter, and may not end in `-login`.

The stores:

- **command:** `ref` is a command of your own that prints the value. It gets no input, so it must not stop to ask you anything. `bw` reads its session from `BW_SESSION`. For example, one of:

```
scope.<scope>.ref=pass show <name> | head -n 1
scope.<scope>.ref=security find-generic-password -s <service> -a <account> -w
scope.<scope>.ref=keepassxc-cli show -q -a Password --no-password -k <key file> <database> <entry>
scope.<scope>.ref=bw get password <item>
scope.<scope>.ref=secret-tool lookup <attribute> <value>
```

- **onepassword:** `ref` is a 1Password secret reference, read with `op`:

```
scope.<scope>.store=onepassword
scope.<scope>.ref=op://<vault>/<item>/<field>
scope.<scope>.env=<VARIABLE, for run>
scope.<scope>.login-env=<VARIABLE holding a service account token; leave the line out to use op's own sign-in>
```

- **proton-pass:** `ref` is a Proton Pass reference with a field, read with `pass-cli`, which logs in with a personal access token.

```
scope.<scope>.store=proton-pass
scope.<scope>.ref=pass://<share-id>/<item-id>/<field>
scope.<scope>.env=<VARIABLE, for run>
scope.<scope>.login-env=<VARIABLE holding the personal access token>
```

**A token kept in a file works too.**

- **In the config:** write `login-file=<absolute path>` in place of `login-env`, for either store.
- **The file:** it must be yours alone (mode 600 or 400), and its first line is the token.
- **Who gets it:** only the call that logs in.

A token made with 'Use for AI agent' ticked makes pass-cli require PROTON_PASS_AGENT_REASON on every call; tackroom sets it for you (to your own value if you set one, else `tackroom: scope <scope>`). If a scope's config names that variable as its login, tackroom never sends it as the reason.

## Manager-specific features

Each of these works with the one manager its heading names.

### Proton Pass: keep a new token

On a Mac, copy the whole block Proton Pass shows for a new personal access token, then run `tackroom capture`. It leaves only the token on the clipboard, ready to paste. 60 seconds later it clears the clipboard, if the token is still there.
