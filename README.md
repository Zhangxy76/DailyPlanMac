# DailyPlan · 每日计划

Turn a list into a daily study plan. Pin it to your Mac desktop, tick off today’s work, and decide what to do when life gets in the way.

**macOS 14+** · Apple Silicon & Intel · Chinese UI · Local storage · No account required

[Install](#install) · [Try a plan](#try-a-plan) · [Window sizes](#window-sizes) · [Backups](#backups) · [MCP](#mcp)

## Install

**Have the ZIP?** Unzip it, drag `DailyPlan.app` into Applications, and open it. Use **打开书架** for the main window and the menu bar checkmark for the desktop list.

**Building from source?** [Follow the Xcode steps below](#build-from-source).

## Try a plan

Each study plan is a *book* on your shelf. Click **＋** beside **我的书架**, name your book *Street Photography*, and paste these three lines. Each line becomes one day.

```text
Photograph the same street at sunrise and sunset.
Pick two shots that tell a story.
Write a caption for each photo.
```

Click **生成计划**, check the dates and any yellow highlights, then click **放进书架**. You can also import `.md` and `.txt` files.

The desktop widget shows today’s tasks across all your books. Click a task title for details, tick the box to finish, or right-click the header and choose **添加任务** for a one-off or repeating task.

### 🌧️ What if it rains on Day 1?

Yesterday you missed the photoshoot. Today you planned to edit. You have two options.

| Choice | Today | Tomorrow |
| --- | --- | --- |
| Postpone · **顺延** | Take the photos | Edit them |
| Add to today · **加到今天** | Take and edit the photos | Write the captions |

Turn on **设置 → 更多 → 自动顺延** to postpone missed work automatically. This checks existing books immediately and sets the default for new ones. You can adjust each book under **⋯**.

**Changed your mind?** Click the little colored dot beside the shifted lesson in **Just do it！** or the book’s daily view. Choose **加到今天** to restore the schedule and catch up, or **保留顺延** to keep the new dates. The dot gets a random color once per shift and keeps it through restarts. It appears only on the day of the shift, beside the lesson.

## Bookshelf and desktop

Use **打开书架** in the menu bar to manage books, read today's lesson, review the schedule, edit book notes or open the wrong-answer notebook. Drag the header to move the desktop list. Right-click it to open the shelf, add a task, or choose **自定义标题…**. Clear the title and save to restore **Just do it！**. Closing the shelf leaves the desktop list available. Left-click the menu bar checkmark to show or hide the list.

- In **Just do it！**, each color stripe matches a book in the sidebar. Hover for the book name or enable **始终显示书名** in the header’s context menu.
- Click a star to prioritize a task within its book. **只看重点** filters the list. Click a title to view details or add steps. Steps are independent of the main checkbox. Only the scheduled lesson and LeetCode work determine check-in.
- Small shows the next task per book. Click **+N** for more. Medium shows compact rows. Large adds check-in details, stars and notes along the bottom.
- **新建普通便签** and **便签管理** are available from the menu bar. Today keeps its own daily rollover.

## Window sizes

Open **组件大小** from the desktop list’s **…** menu or a note’s pin menu. Each window remembers its size. Drag an edge or corner to fine-tune it.

| Small | Medium | Large |
| :---: | :---: | :---: |
| 164 × 164 pt | 344 × 164 pt | 344 × 344 pt |

Choose desktop (**桌面**), always on top (**置顶**), or normal (**普通**) placement. Turn on **半透明** for a glass background that follows your Mac’s appearance. Collapse a window to a bar or circle when you need space.

## Daily habits

- **Today** starts fresh each morning. Choose which unchecked items to bring along. Keep long-term notes in separate windows with **新建普通便签**. Click the title to rename a note or change its color.
- Right-click the menu bar checkmark and choose **便签管理** to search titles and text, open closed notes or collapse windows. Closing a note keeps its content. Use **删除** to delete a regular note. You can undo the most recent deletion until you quit.
- **Streaks** count on-time check-ins. Catch-up work counts toward your total. An eligible rest day protects your streak.
- **Reviews** come back after 7 and 14 days. Flag a tricky LeetCode problem to retry in 3 days.
- **Focus timer** runs independently of your tasks. Pick a preset or set 1–600 minutes.

## Backups

Quit DailyPlan and copy `~/Library/Application Support/DailyPlan/`. To restore, put your backup back in that location while the app is closed. Keep `api.json` private. It contains the local access token.

<details>
<summary>Which files hold my data?</summary>

| File | Contents |
| --- | --- |
| `plans.json` | Schedules, book notes, and original imports |
| `progress.json` | Check-ins, task history, reviews, and automatic shifts |
| `dailynotes.json` | Today and pending carry-over choices |
| `regularnote.json` | All persistent notes, titles and colors. Back up this file before returning to an older version that only supports one note. |

</details>

## Build from source

Use Xcode with the macOS 26 SDK or later. Open `DailyPlan.xcodeproj` and press **⌘R** to run, or build a universal Release with the same command as [GitHub Actions](.github/workflows/build.yml).

```bash
git clone https://github.com/Zhangxy76/DailyPlanMac.git
cd DailyPlanMac
xcodebuild -project DailyPlan.xcodeproj -scheme DailyPlan -configuration Release \
  -derivedDataPath build ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build
```

The app is at `build/Build/Products/Release/DailyPlan.app`. CI uses `macos-26-intel` and verifies both architectures.

For Debug testing, use `-dataDir` with a fresh temporary directory and `-debugToday 2026-12-24` to simulate a date.

## MCP

<details>
<summary>Connect an AI assistant and see all nine tools</summary>

Check **设置 → 更多 → MCP**. Clients can read plans and update progress through a local service on `127.0.0.1`. Turn the switch off to block requests.

For Claude Code, run this command after installing DailyPlan in Applications.

```bash
claude mcp add dailyplan -- /Applications/DailyPlan.app/Contents/MacOS/DailyPlan --mcp
```

For JSON-based clients, use this configuration.

```json
{
  "mcpServers": {
    "dailyplan": {
      "command": "/Applications/DailyPlan.app/Contents/MacOS/DailyPlan",
      "args": ["--mcp"]
    }
  }
}
```

| Task | Tools |
| --- | --- |
| Read plans | `list_books`, `get_today`, `get_day` |
| Update progress | `set_check`, `add_task`, `set_most_important` |
| Manage books | `set_book_note`, `import_book` |
| Control the timer | `timer` |

</details>
