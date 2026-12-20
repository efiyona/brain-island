# פרוטוקול האי ↔ המוח · Island ↔ Brain Protocol

גרסה / Version: **v2.2** (protocol `v2`, revision 2.2 – task card, urgent, action tray, version sync) · app version 1.1 · wire version stays `v2` · קובץ מקור: `BrainIsland/Protocol.swift`

האי (אפליקציית "המוח" במק) מדבר עם המוח דרך שיחת iMessage אחת. שליחה: AppleScript ל-Messages. קבלה: קריאה בלבד מ-`~/Library/Messages/chat.db`.
The island talks to the brain over one iMessage chat. Send = AppleScript → Messages. Receive = read-only `chat.db` + file-change events.

---

## 1. Prefix · קידומת

```
⟦ב⟧
```

Exactly three characters / בדיוק שלושה תווים:

| char | code point | name |
|---|---|---|
| ⟦ | U+27E6 | MATHEMATICAL LEFT WHITE SQUARE BRACKET |
| ב | U+05D1 | HEBREW LETTER BET |
| ⟧ | U+27E7 | MATHEMATICAL RIGHT WHITE SQUARE BRACKET |

Tolerated on input (never sent): `⟦ב⟧ ` (with space), `[ב]`, legacy v1 `🧠BI|`. RTL marks U+200E/U+200F are stripped. Messages without a prefix are not protocol messages (see §5 for the one exception).

## 2. Header · כותרת

First line = header (hidden in the island). Everything after the first newline = body.

```
⟦ב⟧<id>|<type>[|t=<task>][|v<n>][|@<yyyy-MM-dd HH:mm:ss>][|re=<id>]
<body>
```

| field | rule |
|---|---|
| `id` | 4 chars `[a-z2-9]` (no 0/1/i/l/o). Brain replies reuse the id of the message they answer. Parser accepts 1–12 chars. |
| `type` | lowercase code from §3. `heartbeat` is an alias of `hb`. |
| `t=` | task/thread id, 2–3 chars (§7). Aliases accepted: `task=`, `cat=`. |
| `v<n>` | protocol version – only on `setup` / `upd` / `ack`. |
| `urgent` | optional flag (also `urgent=1`, `!urgent`) on a brain→island message. See §11. |
| `@…` | **every island→brain message** carries its local send time (Asia/Jerusalem). |
| `re=` | the island message quotes / replies to that brain message id (Reply-to-bubble), or `connected` refers to the setup id. |

Unknown extra `|fields` are appended to the body (never dropped).

## 3. Type codes · סוגים

**Island → brain**

| type | body |
|---|---|
| `msg` | Efi's text. Then one line per attached file: `📎 <filename> (<ext>, <size>)`. The files follow as separate iMessages. `re=` when Efi replied to a specific bubble. `t=` = thread he wrote from (omitted for כללי). |
| `act` | widget answer: `{"re":"<widget id>","w":"<type>","q":"<original question text>","value":…,"label":"<human readable>"}` – always includes the question text, not just the value. |
| `ping` | empty. Brain answers `pong` with the same id. |
| `setup` / `upd` | the setup text (§6). |
| `connected` | fixed body `מחובר`, `re=<setup id>`. Sent once after a valid ack. |

**Brain → island**

| type | body |
|---|---|
| `plain` | text, basic Markdown + links. Following iMessage attachments (within 3 min, no text) attach to it. |
| `ack` | `{"code":"ACK-XXXXXX","v":2}` |
| `pong` | empty |
| `status` | `{"text":"עובד על זה…"}` – interim, not a reply. |
| `hb` | optional heartbeat on long tasks: empty or `{"text":"…"}`. Refreshes "המוח חושב" (pulse) and resets the reply timeout. |
| `thread` | thread control (§7). |
| widget codes | JSON card (§4). |

| `task` | task progress card (§9). Updates: same id with type `task` or `upd`. |

(v2.1 reserved `task`; it is **active** since v2.2.)

## 4. Widgets / cards · ווידג׳טים

Body = **one valid JSON object, in one bubble, ≤ 2000 characters** (`BIProtocol.maxCardChars`). Longer, invalid, or split over several bubbles → **malformed** → shown as plain text with a small warning. Smart quotes and ```json fences are tolerated. Media refs: `https://…` or `att:N` = N-th file belonging to the card.
- **`att:N` with parallel tasks:** iMessage does not guarantee delivery order. A card is followed by its files **back-to-back, with no other message between them**, and the card lists the expected filenames in `"files":["name1.png","name2.pdf"]`. The island matches attachments to the card **by filename**. An attachment that matches no card yet is held up to **30 s**; if still unmatched it is shown in **כללי**.

