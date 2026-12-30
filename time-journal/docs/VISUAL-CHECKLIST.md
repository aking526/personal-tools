# Visual verification checklist

Everything here needs human eyes. Screenshots were unavailable during the build (macOS
Screen Recording permission isn't granted to the terminal), so no agent has ever *seen*
this app run — only confirmed it compiles, passes 68 tests, launches, and stays up. Some
of the timeline pane below was checked through the accessibility API instead, which can
report element geometry but says nothing about how any of it looks.

Run `./run.sh` and walk this list. Anything that fails is a real bug, not a misunderstanding.

## Highest priority

These three are the ones most likely to be wrong, and the most consequential if they are.

- [ ] **Stopping the timer puts the cursor in the new note field without a click.** This is
      the app's core flow. Type immediately after pressing Stop — the characters should land
      in the note. If they don't, the `.onChange`/`@FocusState` wiring in `TimerPanel` is wrong.
- [ ] **The menu bar clock ticks every second while a timer runs, including while its popover
      or another menu is open.** Freezing during menu tracking means the ticker lost its
      `.common` run loop mode.
- [ ] **Start a timer on one project, switch to a different project (or page to another week)
      while it runs, then press Stop.** The app should snap back to the timer's own project and
      current week, show the new session, and focus its note. This path was broken once already.

## Projects and the window

- [ ] Window opens at roughly 880×540, two panes below the top bar.
- [ ] With no projects the bar reads "No projects yet".
- [ ] **New** opens a naming alert; creating "Thesis" makes it the switcher title.
- [ ] Creating "Client" switches the title; the project list shows both, checkmark on the selected one.
- [ ] Selecting "Thesis" from the project list switches back.
- [ ] **Delete Thesis…** in the gear's settings confirms with "Delete Project and 0 Sessions"; Cancel leaves it alone;
      confirming removes it and selects "Client".
- [ ] Deleting a project **whose timer is currently running** warns that the running time will
      be discarded too.
- [ ] A project name long enough to overflow the switcher truncates rather than pushing
      **New** off the edge.
- [ ] Quit and relaunch — projects survive.

## Stopwatch

- [ ] With no project, Start is disabled and the stopwatch reads `00:00:00` in grey.
- [ ] Pressing Start turns the stopwatch to the accent color, counts up once a second, and the
      button becomes a red **Stop**.
- [ ] **Digits do not jitter or shift horizontally as they change.** This is the
      `.monospacedDigit()` check — its absence is what makes a readout look cheap.
- [ ] ~5 seconds then Stop returns the stopwatch to `00:00:00`; a full minute makes
      "THIS WEEK" read `1m` — and "TODAY" beside it too, since the minute is today's.
- [ ] Start a timer, **quit without stopping**, relaunch: the stopwatch is still running with
      elapsed time carried across the restart. (This is the crash-safety guarantee.)
- [ ] Typing a space inside a note does **not** start or stop the timer. The bare space-bar
      shortcut was removed for exactly this reason, so this should now be safe — worth
      confirming once.

## Pause and resume

- [ ] While running, **Pause** sits beside Stop in the window, and above it in the menu bar.
- [ ] Paused: the clock turns grey and holds, "Paused, ends in m:ss" counts down, and the menu bar
      shows a pause symbol. **Resume** carries on from the same figure.
- [ ] Stop (or starting something else) while paused ends the session at the time you paused.
- [ ] Leave it paused past 15 minutes: the session ends at the pause time, no sheet pops up, and
      "Ended at ... after a 15-minute pause" offers **Add note** and Dismiss.
- [ ] The same happens if the app was quit, or the Mac asleep, for that stretch.
- [ ] A session with a break shows a small pause mark in the list and a faded gap on the calendar.
- [ ] In the editor, deleting a break adds its time back to Duration.
- [ ] After the first pause, `store.json.pre-breaks` sits beside `store.json`.

## Old tasks

- [ ] A week shows **Tasks** only if a session in it belongs to a task.
- [ ] A task row shows that week's time and expands to its sessions. Nothing creates, starts,
      completes or deletes a task.

## Week view

- [ ] Seven rows, `Mon` through `Sun` — Monday first, not Sunday.
- [ ] Today's row label is bolder than the rest.
- [ ] Days with no time show `—`, not `0:00`.
- [ ] A minute of tracked time produces a bar on today's row reading `0:01`.
- [ ] `‹` moves to the previous week: the header becomes a clickable link, rows go to `—`, and
      the right panel's heading changes from "THIS WEEK" to the date range with a `0m` total.
      The "TODAY" figure beside it does **not** move — it is about today, not about the week
      on screen.
- [ ] Clicking the header link returns to the current week and the data comes back.
- [ ] Paging back across a month boundary shows a label like `Jan 26 – Feb 1`.
- [ ] Dragging the split divider resizes both panes without clipping the totals column.

## Timeline view

- [ ] **No scroll bar down the right of the grid**, even with System Settings → Appearance →
      Show scroll bars set to Always. The wheel and two-finger scroll still work.
- [ ] Switching to the timeline opens on the current hour, one hour of headroom above it, with
      today's red now-line on screen — not at midnight, and not on the week's first session.
- [ ] Today's column header is the accent colour and its date is bold; the other six are grey.
- [ ] Paging to another week re-aims at that week's first session; an empty week opens at 8am.
- [ ] Paging back to the current week puts you back on the current hour.
- [ ] Leave the window open across midnight. The now-line, the bold date, and the accent
      column all move to the new day, and on a Sunday→Monday crossing the whole week advances.
- [ ] Do the same while paged back to an older week: that week stays put — and it still stays
      put at the following midnight, rather than jumping forward a week late.

## Notes

- [ ] With no sessions the panel reads "No sessions this week."
- [ ] Stopping produces a row with the day, an empty note field, and the duration.
- [ ] Typing a note and pressing Enter keeps it; quit and relaunch and it's still there.
- [ ] Escape instead of typing leaves the note blank and the session still recorded.
- [ ] Several sessions list newest-first.
- [ ] Paging to the previous week empties the list; paging back restores it.
- [ ] Start-then-immediately-stop (under a second) adds no row at all.
- [ ] Typing a note while a timer ticks does not drop characters on the once-a-second redraw.
- [ ] Type fast — every character lands. Notes are held locally and written back half a
      second after you stop typing, rather than on every keystroke.
- [ ] Type and then click away, hit Escape, or page to another week without pressing Return:
      the note is saved in all three cases. Quit and relaunch to confirm.

## Manual entry

- [ ] **Log Time** in the notes header opens the editor defaulted to the last hour; Add
      creates the row and puts the cursor in its note.
- [ ] Cancel writes nothing — no row appears, the week total is unchanged.
- [ ] Setting the end at or before the start disables Add and shows the red warning.
- [ ] Page back a week, then **Log Time**: the default dates land in *that* week, not today.
- [ ] Add an entry dated in a different week from the one on screen: the view follows it
      rather than leaving you looking at a week the entry isn't in.
- [ ] The day bar on the left panel grows by the amount you logged.

## Session editor

- [ ] Clicking a row or a calendar block opens a sheet headed **Edit Session** (**Log Time** for a
      new one), with the project's icon and name in gray, then the title, Goal (and Task, read-only, on an older
      session that has one), a box with Start, End, any Breaks and Duration, and Delete on the left of Cancel and Save.
