# CRJU 816 Site Notes

CRJU 816, Applied Quantitative Data Analysis. PhD course, University of South Carolina, Spring 2027, taught by Scott Mourtgos. Everything is in R. This repository is the source of the course site, <https://smourtgos.github.io/crju816/>.

Read `CONVENTIONS.md` before editing any course file.

## This repository is public

Anyone can read every tracked file here and every earlier version of it. That includes students. The course is set up the way CRJU 705 is: the source of the site and the built site are public, and everything students should not read is in a private folder that never enters git.

Never put any of these in a tracked file, in a chunk of a page, or in a commit message:

- an answer to a homework question, a lab task, or an exam question, or code that works one out
- a result from a key
- what the midterm asks
- the status of the build, an open decision, or the record of a build

All of that goes in the private notes, `../crju816-private/PROJECT_NOTES.md`.

A hidden chunk (`#| include: false`) hides its code only in the built page. The code is public in the source. A hidden chunk may compute the numbers that the page's own text uses, and it may check statements the page makes about its data. It may not work a Your Turn task or a homework question. A check that a task still has the answer it was written for goes in that lab's key.

Before every commit, read `git diff --cached` against the list above.

The history of this repository starts on December 13, 2026. A clone made before that date holds an earlier history. That history must never be pushed here and never be merged with this one. Reset such a clone the way `../PROJECT_NOTES.md` says.

## For a session starting work

1. Open `../PROJECT_NOTES.md` (the folder notes, one folder up, synced through iCloud) and do the check at its top. It says whether this Mac has been set up.
2. Run `git pull` here.
3. Read `../crju816-private/PROJECT_NOTES.md` for the status and the open decisions, and `CONVENTIONS.md` for the rules every file follows.

## Where everything lives

| What | Where | How it moves between the two Macs |
|:--|:--|:--|
| Source of the site | this repository, branch `main` (`smourtgos/crju816` on GitHub) | GitHub |
| Built site | branch `gh-pages`, written only by `./publish.sh` | GitHub |
| Keys, exams, private notes, raw data | `../crju816-private/` | iCloud |
| Folder notes and standing rules | `../PROJECT_NOTES.md` and `../CLAUDE.md` | iCloud |

In this repository:

- `sessions/`, `slides/`, `labs/`, `homework/`: one file per session in each, named by the session's slug.
- `index.qmd`, `syllabus.qmd`, `schedule.qmd`, `project.qmd`, `resources.qmd`, `start-here.qmd`, `worksheet.qmd`: the other pages.
- `_course/schedule.yml` and `_course/calendar.yml`: the session list and the dates. `R/build-course.R` turns them into the navbar, the schedule table, and every session number and date on the site.
- `data/`: every data file students load. The Resources page describes them.
- `R/`: the scripts that built the data files, plus `build-course.R` and `setup.R`.
- `tools/`: the voice check, its rules, and the slide overflow audit.
- `_freeze/`: Quarto's stored results, so unchanged pages do not run again. Committed.
- `_private` and `data-raw`: links into `../crju816-private/`. The links are committed. The files behind them are not in git, and the render skips them.
- `_site/` (the built site) and `_fits/` (cached results of slow computations) are not in git. `quarto render` rebuilds the first. Each page that reads a cached result computes it again if it is absent.

## Working from two computers

Scott works on this course from two Macs with different user names, and everything has to work from either one.

- This repository moves through GitHub only. Its folder keeps the `.nosync` name so that iCloud leaves it alone.
- `../crju816-private/` and the two files in the folder above move through iCloud.
- Run `git pull` before any work. Commit and push before the session ends.
- GitHub refuses a forced push to `main` and refuses a merge commit on `main`. The rule was added on December 13, 2026 and both refusals were tested that day. Each clone sets `git config pull.ff only`, so a pull that would need a merge stops and says so. If that happens, use `git pull --rebase`. The rule does not cover `gh-pages`, so `./publish.sh` works as before.
- No absolute path that names a user folder goes into any file.
- The two Macs do not have the same package versions. The record is in the private notes. Read it before running any page's code again on either Mac.

## Checks to run after any change

Run these from this folder unless a line says otherwise.

- `quarto render` must exit 0 with no ERROR or WARN lines. It runs the schedule generator and the voice check before the render and the voice check on the built site after it.
- `Rscript tools/lint-voice.R --selftest` confirms the voice check itself still catches each kind of violation.
- `Rscript tools/lint-voice.R _private/keys/*.qmd _private/keys-student/*.qmd _private/exams/*.qmd _private/exams/*.R` checks the private files, which the render does not.
- After a change to a lab or homework, render its keys from `../crju816-private/keys/`, as `CONVENTIONS.md` shows. Each lab key stops if an object it rebuilds no longer matches the lab.
- After a change to the exam, the study guide, or any data file the exam loads, render the exam key from `../crju816-private/exams/`. It stops if they disagree.
- After a change to a slide deck: open the rendered deck in a browser and paste `tools/audit-slide-overflow.js` into the console. The decks load their math script from the web, so the browser has to be online for a slide with an equation to be measured as students see it.
- Nothing private in the built site: `find _site -iname "*key*" -o -iname "*exam*" -o -path "*_fits*" -o -path "*data-raw*"` should print nothing.
- After any render, `git status --short` must print nothing new, and `find . -type d -name "*_cache" -not -path "./.quarto/*"` must print nothing.
- Never run `quarto render <page> --cache-refresh` on a page of the site. It leaves a knitr cache folder, `<page>_cache/`, beside the page. Git ignores that folder, so it does not show in `git status`. While it is there, Quarto stores the page's result with an empty list of figure folders (`"supporting": []` in the page's file under `_freeze/`) and leaves a `<page>_files/` folder beside the source on every later render, and `publish.sh` stops at its step 4. The fix is to delete the `_cache` and `_files` folders beside the page and render the page the ordinary way.
- A data file rebuilt with `--refresh` changes the counts. The pages have checks that stop the render when a typed statement no longer holds. Do not refresh a data file without a reason.
- Nothing changed in CRJU 705: `git status --short` in `~/Documents/Teaching/USC/2026/Fall/crju705-site.nosync` should print nothing.

## Publishing

Publishing is `./publish.sh` and nothing else, and only on Scott's go-ahead at the time. Never run `quarto publish` directly. Run `./publish.sh --dry-run` first when anything about the build has changed.

The script stops unless the voice check passes and the repository is clean and matches GitHub. It then deletes `_site`, renders the whole site, stops if the render changed a tracked file, checks the built site for private files, pushes it to `gh-pages`, and deletes from `gh-pages` whatever the build no longer produces. GitHub Pages serves the `gh-pages` branch. A deploy takes a minute or two after the push.

The script needs a clean, pushed tree. So a notes commit goes in before or after a publish, not during one.

### First publish

The site was first published on December 13, 2026. What that showed:

- **Quarto asks a question on a first publish.** When GitHub has no `gh-pages` branch, Quarto 1.7.32 asks "Publish site to ... using gh-pages? (Y/n)" even with `--no-prompt`. With no terminal attached it repeats the question without end. `publish.sh` creates the branch itself in that case, so the question is never asked.
- **A Free GitHub account serves Pages only from a public repository.** Pages is turned on once for a repository: `gh api -X POST repos/smourtgos/crju816/pages -f 'source[branch]=gh-pages' -f 'source[path]=/'`.
- **Quarto's line "Published to ..." means the push worked.** It does not mean GitHub serves the pages. Check the live site: the home page loads, one data file loads, and `/_private/` returns 404.
