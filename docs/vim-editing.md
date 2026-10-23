# Vim editing

Click **VIM** immediately to the left of the pin button in a sticky's toolbar.
The highlighted button means Vim is enabled for that sticky. Each sticky saves
this setting independently; existing notes start with Vim disabled.

Enabling Vim enters Normal mode and displays Markdown source. The bottom status
panel displays NORMAL, INSERT or VISUAL and provides Vim command/search prompts.
Disabling Vim restores the source/live-preview mode used before enabling it.
Cmd+E is inactive while Vim is enabled so hidden Markdown syntax does not interfere
with cursor movements. The document remains automatically saved as it is edited.

Common commands:

| Key | Action |
| --- | --- |
| `i` / `a` | Enter Insert mode before/after the cursor |
| `Esc` | Return to Normal mode |
| `h` `j` `k` `l` | Move left/down/up/right |
| `w` `b` | Move by word |
| `0` / `$` | Move to line start/end |
| `gg` / `G` | Move to document start/end |
| `v` / `V` | Visual character/line selection |
| `dd` | Delete a line |
| `yy` / `p` | Copy a line into a Vim register / paste it |
| `u` / `Ctrl+r` | Undo / redo |
| `/` | Search |

Vim registers and the macOS clipboard are separate. Cmd+C/X/V continue to use the
macOS clipboard; `y` and `p` use Vim registers. This is an editor Vim emulation,
not a Vim process: shell commands, vimrc files and Vim plugins are not supported.

The integration uses `@replit/codemirror-vim`, configured per editor using a
CodeMirror compartment. The `vimEnabled` field is stored in `db.json`, never in
the Markdown body. Missing fields decode as `false` for backward compatibility.
