# Setup

How to make the token each secrets store needs, give it vaults, and tell tackroom where it is. A token is for scripts and agents; your own password stays out of it. For where each setting goes, see [configuration](config.md).

## Why a token per agent

Each script or agent gets its own access token, not your password: a Proton Pass personal access token or a 1Password service account token.

- **Vault access:** grant a token access to one or more vaults in your password manager. It can reach only those.
- **Revoke one:** if a machine is lost or a token leaks, revoke that one token; the others keep working.
- **Keep it:** no master password on disk, only the token, in a file only you can read or in an environment variable.

## Vault access, for both stores

A Proton Pass personal access token and a 1Password service account token are each granted one or more vaults, and reach only those.

- **Simple start:** make one vault for agents, such as `agents`, and move or copy into it the credentials agents may use. Grant the token that vault.
- **One token per agent:** each agent gets its own, so you can revoke one without the others. For 1Password this also spreads the hourly limit below, which counts per token.

## Proton Pass

1. **Make the token.** In Proton Pass, make a personal access token (Settings, Access tokens), choose its vaults, and tick "Use for AI agent" if an agent will use it. The token shows once. ([Proton: access tokens](https://proton.me/support/pass-access-tokens); with `pass-cli`, `pass-cli personal-access-token create` and `pass-cli agent create <name> --expiration <time> --vault <vault>`.)
2. **Save it.** A raw token (a `pst_...` string), on any system, goes straight into a file only you can read, or an environment variable. On a Mac, an agent token's instruction block (the one with `PROTON_PASS_PERSONAL_ACCESS_TOKEN="..."` in it) can go through `tackroom capture` instead: copy the whole block, run it, and only the token stays on the clipboard ([configuration](config.md#proton-pass-keep-a-new-token)). `capture` rejects a bare token, the JSON `pass-cli agent create` prints, and any other system.
3. **Name it in the config.** Set `scope.<scope>.login-env` to the variable, or `scope.<scope>.login-file` to the file's absolute path.
4. **Done.** tackroom makes the store login and keeps the store session on disk. A new store login comes when the session is missing, dead, from another token or within about 20 minutes of its end (the session lasts two hours), so every call on the host that names the same `login-env` variable or `login-file` path shares one. A different variable or path is a different store session, even for the same token.

**Audit log.** With "Use for AI agent" ticked, each read is logged with its reason, end-to-end encrypted. You read it as the account owner with `pass-cli agent monitor <agent>`. tackroom sets the reason to `tackroom: scope <scope>` unless you set `PROTON_PASS_AGENT_REASON`. Sources: [pass-cli agent](https://protonpass.github.io/pass-cli/commands/agent/) and [Proton: access tokens](https://proton.me/support/pass-access-tokens).

**Changing access.** To change which vaults a token reaches, issue a new token with the vaults you want, save it as in step 2 (in the same file or variable), then revoke the old one in Proton Pass ([Proton: access tokens](https://proton.me/support/pass-access-tokens)).

## 1Password

1. **Make the service account.** In your 1Password account, make a service account, choose its vaults, and for each vault choose read or write. The token shows once. ([1Password: get started](https://www.1password.dev/service-accounts/get-started).)
2. **Know its limits.** The service account reaches only the vaults you chose and never your built-in Personal, Private or Employee vault or your default Shared vault.
3. **Save the token.** Put it in a file only you can read, or an environment variable, and set `scope.<scope>.login-env` or `scope.<scope>.login-file` as in [configuration](config.md).
4. **Done.** `op` signs in with the token, so there is no Touch ID prompt and no unlock.

**Changing access.** A service account's vaults and permissions are fixed when you make it. To change them, make a new service account, store its token in the same file or variable, and delete the old one. ([1Password: get started](https://www.1password.dev/service-accounts/get-started).)

**Plans and limits.** The service account docs list no plan restriction for making one. They give rate limits by account type ([1Password: rate limits](https://www.1password.dev/service-accounts/rate-limits)):

| Account type | Reads per token per hour | Requests per account per day |
| --- | --- | --- |
| Business | 10,000 | 50,000 |
| Teams | 1,000 | 5,000 |
| 1Password, Families | 1,000 | 1,000 |

The daily limit counts every service account in the account together, so many agents share it. On an individual or Families plan, 1,000 requests a day can run out fast for a fleet of agents.

## Install

`make install` copies tackroom to `~/.local/share/tackroom` and links `~/.local/bin/tackroom` to it. Put `~/.local/bin` on `PATH`. Without `make`, run `./install.sh`. Reinstall after updates.

If `~/.local/bin/tackroom` is something else, nothing is installed. `make install FORCE=1`, or `./install.sh --force`, replaces it.
