# Move from one store to another

Mark the store you are leaving, naming its replacement:

```
store.<store>.deprecated=<replacement store>
```

`get` and `run` keep working on its scopes, and print one line on stderr before they read the store: `tackroom: scope <scope> uses deprecated store <store>; move it to <replacement>`. An empty value marks nothing.

`tackroom status` prints one line for each scope in the config or in a `TACKROOM_<SCOPE>_STORE` variable, `<scope> <store> <state>`:

- **deprecated:** still on a deprecated store. Its value is not read, and the warning line above comes on stderr.
- **moved-ok** or **moved-failed:** on a store that a deprecated store names as its replacement. The value is read and thrown away, to show that it still can be; nothing the store says is shown, so run `tackroom get` to find out why one failed.
- **ok:** neither. The value is not read.

A store that is both deprecated and another one's replacement counts as deprecated.

A scope set up wrong that is neither deprecated nor moved, and a config key whose scope name breaks the name rule, get the usual error line instead of a status line, and the rest are still listed. `status` exits 1 when any scope is deprecated, failed or set up wrong, and 0 otherwise. tackroom copies nothing between stores.
