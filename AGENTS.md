# rex-ssh-picker

A [Rex](https://www.superlogical.com/rex) plugin: pick a host from the SSH
config and connect to it with plain `ssh` in a new tab.

## Scope

One small Lua module that lists hosts and starts `ssh`. It never stores, fills in
or sees credentials. Out of scope: editing hosts, tags, groups, custom panels,
compiled helpers.

## Limits

- Never connect to a real machine, including as a test. Use a stand-in script, or
  `ssh -G -F FILE` with an invented config. That doesn't connect, but it does run any
  `Match exec` commands in the config, and without `-F` it reads the real one.
- Never edit `~/.ssh/config`, and never touch SSH keys or passphrases.
- Nothing personal in code, tests, docs, screenshots or commit messages: no real
  hostnames, addresses, usernames or home paths. Invent hosts, and use
  `192.0.2.0/24` and `example.com`.
- Don't push, tag, release or publish unless the maintainer asks.

## Testing

    luajit tests/run.lua

Run from the repository root. The tests need only `luajit`. Rex runs Lua 5.1, and the
tests stub the `rex` global. The stub only proves what the plugin asks for, so check
changes to tabs in a real Rex session too.

## Code

- The reasons behind the design are in comments beside the code, not in this file.
  Keep them there and up to date.
- `rex.client.perform` is in the Rex docs but missing from 1.0.1. Use
  `rex.call("client.perform", …)`.

## Commits

Small Conventional Commits that each pass the tests. Put a code change and its
tests in the same commit.
