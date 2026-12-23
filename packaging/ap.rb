cask "ap" do
  version "0.1.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/sadayuki-matsuno/ap/releases/download/v#{version}/Ap-#{version}.zip"
  name "Ap"
  desc "Clipboard ledger for AI agents with a menu bar picker"
  homepage "https://github.com/sadayuki-matsuno/ap"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "Ap.app"
  binary "#{appdir}/Ap.app/Contents/MacOS/ap"

  # The app is not notarized, and macOS SIGKILLs such a binary when it still carries the quarantine flag and
  # is run through the `binary` symlink ("Killed: 9"), so clear the flag right after install/upgrade.
  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}/Ap.app"]
  end

  zap trash: [
    "~/Library/Application Support/ap",
    "~/Library/Preferences/com.sadayuki-matsuno.ap.plist",
  ]

  caveats <<~EOS
    Ap is not notarized (no Apple Developer ID yet). The install clears the
    quarantine flag from Ap.app automatically, so `ap` and the app start
    without Gatekeeper prompts. If `ap` is ever "Killed: 9", run:

      xattr -dr com.apple.quarantine /Applications/Ap.app

    Enter in the picker pastes into the app you were in. That needs a
    permission in System Settings > Privacy & Security; until then, Enter
    copies only.

      macOS 27.3 or later: in System & App Protection Override, click +,
      choose Ap, then choose Override System Protections and confirm each
      item. Choosing individual apps is not enough, and if you choose none,
      macOS removes Ap from the list again.

      Earlier versions: turn on Ap in Accessibility (Device Control and Data
      Access on macOS 27.0 to 27.2).

    If Enter only copies after an upgrade, the app's signature has changed:
    remove the old "Ap" entry there and add Ap again.

    To have Claude Code record its copies, add this line to ~/.claude/CLAUDE.md
    (and remove any rule that tells it to use pbcopy):

      When you hand me text to paste (a message, a command, a PR description), pipe it to `ap` instead of pbcopy (`... | ap`), and add `--label "<what it is>"` when the purpose is clear. I paste it from the Ap picker (Control-Command-P).
  EOS
end