- [ ] Nothing in the sheet, or in the goal and period sheets, is colored by the project or the
      accent: pickers, day buttons, the month grid, the title's focus border and Save are gray.
- [ ] **The note is not focused and not highlighted when the sheet opens.** AppKit hands the
      first text field in a sheet its whole contents selected; the editor refuses that one
      focus so a stray keystroke can't wipe a note you only opened to read.
- [ ] Clicking into the note puts the cursor where you clicked rather than selecting the lot.
- [ ] **Editing the note there and pressing Save changes the text**, in the notes list and on
      the calendar block. This is the reason the field exists; it used to be times-only.
- [ ] Adding a note while logging time manually carries it into the new row.
- [ ] Cancel or Escape discards the note edit along with the time edits. Return saves.
- [ ] Stopping the timer opens the sheet even with **Sessions** folded or the list scrolled away.
- [ ] After Stop, the title has the cursor at its end and nothing is highlighted.
- [ ] Deleting a session shows a bar with **Undo** (also Cmd-Z) at the bottom of the
      window and in the menu bar. Undo puts it back; × dismisses the bar.
- [ ] **Neither date reads with a gap in it** — "Sun, Aug 9, 2026", never "8/ 9/2026". The
      numeric field macOS draws is what put the space there, so the day is now a button.
- [ ] Clicking a day button drops a month grid below that row; picking a date closes it again
      and leaves the time beside it untouched.
- [ ] Opening the second day button closes the first — never two grids at once.
- [ ] The time field beside it still takes the keyboard and the stepper arrows.
- [ ] Changing the end time updates Duration immediately, before saving.
- [ ] End before start turns the duration red, shows a warning, and disables Save/Add.
- [ ] Fixing it and pressing Save closes the sheet; the row and the week bars both update.
- [ ] An overnight session can still be repaired: start and end carry independent days, so
      pulling the end back to the previous evening is one date pick, not a fight.
- [ ] Right-click offers **Edit Times…** and **Delete Session**; deleting shrinks the week total.
- [ ] Deleting from inside the editor also closes the sheet.
- [ ] Quit and relaunch: edits persisted.

## Menu bar

- [ ] A `timer` icon appears while idle, with no main window on launch. **Open Window** in the
      menu bar popover opens and focuses the full window.
- [ ] Clicking **Open Window** again brings that window forward instead of opening a duplicate;
      closing the window leaves the menu bar timer available, and the button reopens it.
