# AskKey

**Press a key, tell Claude what you want, and it does it in the window you're using.**

AskKey turns the Copilot key on Windows laptops (or Ctrl+Alt+Space) into a quick
assistant that works directly in any app. Select some text, press the key, type
something like *"replace all these IPs with 10.0.0.5"*, check the preview, press
Enter, and the text is replaced in place.

It runs on [Claude Code](https://claude.com/claude-code), Anthropic's official
command-line tool, signed in to **your own Claude account**, so it uses your
Claude subscription rather than a separate pay-per-use API key.

> AskKey is an independent project. It is not made by, affiliated with or
> endorsed by Anthropic or Microsoft. "Claude" is a trademark of Anthropic, and
> "Copilot" is a trademark of Microsoft.

## What it can do

- **Edit selected text**: rewrite, reformat, find and replace, convert, fix,
  translate, sort, turn a list into a table, and so on.
- **Type text** at the cursor.
- **Press keys** (e.g. Ctrl+S) and **click** things it can see on screen.
- **Answer questions** about what's on your screen.

Nothing happens until you've seen a preview and pressed Enter.

## Requirements

- Windows 10 or 11, 64-bit
- A Claude Pro or Max subscription (or an Anthropic API key, see Settings)
- Claude Code; the installer can install it for you

## Install

1. On this page, click **Code > Download ZIP**, then extract the ZIP.
2. Double-click **Install.cmd**.
   If Windows shows "Windows protected your PC", click **More info > Run anyway**.
3. Follow the prompts. The installer:
   - installs AskKey just for you (no admin needed) in `%LOCALAPPDATA%\Programs\AskKey`,
   - downloads AutoHotkey v2 (portable) from autohotkey.com,
   - offers to install Claude Code with Anthropic's official installer,
   - starts AskKey and makes it start when you log in,
   - helps you sign in to your Claude account.

You can delete the downloaded folder afterwards.

## Use

1. Optionally select the text you want to work on.
2. Press the **Copilot key** (or **Ctrl+Alt+Space**).
3. Type what you want and press **Enter**.
4. Check the preview: **Enter** applies it, **Esc** cancels, **Copy text** just
   copies the result.

The green "H" icon by the clock is AskKey. Click it to ask; right-click it to
open the log, open its folder (where `settings.ini` is), restart or exit.

## Settings

Edit `settings.ini` in `%LOCALAPPDATA%\Programs\AskKey`, then right-click the tray
icon > **Restart**.

| Setting | Default | What it does |
|---|---|---|
| `Model` | `haiku` | `haiku` is fastest; `sonnet` or `opus` are smarter but slower |
| `TimeoutSeconds` | `120` | How long to wait for an answer |
| `SecondHotkey` | `^!Space` | Extra hotkey (AutoHotkey notation), empty for none |
| `MaxScreenshotEdge` | `1568` | Screenshot size limit in pixels |
| `ClaudePath` | `%USERPROFILE%\.local\bin\claude.exe` | Where Claude Code is |
| `UseApiKey` | `0` | `1` = use your `ANTHROPIC_API_KEY` instead of your subscription |

## Privacy

When you press Enter, AskKey sends your request, the text you selected and a
screenshot of the screen you're on to Anthropic through Claude Code, under your
account. Nothing is sent when you just press the key and cancel. Claude Code runs
with all of its own tools switched off, so it can't read files or run commands. It
can only answer, and AskKey applies the answer after you approve it.

Your use is subject to Anthropic's terms for your account.

## How it works

- `AskKey.ahk` (AutoHotkey v2) catches the key, copies your selection, shows the
  windows and applies the result with ordinary keyboard and mouse input.
- `bridge.ps1` runs hidden in the background. It takes the screenshot and keeps one
  Claude Code process (`claude -p --input-format stream-json`) started and waiting,
  so answers come back quickly. Each request gets a fresh process, so requests never
  see each other.
- Memory use is about 250 MB while running, most of it the waiting Claude Code process.

## Troubleshooting

- **"Claude Code isn't signed in"**: Start menu > *AskKey - Sign in to Claude Code*.
- **Nothing happens on the Copilot key**: try Ctrl+Alt+Space. Make sure the green
  "H" icon is by the clock; if not, start *AskKey* from the Start menu.
- **Log**: right-click the tray icon > *Open log*
  (`%LOCALAPPDATA%\AskKey\bridge.log`).

## Uninstall

Start menu > **AskKey - Uninstall**. Claude Code stays installed.

## License

[MIT](LICENSE)
