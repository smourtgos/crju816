# CRJU 816 Site Conventions

Rules for every file in this repo. Read before adding or editing anything.
This repository is public. Read "This repository is public" in `PROJECT_NOTES.md` before writing anything here.
The course design, the status, and the open decisions are in the private notes, `../crju816-private/PROJECT_NOTES.md`.

## Voice

Scott's rule (November 14, 2026): no language he would not use. He named "honest" and "payoff". The full list is in `tools/voice-rules.yml`.

- Plain declarative sentences. Address the student as "you".
- No metaphors and no coined phrases. Headings name the topic.
- Do not restate a point in a summary line. Say it once.
- Show output before explaining it. Write equations in symbols.
- The model is Scott's own 2025 syllabus and assignment text, not the 2026 rebuild of CRJU 705.
- No em dashes or en dashes in anything a student reads, and no `--` in prose (Quarto turns it into a dash). Students in an R course read a dash as a minus sign. Write ranges with "to".
- When Scott strikes a phrase, add it to `tools/voice-rules.yml` with the date before drafting anything else.

`tools/lint-voice.R` enforces this. It runs before every render, again on the rendered site, and at the top of `publish.sh`. A failure stops the build and prints file and line. To check other text (Canvas feedback, an answer key): `Rscript tools/lint-voice.R path/to/file`.

Text that must break a rule on purpose (a quotation, verbatim policy language) goes in a `::: {.voice-exempt}` div. Each run reports how many lines were exempt.

## Schedule, numbers, and dates

`_course/schedule.yml` is the ordered list of sessions. `_course/calendar.yml` holds the meeting day, first and last meeting, and blackout dates. `R/build-course.R` runs before every render and writes the navbar (`_nav.yml`), the variables (`_variables.yml`), the schedule table, and the syllabus outline (`_generated/`).

- A session's number is its position in the list. Its date is the nth meeting day that is not a blackout.
- To move, cut, or add a session, edit the list. To lose a class day, add a blackout. Nothing else needs to change.
- Never type a session number or a date in a page. Use `{{< var s.regression.label >}}`, `{{< var s.regression.date >}}`, `{{< var s.regression.due >}}`, or name the topic. The voice check rejects a typed "Session" followed by a number.
- Never edit `_nav.yml`, `_variables.yml`, or anything in `_generated/`. They are committed so a fresh clone renders, and they change only when `_course/` changes.
- `schedule.qmd` and the session hub pages have no R chunks, so they are never frozen and always show current numbers. `syllabus.qmd` sets `freeze: false`.

## File naming

Lowercase, hyphenated, named by topic. **No digits in any page filename.** One slug per session, used everywhere:

- Hub page: `sessions/regression.qmd`
- Slides: `slides/regression.qmd`
- Lab: `labs/regression.qmd`
- Homework: `homework/regression.qmd`
- Answer key: `_private/keys/regression-hw-key.qmd` (never outside `_private/`)
- Lab key, tasks 1 to 4: `_private/keys/regression-lab-key.qmd`
- Lab key, tasks 5 and 6: `_private/keys/regression-lab-extension-key.qmd`
- Student copy of a lab key: `_private/keys-student/regression-lab-key-student.qmd` and `regression-lab-extension-key-student.qmd`
- Exam files: `_private/exams/`
- Data: `data/lowercase-hyphenated.csv`

Slugs are permanent. Canvas links and bookmarks point at them.

## Slide decks (`slides/*.qmd`)

The shared header is in `slides/_metadata.yml`. A deck's front matter is only:

```yaml
---
title: "Multiple Linear Regression"
subtitle: "CRJU 816 · {{< var s.regression.label >}}"
---
```

First chunk:

````
```{r}
#| label: setup
#| include: false
library(tidyverse)
source(here::here("R/setup.R"))
theme_set(theme_minimal(base_size = 18))
set.seed(816)
```
````

- Lectures teach concepts. Code gets written in the lab. A deck shows code only where the code is the point.
- `echo: true` is the default. Use `#| echo: false` on figure-only slides.
- No `embed-resources`.
- The canvas is 700px tall and reveal shrinks only images. At most one code chunk with about ten rows of output per slide. Use `#| output-location: slide` for large output. Split a slide before it overflows.
- Before publishing a new or edited deck, run `tools/audit-slide-overflow.js` in the browser console on the rendered deck.
- Videos: plain `<video>` tags, never the `{{< video >}}` shortcode.

## Labs (`labs/*.qmd`)

1. **Setup**: a chunk the student copies and runs as is. It loads data from the public URL. A second, hidden chunk loads the same file from `data/` so the page renders offline.
2. **Walkthrough**: worked steps, executed, output shown. Complete enough that a student who missed class can follow it alone.
3. **Your Turn**: numbered core tasks everyone finishes, with empty `#| eval: false` chunks.
4. **If you have done this before**: extension tasks for students who already know the material.

Students submit their Your Turn script and nothing else. Labs do not source `R/setup.R`.

## Homework (`homework/*.qmd`)

- One file per session, every session. Renders to HTML and to a Word file (`homework/_metadata.yml`).
- Students submit one `.R` script that runs top to bottom, with written answers as comments.
- R4DS exercises go in the same script under a `# ---- R4DS ----` header. Curated, 4 to 6 per week, graded on effort.
- **Check every R4DS exercise number against the live book (r4ds.hadley.nz) before assigning it.** Do not assign from memory. Do not reuse the numbers CRJU 705 assigned (listed in the private notes).
- Homework uses different data or different variables than the lab.

