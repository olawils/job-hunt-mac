# Job Hunt for Mac

A native macOS app (SwiftUI, macOS 14+) that runs and tracks a daily job-application routine from one window.

![Jobs screen with demo data](docs/screenshot.png)

*Demo data only.*

## What it does

- **Today**: run state (idle, running, done, failed), today's counts, and a Run now button.
- **Jobs**: the application tracker (`applications.csv`) grouped by status, with "Needs you" first. Search and a date filter sit in the toolbar. A side inspector shows a job's location, the reason for its status and its notes, with buttons to open the job, open the tailored resume, reveal it in Finder or copy the apply link. Jobs that haven't been sent can be cancelled. Cancelled URLs go to `cancelled.txt`, and the CSV is never edited.
- **Agent**: an embedded terminal (SwiftTerm) that hosts the interactive session. If the session was started in Terminal instead, this screen shows it live and read-only, and can move it into the app when you ask.
- **Reports**: the daily Markdown reports.
- **Settings**: edit `config.json` and `answers.json`, with validation and atomic writes.
- A menu bar status item, and a notification when a run finishes.

All data lives in `~/Documents/Job Hunt/`. The app only reads and writes files there.

## Build

Requirements: Xcode 15+, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
echo "DEVELOPMENT_TEAM=YOURTEAMID" > Local.env   # your Apple team ID, git-ignored
./build.sh                                        # builds, signs, installs to /Applications
```

To try it with sample data, run the built binary with `--data-dir /path/to/folder`.

## License

MIT
