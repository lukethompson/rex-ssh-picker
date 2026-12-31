# rex-ssh-picker

**Your SSH hosts, one shortcut away.**

![Connecting to two hosts from a project, then logging out and landing back in it](assets/demo.gif)

> **Can you install Rex on the remote machine?** Rex's built-in
> [remote hosts](https://www.superlogical.com/rex/docs/linux/remote-access) may suit you
> better. This is for hosts where you can't or don't want to install Rex.

A small [Rex](https://www.superlogical.com/rex) plugin that turns the SSH config you
already have into a searchable list. If you have this:

```
Host web
  HostName web.example.com
  User deploy
```

then `web` will show in the picker, and choosing it runs `ssh web` in a new tab.

- **Always in sync.** Hosts are read from `~/.ssh/config`, and any files it includes,
  each time you open the picker.
- **Out of your projects' way.** SSH tabs share a session of their own. Log out of the
  last one and you're back where you were.
- **No duplicate tabs by accident.** Already connected, even from another project? It
  offers to take you back to that tab.
- **Just `ssh`.** The plugin never sees your passwords or changes your SSH config.

## Install

```sh
git clone https://github.com/lukethompson/rex-ssh-picker.git ~/.local/share/rex/rex-ssh-picker
mkdir -p ~/.config/rex
ln -s ~/.local/share/rex/rex-ssh-picker/lua/rex-ssh-picker ~/.config/rex/rex-ssh-picker
```

Add this to `~/.config/rex/init.lua`, with any shortcut you like:

```lua
require("rex-ssh-picker").setup({ key = "shift+cmd+h" })
```

Run `rex config reload`, then press your shortcut. You can also find **SSH to Host…**
in the command palette.

To update, run `git pull` in the clone and reload. To uninstall, remove that line, the
link and the clone.

<details>
<summary>Using <a href="https://github.com/rawnly/amber">amber</a>?</summary>

Add this to your `plugins`, then run `rex config reload` and `amber install`:

```lua
{ "lukethompson/rex-ssh-picker", opts = { key = "shift+cmd+h" } }
```

</details>

## Options

| Option | Default | |
| --- | --- | --- |
| `key` | none | The shortcut that opens the picker. |
| `config` | `~/.ssh/config` | Use a different SSH config. |

## Something not right?

**A host is missing.** It needs a `HostName` and a name with a letter in it, so bare IP
addresses are left out. So are wildcards, `Match` blocks and anything with `User git`.
If a `Host` line has several names, look for the first.

**The new tab opens, but Rex doesn't switch to it.** Turn on Remote Control in Rex, under
Settings > General > Client Info.

**It says it only works in a session on this machine.** You're in a session on another
Rex server, where your SSH config doesn't apply. Switch to a local one.

Anything else, please open an issue.

## Licence

[MIT](LICENSE)