| code | title | schema |
|---|---|---|
| `approve` | אישור לפני שליחה – **first-class, top priority** | `{q,to,channel,text}` → shows the exact text going out in Efi's name. Buttons אשר / ערוך / לא לשלוח. Edit = inline editor. act value: `{approved:true,edited:false}` / `{approved:true,edited:true,text:"<edited>"}` / `{approved:false}` |
| `choice` | בחירה | `{q,options:[…]}` → `{index,label}` |
| `multi` | בחירה מרובה | `{q,options,min,max}` → `{indices,labels}` |
| `poll` | סקר עם תמונות | `{q,options:[{label,image,votes}]}` |
| `compare` | השוואת A/B | `{q,a:{title,image,points},b:{…}}` |
| `swipe` | גלריה לבחירה (לב / X) | `{q,items:[{image,caption}]}` |
| `gallery` | מדיה | `{title,items:[…]}` |
| `player` | נגן אודיו/וידאו | `{title,video|audio,actions}` |
| `date` | מועד חופשי | `{q,mode:date|time|datetime}` |
| `slots` | בחירה מחלונות זמן מוצעים | `{q,slots:["yyyy-MM-dd HH:mm"],duration}` → `{index,label}` |
| `slider` | כוונון | `{q,min,max,step,value,unit}` |
| `form` | טופס קצר | `{title,fields:[{key,label,type,required}]}` |
| `checklist` | רשימת משימות | `{title,items}` → per tick `{item,done}` |
| `link` | קישור עם favicon + דומיין | `{url,title,desc,image}` |
| `copy` | טקסט/קוד להעתקה | `{title,text}` |
| `rating` | דירוג | `{q,style:stars|emoji,max}` |
| `stat` | נתונים | `{title,items:[{label,value,trend}],series}` |
| `map` | מיקום + פתח במפות | `{title,lat,lon}` or `{title,address}` |
| `file` | המוח מבקש קובץ מהמק | `{q,types,multiple}` → files sent after the act |
| `fileready` | קובץ מוכן | `{title,path|att:N,desc}` – buttons פתח / פתח ב-Finder |
| `brainstatus` | מה המוח עושה עכשיו (snapshot) | `{title,items:[{label,state:running|done|waiting|error,detail,progress}]}` |
| `confirm` | אישור לפעולה רגישה – rare | `{q,detail,confirm,cancel,destructive}` |

The registry is pluggable: one `WidgetSpec` (type, title, icon, validate, sample, build) per code. Interactive widgets work both in the compact island (hover) and in the full view.

## 5. Matching, dedupe and robustness · התאמה וכפילויות

- **Single open question:** a brain message **without** prefix, while exactly ONE of Efi's messages is still awaiting a reply, is attached to it as `plain`, **in that question's thread (its `t=`)**, not in כללי. Ids are needed only when tasks run in parallel. Otherwise unprefixed messages are hidden (optionally shown dim).
- **Brain-originated ids:** when the brain starts a message itself (file ready, opening a thread, proactive update) it mints a **new** id: always fresh, never reused within 24 h.
- **Dedupe = same id AND same body.** The same id with a different body is a **new message** (or an edit, if it is an iMessage edit of the same row) and is never dropped. A brain reply with the same id + type + body as one already shown is dropped (retries after a network drop). Efi's own messages are matched by id, so a resend updates the same bubble. The island persists `lastSeenRowID` and the set of handled ids (`bi.handledIds`, last 600); on reopen history is rebuilt by ROWID so nothing shows twice, and an act already sent is never sent again.
- **Edits:** if the brain edits a message (`message.date_edited`), the island re-reads it and updates the same bubble in place (marked "נערך"; a card is re-validated).
- **Tapbacks / reactions** (`associated_message_type != 0`) are ignored entirely.
- **SMS fallback:** an outgoing row with `service = SMS` shows a warning in the island.
- **Full Disk Access lost:** probed every 15 s and on every read failure → health dot red immediately.
- **Queue:** outgoing queue, cancellable send delay, retry with backoff, reply timeout (default 10 min) → "שלח שוב".
- **Malformed streak:** after 3 malformed replies in a row the setup is resent automatically.
- **Files:** max **100 MB** per file dragged/attached; larger files are rejected with a clear message in the island.
- Debug log (`~/Library/Logs/BrainIsland/debug.log`) records only ids, types and lengths – never message content.

