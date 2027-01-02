# Assistant, change journal and the Activity feed

The left panel is where a person talks to Pentad and sees what was done from it. Three parts work together:

- the **change journal** records every settings save, from any place, so it can be rolled back;
- the **assistant** answers in the panel and may only act through a fixed list of typed actions;
- the **Activity feed** shows tool jobs, settings changes and chats as one journal.

The assistant is optional. Settings → Widgets → Left panel → **Chat with Pentad** (`interface.assistantChat`, on by default) turns it off: then nothing typed in the panel goes to a model, the panel opens on the tool catalog, and the feed lists only tool jobs. The panel uses one model registry for local and cloud providers (see [models](models.md)). After adding a provider, choose one of its listed models for Chat or leave the active model unchanged. Inside a conversation, the model picker and adjacent response menu override the default for that thread, without editing the model registry. The response menu limits how many recent messages Pentad sends (4, 12, or up to the existing 24-message/48 Ki-character budget); it does not change the provider model’s token window. Ollama models advertising thinking can separately toggle it. Arrow keys move between rows, Enter applies without closing, and Left or Escape return one level at a time.

The assistant searches the installed sidebar catalog rather than inventing tools. The **Tools** button opens favorites and the catalog independently of Chat. The **+** in a first message or reply only attaches files or web links; both are removable before sending.

- **Files:** use the native picker or drop local files onto a thread. Open the attachment chip to remove one file or clear the set. The provider receives only the count, not the names, paths, or bytes. The local files are read only if you later confirm a supported built-in tool action. Results appear in Activity.
- **Links:** attach up to four public HTTP(S) links using site names. Nothing is downloaded or uploaded when you attach them. When you send, Pentad includes the links as text in the message to your selected model; it does not fetch the page or pass it as a file. Links are treated as outside text, so any resulting changes require confirmation.

A confirmation card can open any catalog tool. Network tools, plugins' own actions, password prompts and dynamic options stay in their own views.

The globe marks tools that use the network, not whether they can connect now. On narrow panels the
Threads label becomes an icon without losing its counters. The model picker shows a chip and disclosure arrow; it adds the exact name only when it fits.
Hover or focus the compact control for its name, or open the picker to read the full wrapping model IDs. Send stays in the field.

Activity keeps the fact and time visible next to row actions; on narrow rows a long fact and its time
can move to the second line.

## Change journal

`services/ChangeJournal.qml` (`services.changeJournal`) keeps the `changes` state document; the rules are in `logic/change-journal.mjs`.

- Every save of the `theme`, `layout`, `interface`, `spotlight`, `screenshots`, `wallpaper`, `displays`, `input`, `calendars` and `hotkeys` documents becomes one entry with the old and new value of each top-level key that changed, and its source (`settings`, `assistant`, `undo`, `other`). `models`, `session`, plugin state and state documents are not recorded.
- Saves of the same keys by the same source within 3 s are one entry, so a slider drag is one change.
- Limits: 300 entries and 512 KB; a single value over 64 KB stays listed but cannot be rolled back.
- Undo rolls entries back newest first. A key that someone changed again since the entry is a conflict and keeps its newer value; the entry's other keys still go back.
- A risky change can be held (`hold`): it rolls back by itself after 15 s unless the person keeps it. Display changes use this.

## Assistant

`services/Assistant.qml` (`services.assistant`) is the broker; the pure rules are in `logic/assistant-tools.mjs`, `assistant-conversation.mjs`, `assistant-threads.mjs` and `assistant-cases.mjs`.

The model never touches the system. It answers with a JSON envelope that names actions from the registry in `assistant-tools.mjs`, and every action has a tier:

| Tier | Meaning | Actions |
| --- | --- | --- |
| `read` | runs at once, changes nothing | `settings.search`, `settings.open`, `system.status`, `processes.top`, `case.open` |
| `change` | runs at once through the config store, is journaled and can be undone | `settings.set` |
| `confirm` | waits for a click on a card the shell builds from the action, never from the model's words | `process.stop`, `session.reboot` |

- Settings discovery matches English and the active interface catalog (labels, options and search keywords). A lazy per-broker metadata index is replaced on catalog changes and reads current values only when queried. The model still receives the original setting keys, English labels and typed values; custom translations do not become model instructions.
- Anything outside the registry (a shell, files, the network, keys) does not exist for the model. `models` and the assistant's own settings are out of its reach, and settings that weaken a protection (`guardedSettings`) always wait for a click.
- Text from outside the conversation (process names, a file, a notification) taints the conversation for good; after that every change waits for a click.
- At most 6 actions per answer, 4 rounds per question, and 20 changes per conversation in 10 minutes; past that every change waits.
- `processes.top` and `process.stop` run `tools/pentad_processes.py`, which reads `/proc` and stops only the person's own unprotected processes.
- The model call goes through `services.capabilities` (`llm.chat`) like every other model call.

Conversations are threads in the `threads` state document (30 threads, 640 KB). After a restart a held change counts as applied, and an unanswered stop or restart question expires. Troubleshooting attempts and the person's verdicts are kept in the `cases` document (50 cases): an attempt that did not help is rolled back, and a solved case is offered again for a similar problem. Everything stays on this computer.

Unsent replies stay with their own thread while Pentad is running. New replies follow the bottom of
the view only if you were already there; while reading earlier messages, **New messages** jumps
to the latest reply. **Stop** interrupts a response without removing the thread. After deleting an
idle thread, **Undo** restores the latest deleted thread and its drafts for 12 seconds. It does not
replay its actions or change anything recorded in the journal.

## The Activity feed

The Activity model uses a calendar-day and event-order clock separate from the live relative-time/countdown clock. Ordinary one-second countdown or thirty-second display ticks do not merge and sort the retained journal again. Source, filter, timezone and visibility changes, midnight, and crossing a fixed event timestamp (including future-dated records after a clock change) still update the appropriate model. The actual held-action countdown stays live while visible.

`features/sidebar/ActivityFeed.qml` draws the journal; `logic/activity-feed.mjs` merges its three sources (tool jobs from `services.jobs`, settings changes from the journal made outside a chat, and assistant threads) and folds them (`journalRows`):

- three or more runs of the same tool action in a row become one line ("Compress image · 8 files"), three or more settings changes become "3 settings changed", and days before yesterday fold under a heading with their count; a click unfolds them in place;
- a running, waiting or stopped job, every chat and the newest finished row never fold;
- one job is a `JobRow.qml`, a chat with a waiting question shows the same `ActionCard.qml` as the chat view (`ThreadView.qml`); `ThreadList.qml` lists the chats.

The island, the bar's activity widget, the island panel's job card and the **Tool activity** shortcut call `services.toolWorkspace.showActivity()`. It counts a new `activityRequest`, and every `ToolCatalog.qml` turns its sheet to the feed; a panel that the same request builds takes it when it appears.

Tests: `activity-feed`, `assistant-tools`, `assistant-conversation`, `assistant-threads`, `assistant-cases` and `change-journal` in `tests/quickshell/`, `tests/tools/test_pentad_processes.py`.
