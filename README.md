<p align="center"><img src="images/logo.png" alt="tackroom: a plank door, its iron hasp held by a closed red padlock" width="220"></p>

# tackroom

[![CI](https://img.shields.io/github/actions/workflow/status/jerrydboonstra/tackroom/tests.yml?label=CI)](https://github.com/jerrydboonstra/tackroom/actions/workflows/tests.yml) [![license: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE) [![release](https://img.shields.io/github/v/release/jerrydboonstra/tackroom)](https://github.com/jerrydboonstra/tackroom/releases)

**One way for scripts and agents to ask for a secret, from any password manager.**

tackroom works directly with Proton Pass and 1Password and makes their credentials easy for scripts and agents to use, at scale: many agents ask many times, with no sign-in per ask.

- **Proton Pass:** an access token means no sign-in, and Proton can log each read an agent makes.
- **1Password:** a service account token means no Touch ID and no unlock.

Name each secret once and say where it lives. Scripts and agents ask by name, whichever store holds it. 1Password and Proton Pass are built in; other CLIs use the command store ([which managers](#password-managers)). `tackroom run` gives secrets to one command and masks them in its output.

[Where this holds](docs/where-this-holds.md): what it guards under Claude Code, Codex, scripts or cron.

## The name

A tack room is the locked room where a ranch keeps its gear.

## Password managers

| Manager | Support | Gap | Expected effort | Next |
| --- | --- | --- | --- | --- |
| 1Password | ✅ Full | | | |
| Proton Pass | ✅ Full | | | |
| pass (password-store) | ◐ Partial | gpg-agent must have the passphrase cached, or it prompts | ●○○○ | contributions welcome |
| macOS Keychain | ◐ Partial | the "allow access" prompt can stall a script | ●●○○ | planned |
| KeePassXC | ◐ Partial | asks for the database password, unless you use a key file | ●●○○ | contributions welcome |
| Bitwarden | ◐ Partial | you run bw unlock first, and keep its session key | ●●●○ | contributions welcome |
| Linux Secret Service | ◐ Partial | needs an unlocked keyring; headless servers have none by default | ●●●● | contributions welcome |
| Anything else with a CLI | ◐ Partial | you handle any login | — | contributions welcome |

- **Full:** tackroom reads the store itself and gives clear errors; it uses the store's own login (a token, or the app's sign-in).
- **Partial:** it works through the command store: you name the command that prints the secret and handle unlocking.
- **Expected effort:** ●○○○ to ●●●● is the work to reach full.
- **Add one:** a full store is one file in `lib/tackroom/stores/`; contributions welcome.

## Install

Needs macOS or Linux (GNU coreutils 8.30+), bash 3.2+, and `perl` for a store that logs in. Clone this repo, then:

```sh
make install
```

Without `make`, run `./install.sh` ([more](docs/setup.md#install)). To [move between stores](docs/moving-stores.md).

## Set up

Each script or agent gets its own access token, not your password.

[Setup](docs/setup.md) covers vault access, making and saving a token, and changing access.

## Use it from your tool

Say where a scope's secret lives in `~/.config/tackroom/config`, which only you may write. [Configuration](docs/config.md) covers each store, token files and `tackroom capture`.

Read a secret, or give it to one command:

```sh
tackroom get <scope>
tackroom run <scope>[,<scope>...] -- <command> [arguments]
```

Exit 3 from `get` means the scope is not set up. [The contract](docs/contract.md) has exit codes and masking limits; [the glossary](docs/glossary.md) has terms.

## How far to trust it

- **Tests:** unit, integration and functional tiers in [tests/](tests/), run by `make test` and by [CI](.github/workflows/tests.yml), which also runs macOS's bash 3.2.
- **Live Proton Pass:** [one test](tests/live/proton-pass.sh) runs by hand against a real account, never in CI.
- **Limits:** tackroom does not check who is asking; the "Where this holds" page above lists what it guards and what it doesn't.

## License

[Apache License 2.0](LICENSE). What changed in each release: [CHANGELOG.md](CHANGELOG.md).

<p>
  <a href="https://github.com/jerrydboonstra/imagegen">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/jerrydboonstra/imagegen/imagegen-v0.3.0/docs/assets/built-with-imagegen-dark.svg">
      <img src="https://raw.githubusercontent.com/jerrydboonstra/imagegen/imagegen-v0.3.0/docs/assets/built-with-imagegen-light.svg" alt="Logo made with imagegen" width="148" height="48">
    </picture>
  </a>
</p>