## 6. Setup · הגדרה

1. Island sends ONE `setup` message (`|v2`): protocol version, the prefix (with code points), the full type-code list with schemas, the list of **currently active type codes**, a fresh ack code, and a **test ping** (the brain answers `pong` with the setup id).
2. Brain answers `⟦ב⟧<setup id>|ack` + `{"code":"ACK-…","v":2}` and `⟦ב⟧<setup id>|pong`.
3. Island verifies the code, marks connected, and sends the fixed `⟦ב⟧<id>|connected|@…|re=<setup id>` + `מחובר`.
4. **Versioning:** new features (e.g. when the `task` card goes live) are announced with an `upd` message, not a full re-setup. The setup message and **every** `upd` state the list of currently active type codes. The island keeps that list; the brain should only use active codes. (`task` was reserved in v2.1; it is **active** since v2.2.)
5. Settings → ווידג׳טים ופרוטוקול: **"שלח הגדרה שוב"**, "שלח עדכון פרוטוקול" (`upd`), "פינג".

## 7. Threads · שרשורים

UI (v2.2): the expanded island opens by default on one continuous **main chat** with all topics and small thread tags; a back button opens the thread list. Earlier (v1): the expanded island opens on the thread list – sorted by last activity, pinned threads (max 2) on top, unread badge per thread, "N מחכים לך" counter, permanent כללי / מערכת, and an archive view (read-only, "פתח מחדש"). No tabs, no filter. Local system notes live in מערכת.

- No fixed categories. The brain opens and closes a thread **per task**, with a short name (e.g. "מעיין-פלייר"). Two permanent threads: `g` = **כללי**, `s` = **מערכת** (setup, pings, ack, protocol updates).
- **Every brain reply carries `t=<2–3 chars>`** next to the message id. The island never guesses: no `t=` → כללי; protocol types → מערכת.
- Efi's outgoing messages carry the `t=` of the thread he wrote from (none = כללי).
- Thread control:
```
⟦ב⟧<id>|thread|t=mf
{"op":"open|close|reopen|status","name":"מעיין-פלייר","status":"open|waiting|done","move":"<message id>"}
```
  `open` creates/renames; `move` moves that message into the thread ("open thread" card). `close` (or status `done`) → read-only archive; Efi can reopen it from the archive.
- Status: `open` / `waiting` (waiting for Efi) / `done`. The island shows a counter of threads waiting for Efi.
- UI: one thread list sorted by last activity, unread badge per thread, no tabs/filters, 1–2 pinned threads on top. The pill's reply peek shows the thread name.
- Data model: `BrainThread {id,name,status,archived,lastActivity,unread}`, `IslandMessage.category` = thread id. (List UI ships after the basic install.)

## 8. Reply to bubble · ציטוט

Right-click a brain bubble → "הגב להודעה הזו". The outgoing `msg` carries `re=<that message id>`. Other v1 extras: the unsent draft survives closing and restarts; a screenshot button (`screencapture -i`) attaches a screen region.

## 9. Task progress card (`task`, active since v2.2) · כרטיס התקדמות

**When:** 3+ steps, OR estimate > 15 min, OR waiting on a third party. Otherwise a plain bubble. Declared when the task opens, never midway.

```
⟦ב⟧<id>|task|t=mf
{"title":"עלון מעיין השבוע","state":"active|waiting-for-efi|waiting-on-third-party|stuck|failed|done",
 "steps":[{"label":"טיוטה","status":"done"},{"label":"עיצוב","status":"active"},{"label":"שליחה לסוכן","status":"pending"}],
 "current":"<what is happening now>","pct":40,"eta":"2026-12-18 14:00",
 "waitingForEfi":{"q":"<exact question>","options":["…","…"]},
 "reason":"<stuck/failed reason in plain words>",
 "outputs":["https://…","att:0",{"path":"/Users/efi/…"}]}
```

Field aliases accepted: `name` for `title`, `s` for `status`, `progress` for `pct`, `currentStep` for `current`; step status `current` = `active`, `future` = `pending`; `waiting` = `waiting-for-efi`; underscores instead of hyphens in `state`.