## Regression tables

- Build regression tables with `modelsummary()`. Students learn it in the regression session and use it all semester.
- Standard arguments: a named list of models, `coef_rename` for readable labels, `gof_map = c("nobs", "r.squared")` (or the fit statistics that suit the model), `fmt = 2`, and a `notes` line that names the outcome and the kind of standard errors.
- For logistic and count models, add `exponentiate = TRUE` so the table shows odds ratios or rate ratios, `statistic = "conf.int"` so each one has a confidence interval under it (an interval for a ratio is not symmetric, so a standard error is the wrong thing to print), and `coef_omit = "Intercept"`. The note has to say that the entries are odds ratios or rate ratios, and name the reference category or the exposure. A reader cannot tell from the numbers.
- Every page that prints a `modelsummary()` table sets `options(modelsummary_format_numeric_html = "plain")` in its hidden setup chunk. Without it the HTML table writes negative numbers with a Unicode minus sign, and the voice check stops the build. Slide decks get the option from `R/setup.R`.

## Prose and lists

- Never write a meaningful number as a Markdown ordered-list marker. Markdown renumbers ordered lists from the first item. If the number is information (an exercise number, a step ID), write it as text in a bulleted list.

## Code style

- tidyverse style; native pipe `|>`, never `%>%`
- Hash-pipe chunk options only; every chunk gets a `#| label:`
- One setup chunk per document: `library(tidyverse)` first, then other packages in alphabetical order; never `require()`; never a `library()` call mid-document
- `set.seed(816)` in every document with randomness
- No `setwd()`, no absolute paths
- Data ships as CSV
- Slow model fits are cached (`_fits/`, gitignored) or precomputed by a build script. Census pulls and large downloads happen in a build script under `R/`, never at render time. No API key appears in any file in this repo.

## Privacy: this repository is public

Since December 13, 2026 anyone can read every tracked file and its history. No answer to graded work, no code that works one out, no result from a key, nothing about what an exam asks, and no build status or open decision goes into a tracked file or a commit message. A hidden chunk hides its code only in the built page, so a check on a Your Turn answer goes in the lab's key and not in the lab. The full rule is at the top of `PROJECT_NOTES.md`.

## Privacy: answer keys and exams

Three layers keep keys off the public site:

1. `_quarto.yml` render exclusion: `!_private/`
2. Underscore-prefixed directory (Quarto skips it when copying resources)
3. `.gitignore` excludes `_private/`. The `_private` symlink itself is committed; the files it points to live in `../crju816-private/`, outside the repo.

Render a key from inside the private folder, not through the `_private` symlink: `cd ../crju816-private/keys && quarto render regression-hw-key.qmd`. Rendering through the symlink writes the file and then stops with a cleanup error. Because a key renders outside the project, its front matter sets `execute: warning: false` and `message: false` itself, and it loads data with the relative path `../../crju816-site.nosync/data/<file>.csv`.

A key is one self-contained HTML file (`embed-resources: true`), so its render fetches a script and a stylesheet for `modelsummary()` tables, and a math script, from the web. Whether a render may do that is Scott's decision (item 45 in the private notes). Until he decides, render a key with the network blocked. The render then prints "Could not fetch resource" warnings, which are expected, and no other warning is acceptable:

```bash
sandbox-exec -p '(version 1)(allow default)(deny network*)' quarto render regression-hw-key.qmd
```

**Instructor keys and student copies.** The rules for both are in the private notes, under "Rules for instructor keys and student copies". Neither kind goes on the site or into this repository.

`publish.sh` checks the built site for key files and stops if it finds one. Do not name a chunk or file `key-*` in a public page.

## Privacy: student work and articles

- Student work never enters this repo or the site.
- Article PDFs go on Canvas, never on the site. The site links to the publisher page or DOI.

## Publishing

- Weekly loop: edit, `quarto preview`, commit, push, `./publish.sh`. Never `quarto publish` directly.
- Source of truth is `main`. The built site lives on `gh-pages`. Never edit `gh-pages` by hand.
- `_freeze/` is committed so slow chunks do not re-run.
- Every publish needs Scott's go-ahead at the time.

## Two computers

Scott works on this course from two Macs, and everything has to work from either one.

- The site moves through GitHub only (`smourtgos/crju816`). Its folder keeps the `.nosync` name so iCloud does not sync it.
- `../crju816-private/` (keys, exams, notes, raw data) and the notes in the folder above this one move through iCloud. `_private` and `data-raw` are committed links into that folder.
- `git pull` before any work. Commit and push before the session ends. Never leave uncommitted or unpushed work.
- No absolute path that names a user folder goes into any file. The two Macs have different user names. Write `~/Documents/...` in notes, and relative paths in code.
- Claude's memory is per machine. A rule or fact that a later session needs goes into the private notes (`../crju816-private/PROJECT_NOTES.md`) or `../CLAUDE.md`. It goes into this file or `PROJECT_NOTES.md` here only if it is about how the site is built and is safe for anyone to read.
- Before Scott pauses or switches computers: update the private notes thoroughly, render, commit, push.

The one-time setup for a Mac that does not have the site yet is in `../PROJECT_NOTES.md`.

## CRJU 705

`~/Documents/Teaching/USC/2026/Fall/` is reference only. Copy from it. Never write to it.