- [ ] Clicking it lists your projects; clicking one starts its timer **and** the main window's
      switcher follows to that project.
- [ ] While running, the popover shows project name, elapsed time, and a red Stop.
- [ ] The popover shows **Today** and **This Week** logged time for the selected project while
      idle, running, and naming a stopped session. The figures update after a stop.
- [ ] Paging the main window to an earlier week leaves the menu bar's **This Week** on the
      current week; switching projects changes both menu bar totals.
- [ ] Stopping from the menu bar adds the session to the main window's notes list.
- [ ] After stopping from the menu bar, the popover expands to the full session editor with a
      focused "What did you do?" field, start/end dates and times, and duration.
      Pressing Return or Save saves the edits and returns to the project buttons.
- [ ] Correct an end time after leaving the timer running, including an overnight session.
      Duration updates immediately; Save updates the logged totals and persists after relaunch.
- [ ] An end at or before the start disables Save and shows the warning in the menu bar too.
- [ ] Delete an accidental session directly after stopping. The editor closes, totals shrink,
      and the entry stays deleted after closing/reopening the popover and relaunching the app.
- [ ] Open either day picker in the menu bar editor: the month grid fits without clipping, and Cancel
      returns to the project buttons without saving.
- [ ] Typing a note and closing the menu bar popover also saves it. Time and goal edits require Save.
- [ ] Starting from the menu bar while another project's timer runs stops and records the first.
- [ ] **Quit Time Journal** quits the app.
- [ ] Menu bar width jitter as the clock rolls over is acceptable to you.

## Goals

- [ ] The third segment beside the week views (a target icon) shows Goals; it survives a relaunch.
- [ ] With no periods it reads "No periods yet."; **+** offers New Goal and New Period.
- [ ] New Period opens with today and three months ahead; an end before the start disables Create.
- [ ] A new goal in a period starts with the period's dates, and its date grids grey out days
      outside the period. Changing the period in the sheet resets the dates to that period's.
- [ ] Each row shows play, name, hours, date range and a bar; bars compare within the group, and
      the period total is the sum of the rows.
- [ ] Goals with no period sit under **NO PERIOD**. Switching project swaps the goals, not the periods.
- [ ] Expanding a goal lists its sessions with dates; clicking one opens the editor.
- [ ] A goal's play button starts the clock, turns to stop, and the stopped session's note is the
      goal's name.
- [ ] Under the running clock a **Goal** picker appears when the project has goals, listing those
      active that day first. Changing it mid-session carries to the stopped session.
- [ ] The session editor (row, calendar block, Log Time, menu bar after Stop) has the same picker.
- [ ] Right-click a goal to edit or delete it; the period menu edits or deletes the period. Both
      deletions show the Undo bar; a deleted period's goals move to NO PERIOD and Undo moves them back.
- [ ] Deleting a project names its goals in the confirm button.
- [ ] After the first change in this version, `store.json.pre-goals` sits beside `store.json`.

## Project colors and icons

- [ ] The icon, name and chevrons highlight together on hover, and a click anywhere on them opens
      the project list.
- [ ] Each row shows its project's icon in its color, with a checkmark on the selected one. The
      whole row highlights and clicks, and picking one switches and closes the list.
- [ ] With more than ten projects the list scrolls.
- [ ] The gear beside **New** opens the selected project's settings: its name, color and icon
      choices, and Delete. A click on a color or icon applies at once. With no project there is no gear.
- [ ] **Delete <name>…** in the settings closes them and asks for confirmation as before.
- [ ] With Keyboard navigation on in System Settings, Tab reaches the switcher and the rows, Space
      picks one and Escape closes. VoiceOver reads the selected row as selected.
- [ ] A chosen color shows on Start, the running clock, day bars, calendar blocks, goal
      play buttons, and the menu bar panel. Stop stays red.
- [ ] Switching project recolors the window. A timer running on another project keeps its own color.
- [ ] While a project with a chosen icon is running, the menu bar shows the icon and the clock.
- [ ] **Reset to Default** brings back the system accent and the folder icon.
- [ ] Colors and icons survive quitting and reopening.

## Appearance

- [ ] Switch System Settings → Appearance between Light and Dark with the app open: text stays
      legible in both, nothing is hardcoded to one.
- [ ] For a project with no chosen color, changing the system accent color recolors the bars, the
      running stopwatch, and Start.
- [ ] Resizing to minimum clips or overlaps nothing.
- [ ] The empty state (no projects at all) reads sensibly rather than as a bare skeleton.

## Your data file

```
cat ~/Library/Containers/com.alistair.TimeJournal/Data/Library/Application\ Support/TimeJournal/store.json
```

Expect readable pretty-printed JSON with ISO-8601 dates. This is the file to back up — it is
the only copy of your history.

If the app ever reports it can't read this file, it now renames the unreadable copy to
`store.json.corrupt-<uuid>` alongside it rather than overwriting it, and tells you where it
went. Don't delete that file until you've checked whether anything is recoverable from it.