- **Updates in place by message id** (not by `tid`): send `⟦ב⟧<same id>|upd|t=mf` (or `task` again with the same id) with a JSON object of the changed fields; fields are merged into the existing card. An `upd` whose id matches no card is ignored.
- **Rate limits** (at most 1 update per minute and only on real change; status changes immediately) are a **brain rule**; the app does not enforce them.
- **Display:** pinned at the top of its thread view, inline in the main chat. The pill shows the count of active tasks (not done/failed); peek rotation by update is not implemented.
- **waiting-for-efi:** the card also appears in the action tray (`10) until Efi acts or it is closed.
- **Closing:** same id with `{"closed":true}` → the inline card shows "לא רלוונטי" and leaves the tray.
- `icon` (app build 13, optional): SF Symbol name (e.g. "film.fill") or a short key (video, design, code, mail, web, doc, calendar, search, music, photo, cart, chart, check, bolt, upload, presentation, school, ...). Shown inside a circular Liquid Glass orb beside the collapsed small island, one orb per active task (up to 4, then a +N orb), with a circular progress ring from pct or done/total steps (no percentage text). If icon is missing or unknown, the app picks a symbol from Hebrew/English keywords in the title and current step; final fallback sparkles. Orbs are hidden while the island is expanded or showing a peek.
- **Not implemented in v2.2:** answer buttons inside the card, retry/cancel on stuck, thread status derived from cards, archiving on failed, and short transition bubbles.

## 10. Action tray · מגש פעולות

- Cards that await Efi are stacked at the top of the expanded island, with a count; the stack expands on click. Types: `approve`, `choice`, `multi`, `poll`, `slots`, `date`, `confirm`, `compare`, `swipe`, `rating`, `form`, `file`, `slider`, and `task` in `waiting-for-efi`.
- There is **no dismiss button**. A card leaves the tray when Efi acts on it, or when the brain sends the **same id** with `{"closed":true}`; the inline copy then shows "לא רלוונטי".

## 11. Urgent flag · דחוף

`⟦ב⟧<id>|plain|urgent|t=…` – the island pops with a stronger spring, glows, plays the separate urgent sound, and stays open until hovered or opened. The brain may use it whenever it sees fit.

## 12. Protocol version sync · סנכרון גרסה

- The app bundles `docs/PROTOCOL.md` and version **2.2** with a changelog. It stores the version last sent to the brain (`bi.sentProtoVersion`).
- If the bundled version is newer, the island shows "יש גרסת פרוטוקול חדשה – צריך לעדכן את המוח" (notice card, pill dot, settings dot, menu-bar badge).
- The button **"שלח עדכון פרוטוקול למוח"** sends `⟦ב⟧<id>|upd|v2` with the setup text (including active codes), `גרסה: v2.2`, the changelog since the last version sent, and `PROTOCOL.md` as an attachment. It is sent **only when Efi presses the button**; the version is marked sent on success.

## 13. Display name · שם תצוגה

Settings → a display-name field for the other side (default "המוח"), used across the UI. Local only; never sent.

## 14. Active type codes · קודים פעילים (v2.2)

Island → brain: `msg`, `act`, `ping`, `setup`, `upd`, `connected`.
Brain → island: `plain`, `ack`, `pong`, `status`, `hb`, `thread`, `upd` (in-place update), `task`, and the widget codes of `4: approve, choice, multi, poll, compare, swipe, gallery, player, date, slots, slider, form, checklist, link, copy, rating, stat, map, file, fileready, brainstatus, confirm.

## 15. Changelog · יומן שינויים

- **v2.2** – `task` card active with `upd` in-place updates; `urgent` flag; action tray and `{"closed":true}`; protocol version sync with update button; main chat default view.
- **v2.1** – fresh id for brain-originated messages; attachments matched to cards by filename; unprefixed reply attaches to the single open question's thread; active codes listed in every setup/upd.
- **v2.0** – prefix ⟦ב⟧, 4-char ids, timestamps, threads, 22 widgets.

## 16. Example · דוגמה
 · דוגמה

```
⟦ב⟧k7pm|msg|@2026-12-17 02:30:11
תכין טיוטה להודעה לוועד ההורים
⟦ב⟧k7pm|approve|t=vh
{"q":"לשלוח?","to":"ועד הורים","channel":"WhatsApp","text":"שלום לכולם…"}
⟦ב⟧r2dx|act|@2026-12-17 02:31:40|re=k7pm|t=vh
{"re":"k7pm","w":"approve","q":"לשלוח?","value":{"approved":true,"edited":false}}
```
