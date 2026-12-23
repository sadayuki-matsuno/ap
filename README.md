<p align="center">
  <img src="assets/icon.png" width="128" height="128" alt="Ap icon">
</p>

<h1 align="center">Ap</h1>

A clipboard ledger for AI agents on macOS. Agents pipe text into `ap` instead of `pbcopy`, `ap` remembers *which* [Claude Code](https://claude.com/claude-code) session and *which* request produced each copy, and you paste them from a menu bar picker when you need them.

<p align="center">
  <img src="assets/picker-en.png" width="820" alt="The Ap picker: a search field with filter hints, clips grouped by Claude Code session on the left (a Slack reply, a SQL query, a cron snippet copied inside a subagent, a masked API key, a PR description), and on the right the selected clip's full text, the prompt that asked for it, the assistant's explanation, and the session, repository, branch and terminal it came from">
</p>

```sh
brew install --cask sadayuki-matsuno/tap/ap
```

> The prebuilt app is not notarized (no Apple Developer ID yet). See [Install](#install) and [Troubleshooting](#troubleshooting).

When an agent hands you a Slack reply, a SQL query and a PR description in one afternoon, they all land on the same clipboard and overwrite each other, and an hour later nobody remembers which session wrote which. Pipe them through `ap` instead: every copy is kept for 24 hours with its session title, repository, branch, the prompt that asked for it and the explanation right before it, and your own clipboard is left alone. Press Control-Command-P anywhere, pick one, and Enter pastes it into the app you were in.

## Features

- **History, not clipboard**: `... | ap` records the text without touching the system clipboard, so agent output never overwrites what you copied yourself. `ap -c` also writes the clipboard like `pbcopy` (UTF-8 safe, unlike `/usr/bin/pbcopy` under a non-UTF-8 locale)
- **Knows where a copy came from**: session ID, agent, cwd, git branch, `owner/name` repository and terminal (Ghostty, zellij session and pane) are captured at copy time
- **Context from the transcript**: the prompt that asked for it, the assistant text right before it and the session title are filled in from the Claude Code transcript, including copies made inside subagents
- **Menu bar picker**: a floating search panel on a global hotkey. Clips grouped by session, the full text, the prompt behind it, and Enter pastes into the app you were in without it ever losing focus
- **Search with filters**: `repo:`, `session:`, `kind:` and `pinned` combine with free text (trigram full-text search over content, label and prompt)
- **Secrets stay quiet**: known token formats (GitHub, `sk-` keys, AWS access keys, private keys, Slack) are detected; lists mask them until you reveal them, and a clipboard write for them is marked concealed for clipboard managers
- **24-hour retention**: older clips are pruned as you copy; pinned clips are kept
- **Rex support**: inside a Rex terminal, `ap --remote` sends the clip to the Mac you're connected from (via `rex open`, which needs Rex's Remote Control on that Mac), so it shows up in that Mac's picker. See [Remote clips](#remote-clips-rex)
- **A real CLI too**: `ap list` (grouped by session, `--json` for scripts and fzf), `ap paste 2`, `ap pin`, `ap delete`, `ap doctor`
- **English and Japanese UI**: follows the macOS language, or pick one in Settings
- **Local only**: one SQLite file (WAL, mode 600). Nothing leaves the machine unless you ask for it with `--remote`

## Requirements

- macOS 14 (Sonoma) or later, Apple silicon for the prebuilt app
- To build from source: Swift 6 (Xcode, or just the Command Line Tools: `xcode-select --install`)

## Install

### Homebrew

```sh
brew install --cask sadayuki-matsuno/tap/ap
```

Requires Homebrew 5.1.14 or later (run `brew update` first).

The cask installs `Ap.app` into `/Applications` and links the `ap` CLI (which lives inside the app, in `Ap.app/Contents/MacOS/ap`) onto your PATH. Open Ap once; it stays in the menu bar and can start at login (Settings).

> The prebuilt app is not notarized (no Apple Developer ID yet). The cask clears the quarantine flag from `Ap.app` after every install and upgrade, so neither the app nor the `ap` CLI needs a manual step. If Enter stops pasting after an upgrade, the app's signature changed and the permission has to be granted again (see [Troubleshooting](#troubleshooting)): always with ad-hoc signed releases, and one last time when upgrading to the first release signed with Ap's own certificate.

### From source

```sh
git clone https://github.com/sadayuki-matsuno/ap.git
cd ap
make test
make app                          # builds build/Ap.app (the app plus the ap CLI)
cp -R build/Ap.app /Applications/
open /Applications/Ap.app
ln -sf /Applications/Ap.app/Contents/MacOS/ap ~/.local/bin/ap   # the CLI on your PATH
```

`make install` installs just the CLI (`~/.local/bin/ap`, or `make install PREFIX=/usr/local`) if you don't want the app.

**Signing identity for local builds.** macOS ties the Accessibility grant (needed for Enter to paste) to the app's code signature. An ad-hoc signature changes with every build, so each rebuild would be a new app to macOS and the grant would silently stop working. `make app` therefore signs with a stable identity when it finds one: `$AP_SIGN_IDENTITY`, then a certificate named `ap-dev`, then `shepherd-dev`. Create `ap-dev` once in Keychain Access (*Certificate Assistant > Create a Certificate*, Identity Type *Self Signed Root*, Certificate Type *Code Signing*); a self-signed certificate is enough. Without one, `make app` signs ad hoc and says so.

A prebuilt zip is also attached to each [GitHub Release](https://github.com/sadayuki-matsuno/ap/releases).

## Setup for Claude Code

`ap` only records what is piped into it, so agents have to be told to use it. Add a rule to your global `~/.claude/CLAUDE.md` (and remove any rule that tells Claude to use `pbcopy`):

```md
When you hand me text to paste (a message, a command, a PR description), pipe it to `ap` instead of pbcopy (`... | ap`), and add `--label "<what it is>"` when the purpose is clear. I paste it from the Ap picker (Control-Command-P).
```

Claude Code then copies like this, and the clip shows up in the picker under that session:

```sh
cat <<'EOF' | ap --label "Slack reply"
Thanks, the root cause was a double launch of the batch.
EOF
```

Ordinary copies you make yourself are never captured. Copies made by hand from a terminal (`echo hi | ap`) are recorded too, under "No session".

## Usage

### CLI

| Command | What it does |
|---|---|
| `... \| ap` | Record stdin (the clipboard is left alone). Same as `ap copy` |
| `... \| ap -c` | Record and also write the clipboard, like pbcopy (`--clipboard`) |
| `... \| ap --label "Slack reply"` | Record with a label shown in lists and the picker |
| `... \| ap --concealed` | Mark as sensitive (masked in lists, concealed on the clipboard) |
| `... \| ap --remote` | Record here and also send the clip to the Mac whose Rex app is connected to this terminal (see [Remote clips](#remote-clips-rex)). Also `ap copy --remote` |
| `ap list` | History grouped by session, newest first (runs pending enrichment first); used clips end their line with `✓ <count>` |
| `ap list --session ID --limit 20` | One session, at most 20 clips |
| `ap list --json` | Machine-readable, including `paste_count`, `source_host` and `imported` (concealed content is blanked) |
| `ap paste 2` | Put the 2nd newest clip back on the clipboard |
| `ap pin 42` / `ap unpin 42` | Keep clip #42 past the retention period, or stop keeping it |
| `ap delete 42` | Delete clip #42 (pinned or not) |
| `ap enrich --pending` | Run enrichment now (`ap enrich 42` re-runs one clip) |
| `ap prune --older-than 24h` | Delete expired clips (pinned clips are kept) |
| `ap doctor` | DB path, enrichment counts, SQLite version, FTS5 trigram check |

### Picker

Press **Control-Command-P** (the default hotkey) anywhere. The picker floats over the current app without taking it out of the foreground, and the search field is ready for typing. Clips are grouped by session (newest first, with the session title, `repository | branch` and last copy time); the right side shows the full text, the prompt that produced it, the subagent or context snapshot, and where it came from. The clip currently on the clipboard is marked "on clipboard". A clip you have already pasted or copied from Ap shows a right-aligned count such as `✓ 3` (used rows are slightly dimmed), so you can see how far you have worked through a series of copies; clips never used show nothing. Enter, Command-Enter, a click in the menu bar menu and `ap paste` each count once.

| Key | Action |
|---|---|
| Up / Down | Move the selection |
| Tab / Shift-Tab | Jump to the next / previous session |
| Enter | Paste into the app you were in (copy only when "Enter pastes" is off or [the permission](#allow-ap-to-paste) isn't granted) |
| Command-Enter | Copy only |
| Command-P | Pin / unpin |
| Command-Delete | Delete the clip (with text in the search field, it deletes the text instead) |
| Command-O | Copy `cd <session cwd> && claude --resume <session id>` |
| Command-, | Settings |
| Esc | Close |

Concealed clips stay masked until you click **Reveal** or press and hold Control on its own (Control still held from the hotkey, or used with another key such as Control-A, doesn't count).

### Search filters

Plain text matches content, label and prompt (concealed content is never matched, so typing part of a secret doesn't reveal which clip holds it). Filters combine with text:

```text
repo:orders-api kind:code      # repository substring, content kind (code, text, url, json, markdown)
session:"api refactor" pinned  # session title substring, pinned clips only
```

### Menu bar

<p align="center">
  <img src="assets/menu.png" width="567" alt="The Ap menu: the most recent clips with their session title, label and time, then Open Picker with its hotkey, Enter pastes into the frontmost app (checked), Launch at Login, Language, Settings and Quit Ap">
</p>

The menu shows the 10 newest clips (click one to copy it), **Open Picker**, quick toggles for **Enter pastes into the frontmost app** and **Launch at Login**, **Language**, **Settings...**, and **Allow Direct Paste...** until [the permission](#allow-ap-to-paste) is granted.

### Remote clips (Rex)

Ap supports the Rex terminal app. When you work in this Mac's terminal from another Mac with Rex, the clips land in this Mac's history, not in the picker of the Mac in front of you. `ap --remote` (or `ap copy --remote`) records the clip here as usual, then sends it over:

1. It writes the clip as a `.apclip` file into a private temporary directory (`ap-remote` under the per-user temp directory, mode 700; the file is mode 600). A concealed clip's file is deleted about 3 seconds after `rex open` returns; other files older than an hour are deleted on the next send.
2. It runs `rex open <file>`, which downloads the file to the Mac whose Rex app owns this terminal pane and opens it there. The clip text travels only inside the file, never on a command line or in a URL.
3. Ap.app on that Mac imports the clip into its history, with its label, the concealed flag, the session title, the prompt behind it and where it was copied (repository, branch, terminal), plus the sending Mac's name (its computer name from System Settings), shown as **From (unverified, self-reported)** in the picker and as `from <host> (unverified)` in `ap list`. Every imported clip is shown in orange in the picker (the whole row is tinted, solid orange when selected) with an **Unverified** label. It doesn't open the picker or take the focus, and it deletes the downloaded file. Opening the same file twice imports it once.

Requirements: the terminal is a Rex terminal (`REX_BLOCK` or `REX_CLIENT` is set; `REX_CLIENT` picks the target app explicitly), `rex` is on `PATH`, **Remote Control** is on in the Rex app on the other Mac, and Ap.app is installed there. When any of these fails, the clip stays in this Mac's history, `ap` prints why on stderr and exits 1.

**Imported clips are unverified.** Ap.app imports any `.apclip` file it is asked to open, whoever sent it (a download, a mail attachment, a program in a connected Rex pane), and the sender name is whatever the file says, so it can be faked. That is why imported clips are marked **Unverified** (`ap list` prints `from <host> (unverified)`; `ap list --json` has `"imported": true` next to `source_host`). Read an imported clip before you paste it into a shell, especially one that appears when you didn't just send it.

**Turn Rex's Remote Control on only while you need it.** While it is on, any program running in a connected Rex pane can open files and URLs on that Mac, which includes importing a clip into Ap.

The transcript stays on this Mac, so the copy on the other Mac carries the session title and the latest prompt read at send time; the assistant text right before the copy (which Claude Code writes only after the command exits) isn't included.

## Settings

<p align="center">
  <img src="assets/settings.png" width="480" alt="The Ap Settings window: Picker section with the Hotkey recorder showing Control-Command-P and a Reset button, the Enter pastes toggle and Accessibility: Allowed; General section with Launch at Login and Language: System">
</p>

Open it from the menu (**Settings...**) or with Command-, in the picker.

- **Hotkey**: click the recorder and press a new combination. It must include Control or Option (Command alone is refused, except with Space or an F-key, since a global hotkey would take Command-P, Command-V and friends away from the picker and from every other app); Esc cancels, Delete goes back to the default. Keys are shown as your keyboard layout types them. If another app or macOS already owns the combination, the old hotkey stays and Settings says so. **Reset to ⌃⌘P** restores the default
- **Enter pastes into the frontmost app**: on, Enter writes the clip, re-activates the app you were in and sends Command-V. Off, Enter only copies
- **System & App Protection Override** (**Accessibility** before macOS 27): whether Ap may send Command-V. **Allow...** opens System Settings; see [Allow Ap to paste](#allow-ap-to-paste)
- **Launch at Login**: registers Ap as a login item (if macOS refuses, move Ap.app to `/Applications` and try again)
- **Language**: System, English or Japanese. The change applies after Ap relaunches (it offers to)

<p align="center">
  <img src="assets/picker-ja.png" width="820" alt="The same picker with the Japanese UI">
</p>

### Allow Ap to paste

Sending Command-V to another app needs a permission in *System Settings > Privacy & Security*. Ap asks on first launch, and notices the grant within a second, without a relaunch. Until then, Enter copies the clip and the picker shows a banner explaining how to allow it.

**macOS 27.3 or later**: the pane is called **System & App Protection Override**.

1. Click **+** and choose Ap (**Recently Requested** or **Choose App...**)
2. When asked which apps Ap may control, choose **Override System Protections** instead of picking apps
3. Confirm each item of the review

Picking individual apps gives Ap only limited access, which isn't enough for Enter to paste. If you pick none, macOS removes Ap from the list again, so it looks as if adding it did nothing. If Ap is already listed with limited access, click its (i) button and turn on **Control Your Entire Mac and All Apps**. The Accessibility pane on these versions is only for assistive apps such as screen readers; Ap doesn't belong there.

**Earlier versions**: turn on Ap in **Accessibility** (called **Device Control and Data Access** on macOS 27.0 to 27.2).

## How it works

```mermaid
sequenceDiagram
    participant Agent as Claude Code (Bash tool)
    participant CLI as ap
    participant DB as ap.db (SQLite)
    participant T as Transcript (.jsonl)
    participant App as Ap.app
    participant You
    Agent->>CLI: ... | ap --label "Slack reply"
    CLI->>DB: insert clip (pending) with session ID, cwd, branch, repo, terminal
    CLI-->>Agent: exit 0 (no background process)
    Note over Agent,T: Claude Code writes the Bash tool_use row only after the command exits
    Agent->>T: tool_use row for that Bash call
    App->>T: every 5 s while clips are pending (and when the picker opens)
    App->>DB: snapshot prompt, preceding text, session title, subagent (done)
    You->>App: Control-Command-P, pick, Enter
    App->>You: clipboard write + Command-V into the app you were in
```

1. `ap` reads stdin and records the clip in `~/Library/Application Support/ap/ap.db` with what the environment tells it: `CLAUDE_CODE_SESSION_ID`, `AI_AGENT` / `CLAUDECODE`, the cwd, the git branch and origin, `TERM_PROGRAM`, `ZELLIJ_SESSION_NAME` / `ZELLIJ_PANE_ID`. Then it prunes expired clips and exits. Only with `--clipboard` does it write the pasteboard.
2. **Why enrichment is deferred:** Claude Code writes a Bash call's `tool_use` row to the transcript only after the command finishes, so at copy time the running `tool_use` isn't in the transcript yet and `ap` cannot see its own call, however long it waits. Waiting in a detached child doesn't work either (it holds the Bash tool's pipe open, and Claude Code kills it). So new clips are stored as `pending`, and Ap.app (or `ap list` / `ap enrich`) reads `~/.claude/projects/*/<session_id>.jsonl` later, including the session's `subagents/agent-*.jsonl`.
3. Enrichment finds the Bash call that piped into `ap` (by command position, timing and the clip's first line) and snapshots the prompt behind it, the assistant text right before it and the session title into the database. Transcripts get cleaned up eventually; the snapshots don't.
4. The picker, the menu and `ap paste` write one pasteboard item: the text, a `dev.ap.clip-id` type with the clip's UUID (that's how the picker knows which clip is "on clipboard"), and `org.nspasteboard.ConcealedType` for sensitive clips.

See [docs/design.md](docs/design.md) for the matching rules, the data model and the design decisions.

## Data and privacy

- Everything lives in one SQLite file, `~/Library/Application Support/ap/ap.db` (WAL, file mode 600), with an FTS5 trigram index over content, label and prompt. Override the location with `AP_DB_PATH`
- Clips older than 24 hours are deleted as you copy (and hourly by Ap.app); pinned clips are kept until you unpin or delete them
- Known token formats (`ghp_` / `github_pat_`, `sk-`, `AKIA...`, `-----BEGIN ... PRIVATE KEY-----`, `xox[baprs]-`) and anything recorded with `--concealed` are concealed: masked in lists and the picker, excluded from content search, blanked in `ap list --json`, and marked concealed on the clipboard so clipboard managers skip them
- Ap reads Claude Code's transcripts under `~/.claude/projects` (override with `AP_CLAUDE_PROJECTS_DIR`) and nothing else. It makes no network requests; nothing leaves the machine, except a clip you send with `ap --remote`, which goes to the other Mac through Rex as a `.apclip` file (deleted there after import, and here after a few seconds for a concealed clip or after an hour otherwise). In the other direction, Ap.app imports any `.apclip` file it is asked to open and shows the clip as **Unverified**, because the sender name in the file is self-reported
- `brew uninstall --zap --cask ap` removes the database and the preferences

## Troubleshooting

- **`brew install` or `brew upgrade` fails with "undefined method `postflight_steps`" or another cask load error.** Your Homebrew is older than 5.1.14, the first version that understands the cask's `postflight_steps` stanza. Run `brew update` (or unset `HOMEBREW_NO_AUTO_UPDATE`) and try again
- **`ap` prints "Killed: 9" (exit 137), or macOS blocks the app.** The quarantine flag is still on `Ap.app`; a binary that isn't notarized and carries it is killed when run through the `ap` symlink. The cask clears it on install, but if it is back (for example after a manual download), run `xattr -dr com.apple.quarantine /Applications/Ap.app`. You can also click **Open Anyway** in *System Settings > Privacy & Security*
- **I add Ap in System Settings and it disappears, or it is listed but Enter still only copies (macOS 27.3 or later).** Ap was added without **Override System Protections**. Follow [Allow Ap to paste](#allow-ap-to-paste)
- **Ap is allowed, but Enter only copies after an upgrade.** The grant belongs to the code signature it was given to. An ad-hoc signed build has a new signature every time, so the old "Ap" entry no longer matches: remove it from the pane and [add Ap again](#allow-ap-to-paste). If the entry can't be removed, `tccutil reset Accessibility com.sadayuki-matsuno.ap` clears it. The first release signed with Ap's own certificate needs this once more; upgrades between certificate-signed releases keep the grant (`codesign -d -r- /Applications/Ap.app` names a `certificate` instead of a `cdhash` for those). If Ap is allowed and Ap still can't paste, the picker's banner offers **Relaunch Ap**. For your own builds, a stable signing identity (`ap-dev`, see [From source](#from-source)) makes the grant survive rebuilds
- **The hotkey does nothing.** Another app or macOS owns the combination. Recording it in Settings says "This shortcut is used by another app or macOS" and keeps the old one. If your saved hotkey gets taken while Ap isn't running, Ap falls back to ⌃⌘P at the next launch when that is free, and Settings says which shortcut couldn't be registered; when neither works, the menu shows **Open Picker (shortcut unavailable)** and Settings asks you to record a different shortcut. The menu's **Open Picker** item otherwise shows the hotkey in effect
- **A clip shows "pending".** Enrichment waits for Claude Code to write the Bash call to the transcript, which happens when the command exits. It is retried every 5 seconds while Ap.app runs (or on `ap list` / `ap enrich --pending`). After 10 minutes without a match the clip becomes "failed" and keeps the session's latest prompt
- **A copy made by a subagent.** It is listed under the parent session, marked "subagent", with the subagent's description and task as its context
- **A clip has no session.** `ap` was run outside Claude Code (no `CLAUDE_CODE_SESSION_ID`), so it is grouped under "No session"
- **`ap --remote` says "not sent to the remote Mac".** The clip is still in this Mac's history. "not a Rex terminal": run it in a Rex terminal pane (or set `REX_CLIENT`). "rex was not found on PATH": the Rex CLI isn't installed or isn't on `PATH`. "rex open failed": turn on **Remote Control** in the Rex app you are connected from, and check that `rex open -v <some file>` reaches it
- **A `.apclip` file opens in another app, or nothing happens.** Ap.app must be installed on the receiving Mac and registered as the owner of `.apclip` files. Open Ap.app once from `/Applications`; if Finder still doesn't know the type, run `/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Ap.app`
- **`ap doctor`** prints the database path, enrichment counts, the SQLite version and whether FTS5 trigram works

## Development

```sh
make test     # swift test (adds the Testing.framework paths automatically when only the Command Line Tools are installed)
make build    # swift build -c release
make app      # build/Ap.app, signed with $AP_SIGN_IDENTITY / ap-dev / shepherd-dev when available, else ad hoc
AP_SIGN_IDENTITY=- make app   # force ad hoc, as CI does
scripts/make-icons.sh         # regenerate assets/icon.png, AppIcon.icns and the menu bar mark from the SVGs (needs rsvg-convert)
```

The code is a Swift package: `ApCore` (database, capture, transcript parsing, enrichment, search; no AppKit), `ApClipboard` (the pasteboard write shared by the CLI and the app), `ap` (the CLI) and `ApApp` (the menu bar app, bundled with the CLI by `scripts/build-app.sh`).

**Demo database.** `scripts/seed-demo.sh <db>` creates a database with sample clips from three sessions (the clipboard is not touched). Ap.app honors the same environment variables as the CLI, so a throwaway demo never touches your history:

```sh
make app
scripts/seed-demo.sh /tmp/ap-demo.db
open -n build/Ap.app --env AP_DB_PATH=/tmp/ap-demo.db --env AP_CLAUDE_PROJECTS_DIR=/tmp/ap-empty
```

**Debug launch variables** (the hotkey and the status item can't be clicked from a script, so these exist for screenshots):

| Variable | Effect |
|---|---|
| `AP_DB_PATH` | Database location (default `~/Library/Application Support/ap/ap.db`) |
| `AP_CLAUDE_PROJECTS_DIR` | Transcript root (default `~/.claude/projects`) |
| `AP_OPEN_PICKER_ON_LAUNCH=1` | Open the picker right after launch |
| `AP_OPEN_SETTINGS_ON_LAUNCH=1` | Open the Settings window right after launch |
| `AP_OPEN_MENU_ON_LAUNCH=1` | Open the menu bar menu right after launch |

Add `--args -AppleLanguages '(ja)'` to the `open` command to try the Japanese UI.

**Releasing.** Push a `vX.Y.Z` tag. The release workflow runs the tests, stamps the version, builds and signs `Ap.app`, publishes `Ap-X.Y.Z.zip` with its checksum, and bumps `Casks/ap.rb` in [sadayuki-matsuno/homebrew-tap](https://github.com/sadayuki-matsuno/homebrew-tap) (the first release creates it from `packaging/ap.rb`; this needs the `HOMEBREW_TAP_TOKEN` secret, without it the tap step is skipped). A tag with a hyphen (`v1.0.0-rc1`) becomes a pre-release and leaves the tap alone.

**Release signing certificate.** Releases are signed with one self-signed certificate, so that the permission users grant to Ap survives upgrades. The workflow reads it from two secrets, `AP_SIGNING_CERTIFICATE_P12` (base64) and `AP_SIGNING_CERTIFICATE_PASSWORD`; without them it warns and signs ad hoc. Create it once:

```sh
scripts/make-signing-certificate.sh ~/ap-signing   # valid for 20 years; prints the two `gh secret set` commands
```

The output directory must be new and outside any git work tree. Back up both files. Losing or replacing the certificate changes the app's identity to macOS, and every user has to grant the permission again. It is not an Apple Developer ID: the app still isn't notarized, and the cask still clears the quarantine flag.

## License

[MIT](LICENSE)
