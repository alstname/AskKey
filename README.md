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
- **Work in apps over several steps**: click, look at the result, click the next
  thing, and so on (e.g. *"open File, choose Export, and pick PDF"*). After each
  step AskKey takes a new screenshot and asks Claude what to do next.
- **Use the mouse**: click, double- and triple-click, right-click, Ctrl/Shift+click,
  drag, scroll and hover.
- **Use the keyboard**: shortcuts (Ctrl+S), sequences (Ctrl+C, Tab, Ctrl+V), held
  keys (Alt held while pressing Tab twice), and typing.
- **Answer questions** about what's on your screen.
- **Pick its own model**: quick jobs run on Claude Haiku; when a step needs more
  care (finding small things on screen, multi-step work), Claude switches itself to
  Sonnet, and back again, within the same task.

You approve the first step before anything happens. After that a multi-step task
runs on its own. A small status box at the top right shows what it's doing until it
finishes, then shows a short finish message. Claude never sees the box in its
screenshots, and clicks go straight through it. **Esc stops a task at any time**. Claude asks you again before anything hard to undo (sending, deleting,
submitting, buying).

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
5. For multi-step tasks, keep your hands off the mouse and keyboard while it works.
   **Esc** stops it.

AskKey starts when you log in. The **AskKey** icon on your desktop starts it if it
isn't running; if it is, it just tells you so.

The green "H" icon by the clock is AskKey. Click it to ask; right-click it to
open the log, open its folder (where `settings.ini` is), restart or exit.

## Settings

Edit `settings.ini` in `%LOCALAPPDATA%\Programs\AskKey`, then right-click the tray
icon > **Restart**.

| Setting | Default | What it does |
|---|---|---|
| `Model` | `haiku` | Model each task starts with: `haiku` is fastest; `sonnet` or `opus` are smarter but slower |
| `MaxModel` | `sonnet` | Most capable model Claude may switch to by itself. `opus` is allowed but uses up your plan's limits much faster |
| `MaxSteps` | `20` | Longest task, in steps |
| `StepDelayMs` | `700` | Pause after each step before the next screenshot, so the screen can settle |
| `ConfirmEachStep` | `0` | `1` = approve every step, not just the first |
| `TimeoutSeconds` | `120` | How long to wait for an answer |
| `SecondHotkey` | `^!Space` | Extra hotkey (AutoHotkey notation), empty for none |
| `MaxScreenshotEdge` | `1568` | Screenshot size limit in pixels |
| `ClaudePath` | `%USERPROFILE%\.local\bin\claude.exe` | Where Claude Code is |
| `UseApiKey` | `0` | `1` = use your `ANTHROPIC_API_KEY` instead of your subscription |

## Privacy

When you press Enter, AskKey sends your request, the text you selected and a
screenshot of the screen you're on to Anthropic through Claude Code, under your
account. During a multi-step task it sends a new screenshot after each step. Nothing is sent when you just press the key and cancel. Claude Code runs
with all of its own tools switched off, so it can't read files or run commands. It
can only answer, and AskKey applies the answer after you approve it.

Your use is subject to Anthropic's terms for your account.

## How it works

- `AskKey.ahk` (AutoHotkey v2) catches the key, copies your selection, shows the
  windows and applies the result with ordinary keyboard and mouse input.
- `bridge.ps1` runs hidden in the background. It takes the screenshots and keeps one
  Claude Code process (`claude -p --input-format stream-json`) started and waiting,
  so answers come back quickly. A multi-step task is one conversation; Claude can
  switch the model between steps, and that conversation keeps everything so far. Each
  new task gets a fresh process, so tasks never see each other.
- Memory use is about 250 MB while running, most of it the waiting Claude Code process.

## Troubleshooting

- **"Claude Code isn't signed in"**: Start menu > *AskKey - Sign in to Claude Code*.
- **Nothing happens on the Copilot key**: try Ctrl+Alt+Space. Make sure the green
  "H" icon is by the clock; if not, double-click **AskKey** on the desktop (or start
  it from the Start menu).
- **Log**: right-click the tray icon > *Open log*
  (`%LOCALAPPDATA%\AskKey\bridge.log`).

## Uninstall

Start menu > **AskKey - Uninstall**. Claude Code stays installed.

## License

[MIT](LICENSE)
