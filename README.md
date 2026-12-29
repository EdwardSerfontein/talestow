# Talestow

Write fiction offline on Windows: chapters and scenes, the people and places of the story,
and a manuscript ready to send. No account and no internet needed. One of the Stow apps.

## Features

**Write**
- Books are made of chapters and scenes. **Drag** them in the sidebar to change the order.
- A plain page with `*italic*` and `**bold**` shown as you type (Ctrl+I, Ctrl+B), and curly
  quotes, dashes and ellipses made for you.
- **F11** leaves just the page, full screen.
- **Spelling** by the checker built into Windows, offline, in any language Windows has a
  dictionary for. Names from your story notes are never marked wrong.
- Light, sepia or dark; choose the font, text size and page width.

**Plan**
- **Cards** show every scene with what happens in it, its status, who tells it and where.
- **Story** keeps characters, places and notes. A character's page lists the scenes they
  appear in.
- Word goals for the book and the day, the last seven days, and your streak.

**Keep the story straight** (new in 1.1)
- **Timeline**: give scenes a day (`3`, `next day`, `+2` or `14 March 1923`), a time and a
  length, and see them in the order they happen, with who is where. Pick one person to follow
  only them. People who do something in a scene are found by themselves; correct that beside
  the scene.
- **Check** finds contradictions and shows the sentences: eyes or hair that change colour,
  ages that don't fit the time between scenes, people who act after they die or before they
  are born, someone in two places at once or travelling faster than you said the way takes,
  weekdays that don't match the date, and names spelled two ways. Choose "It's meant to be"
  and it won't come back.
- A character's page lists what the book says about them.
- The check follows exact rules, not AI: fast, private, and it never changes your text. It
  reads English, and can miss things or be wrong. Set he, she or they for each character to
  let it understand "her eyes".

**Listen and fix** (new in 1.1)
- Hear a scene in the voices installed in Windows, offline, with the sentence marked on the
  page. It goes on to the next scene of the chapter.
- Press **M** at anything that sounds wrong; the sentence waits beside the scene with room for
  a note. Stop, and the cursor is where the voice was.
- Ctrl+M marks a sentence while writing too.

**Research beside the page** (new in 1.2, with the other Stow apps)
- Select words and press **Ctrl+R** to look them up in your
  [Libstow](https://github.com/EdwardSerfontein/libstow) books, the articles saved in
  [Sitestow](https://github.com/EdwardSerfontein/sitestow), and your highlights in both.
- **Pin** what you find to the scene. It keeps the passage and a link back to its page.
- **Ask** a question and Libstow's AI answers from your books, with the passages it used. It
  runs on this computer, only when you ask, and never sees or changes your story. It is small
  and can be wrong. Set it up in Libstow first.

**With the other Stow apps** (new in 1.3)
- Select words, right-click and choose **Find in Findstow** to search everything you keep.
- [Homestow](https://github.com/EdwardSerfontein/homestow) can gather a book's scenes and pins in a project with articles, pages and podcasts.

**Dictate** (new in 1.2)
- **Ctrl+D** writes down what you say, at the cursor, offline. The words appear when you
  pause. Say "new paragraph", "open quote" and "close quote".
- The names in your story are spelled your way more often, because the transcriber sees them.
- The first time it downloads 69 MB: [whisper.cpp](https://github.com/ggml-org/whisper.cpp)
  and its speech model, the ones Reelstow uses (Reelstow's copy is used if it is there). If
  speech can't be written down, the recording is kept in `%LOCALAPPDATA%\Talestow\Recordings`.

**Found by Findstow** (new in 1.2)
- [Findstow](https://github.com/EdwardSerfontein/findstow) 1.1 searches your scenes and story
  notes with everything else, and opens them here at the words, by a `talestow://` link.

**Change your mind safely**
- Everything saves by itself, within a second.
- **Earlier versions** of each text are kept when you start changing it and every half hour
  while you write. Name one yourself before a big rewrite.
- **Find and replace** through the whole book; each changed scene keeps its old text.
- Deleted scenes wait in the trash. Deleted books move to `Deleted books`.
- A zip **backup** of each book on every day you open it; the newest 14 are kept. They are on
  the same drive, so copy them elsewhere now and then.

**In and out**
- Import Word (`.docx`), Markdown or plain text. Headings and lines like "Chapter 3" become
  chapters; `***` or `#` on its own line starts a new scene.
- Export a **Word manuscript** in standard format (12-point Times New Roman, double-spaced,
  title page, name/title/page header), an **EPUB** e-book, or Markdown.

## Keys

| Key | Does |
|---|---|
| Ctrl+Enter | new scene below this one |
| Ctrl+Page Up / Page Down | previous / next scene |
| Ctrl+F | find and replace in the book |
| Ctrl+I / Ctrl+B | italic / bold |
| Ctrl+L | listen from the cursor; then Space pauses, ← → move by sentence, M marks, Esc stops |
| Ctrl+M | mark the sentence or selection to come back to |
| Ctrl+R | look up the selection or word in your books and articles |
| Ctrl+D | dictate at the cursor; Ctrl+D or Esc stops |
| F11, Esc | just the page, and back |

## Your files

Books are ordinary folders in `Documents\Talestow` (change it in Settings):

```
The Last Lighthouse\
  book.json          order, titles, what happens, goals, words per day
  Manuscript\        one Markdown file per scene
  Story\             one Markdown file per character, place or note
  Versions\          earlier versions
  Exports\
```

The scenes can be read in any text editor. If a file is changed by another program while Talestow has it open, that
text is kept as a version. If `book.json` is damaged, its backup is used, and scenes it doesn't
mention are listed under "Found scenes".

The books folder can be on another drive. If that drive is unplugged, Talestow says so when it
starts.

Settings are in `%LOCALAPPDATA%\Talestow`. Set `TALESTOW_HOME` to keep settings and books in
another folder (portable use, tests).

## Build

Requirements: Flutter (stable) and Visual Studio Build Tools with "Desktop development with C++".

```powershell
flutter test
flutter build windows --release
powershell -ExecutionPolicy Bypass -File scripts\install-windows.ps1
```

```
lib/src/text.dart       words, emphasis, curly quotes, the file format of a scene
lib/src/book.dart       a book on disk: scenes, versions, trash
lib/src/story_time.dart days, times and lengths as people write them
lib/src/continuity.dart what the text says, and what contradicts it
lib/src/files.dart      import, export, daily backup
lib/src/stow.dart       the other Stow apps: books, highlights, articles, the AI
lib/src/passages.dart   the part of a page that answers a question
lib/src/sqlite.dart     reads their databases with Windows' own SQLite
lib/src/dictation.dart  cuts speech at pauses and has whisper.cpp write it down
lib/src/app_state.dart  what is open; saving
lib/src/ui/             library, sidebar, editor, timeline, check, listening,
                        research, dictation, dialogs
windows/runner/         one window per library, full screen, Windows' spelling checker,
                        voices and microphone
```

`dart run tool/stow_check.dart search lighthouse` tries the search against your own books.

## License

[GNU General Public License v3.0](LICENSE)
