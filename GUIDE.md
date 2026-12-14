# Get started with Do It Done

## Try one task on both devices

1. Update Do It Done in TestFlight and open it on your iPhone. In **… → Settings → Device sync**, look for **Synced** and a time. Use the same iCloud Keychain on your Mac. Both apps work offline.
2. Select a sentence in your browser on the Mac. With Do It Done running, press **Control Shift Space**. If needed, allow Do It Done in **System Settings → Privacy & Security → Accessibility**, return to the browser and try again. Review the source, give the task a short action title and press **Option Return**.
3. Return to the phone, open **Inbox** and pull down. Pin the task. On the Mac, press **⌘R**, then **G** followed by **1** to see it in Pinned. If you have just made the edit, allow a moment for the phone to finish saving.

### If the two devices have not connected yet

**Starting on iPhone** — Use **Continue with Apple**. Existing accounts may need one confirmation. The release apps use iCloud Keychain to share a private pairing key. On Mac, **Check iCloud Keychain** retries the handoff.

**Already using a paired Mac** — If the phone still asks you to connect, first open **Settings → Device sync → Pair another device** on the Mac. On an already signed-in phone, choose **Connect with a private code → Scan code**, then **Pair and turn on sync**. This joins the existing workspace if the Keychain handoff is unavailable. Keep the code private. Anyone with it can read and edit those tasks.

**If both devices say Synced but show different tasks**, preserve both copies with **Settings → Transfer tasks → Export**. A device that already has a sync history will refuse a different workspace key. Avoid deleting either copy or signing out to troubleshoot.

## Capture

- **Quick Capture** saves to Inbox without a deadline. Add a date or choose a list to handle the task immediately. The regular **+** button opens the full reminder editor.
- **iPhone and iPad** can capture selected text or a web link through **Share → Do It Done**. Open the main app to bring queued shares into Inbox and sync them. Use **Keep open for another task** for a batch. Quick Capture and Open Inbox are also available in Shortcuts.
- **Mac** can include the selected text, app, document title or web address that the source app makes available. Review the attached source before saving. Remove it with the **×** on the source card. Blank capture skips reading the source entirely.
- **Privacy** matters when saving a quote. The app skips recognized secure fields and some private windows. Apps expose different levels of context. Review sensitive text and links yourself. Quotes are limited to 3,000 characters. Links omit most query parameters and fragments. You can always add a link manually.

## Clear the Inbox

| Decision | Result |
| --- | --- |
| Pin | Keep it in Pinned. Unpin returns it to its previous Inbox or Later state when applicable. |
| File | Move it to a list and mark it reviewed. |
| Later | Set aside an undated task without inventing a deadline. |
| Schedule | Give it a real date and take it out of Inbox. Snooze postpones a dated reminder. |
| Complete | Send to Done or advance a repeating reminder. |
| Trash | Keep it recoverable in Trash. Restore returns it to its previous state. |

Use **All active** to find open tasks across views. Search includes notes, subtasks, lists and source text. Select multiple tasks to make one decision and undo the batch together. A wide iPad window shows a preview beside the list.

## Mac shortcut card

Press **⌘/** for the live shortcut guide. Single letters operate on the list when you are outside a text field. In a two-key sequence, release **G** before pressing the destination key.

| Keys | Action |
| --- | --- |
| ⌃⇧Space | Capture a selection from another app |
| ⌃⇧D | Start blank from anywhere |
| ⌃⇧I | Open the capture you saved within the last six seconds |
| ⌘N / ⇧⌘N | Quick Capture / full reminder editor |
| ⌥Return / Esc | Save capture / cancel |
| ⌘K / ⌘F | Find a command / search tasks |
| J / K or ↓ / ↑ | Move down / up |
| X / ⌘A / Esc | Toggle selection / select visible tasks / clear |
| Return / ⇧Return | Edit or restore / hold the reference while browsing |
| P / M / L / I | Pin / file / Later / Inbox |
| S / Z | Schedule / snooze one hour |
| E / ⌘Delete | Complete / move to Trash |
| ⌘Z / ⇧⌘Z | Undo / redo |
| G T / G 1 / G 2 | Inbox / Pinned / Later |
| G D / G U / G A | Today / Upcoming / All active |
| ⌘R | Sync now |

In **Do It Done → Settings → Global shortcuts**, choose a different combination or turn one off. **⌘L** is available if you want it to take priority over the browser address bar. Quit any other app that owns it, then choose **Retry shortcuts**.

## How sync behaves

Sync is on by default for signed-in accounts. It runs after saved edits and when you return to the app. It rests while both apps sit open. For an immediate check, pull down on iPhone or use **⌘R** on Mac.

Tasks, lists, notes, source quotes, Done and Trash travel together. Settings, notification permissions and calendar identifiers stay local. In **Device sync**, use **Review conflicting edits** to keep the current task or save the other version as a separate copy. **Turn off** pauses that device and keeps both copies. Exported task files are readable JSON. Store them privately.
