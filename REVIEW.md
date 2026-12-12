# Review rules for tackroom

These rules are for code review only. What the project is and how it works is in the README and docs/.

## What counts as Important

Important is any change that breaks what a user relies on: a promise in docs/contract.md or the README, or a limit docs/where-this-holds.md states made worse.

Before judging the change, read docs/contract.md: it is the list of what tackroom promises.

Above all:

- a secret or a login token that reaches a place the contract says it doesn't: an error line, a log, a file, a process list, a `ref` command, another store, or `run`'s command;
- a value `run` doesn't mask where the contract says it does;
- a config or login file accepted that the contract says is refused;
- the wrong scope's secret handed out, or an empty one handed out as if it were real;
- an exit code or error line other than the contract's, above all "not set up" (exit 3) for some other fault, since callers fall back on it;
- anything hard to undo;
- an internal error or lost data;
- a race between two calls at once on one scope's store session;
- a break on bash 3.2, or on a Mac or on Linux, except where the contract says one only.

A nit is only a problem that harms nobody.
Never lower a secret or a login token reaching anywhere new.

## How many nits

At most five, the most useful ones, then a count of the rest. None on style or naming.

## Skip

- what `make test` already checks;
- the saved samples and fixtures under tests/;
- the limits docs/where-this-holds.md already states, such as "any program running as you can ask". A change that makes one of those limits worse is still Important.

## Always check

In what the change adds or touches:

- when a call to a password manager fails for good or gives an empty answer, the user gets the outcome the contract names;
- login variables are still removed wherever lib/tackroom/run.sh and the stores remove them today;
- the code still runs on bash 3.2, and on a Mac and Linux except where the contract says one only;
- a new store, option or exit code has a test and is in docs/contract.md.

## Evidence

A claim about behaviour cites a file and line.
