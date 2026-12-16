# Working on this copy of CCP4i2

This is CCP4i2 (the graphical front end of the CCP4 crystallography suite,
Python 3 with PySide2/Qt 5) with fixes on top; `FIXES.md` lists them and the
Terminal commands. On this machine CCP4 runs straight from this folder
(`~/ccp4i2-fixes` is a shortcut to it), so an edit is live the next time
CCP4i2 starts. Running jobs keep the code they started with.

## Ground rules

- Check with the user before changing anything outside this folder. Do not
  edit the project database (`~/.CCP4I2/db/database.sqlite`) or files in a
  project's `CCP4_JOBS` folder; read them freely. The user's projects are
  research data.
- One change at a time; say what you changed and how to see it. `git diff`
  shows every edit; `git stash` or `git checkout -- <file>` takes one back.
- Whole-copy safety net: `bash ~/ccp4i2-fixes/bin/install-fixes.sh undo`
  puts the original CCP4i2 back and keeps this folder.
- `bash ~/ccp4i2-fixes/bin/install-fixes.sh update` fetches newer fixes. It
  does not overwrite local edits; if it cannot merge it says so.
- Before the user updates CCP4 itself: `undo` first, install again after.

## Set up a Terminal

    source /Applications/ccp4-*/bin/ccp4.setup-sh     # use the real folder name
    cd ~/ccp4i2-fixes

`ccp4-python` is CCP4's Python (gemmi, PySide2 and the crystallography
libraries are there). A quick syntax check after an edit:
`ccp4-python -m py_compile path/to/file.py`.

## Where things are

- A task is `wrappers/<name>/script/` or `pipelines/<name>/script/`:
  `<name>.py` runs it (a `CPluginScript`; read `core/CCP4PluginScript.py`
  `process` → `makeCommandAndScript` → `startProcess` → `postProcess` →
  `processOutputFiles`), `<name>_gui.py` draws the input page,
  `<name>_report.py` draws the report, `<name>.def.xml` lists parameters.
- The user's usual tasks: `aimless_pipe` (with `pointless`, `aimless`),
  `phaser_pipeline` / `phaser_simple`, `coot1`, `prosmart_refmac` (which runs
  the task named `refmac`, whose files are in `wrappers/refmac_i2/script/`:
  `refmac_i2.py`, `refmac.def.xml`, `refmac_report.py`; the program is
  `refmacat`, Servalcat driving Refmac5). File names do not always follow
  the pattern: the Aimless input page is `CTaskaimless_pipe.py`.
- Task list: `core/CCP4TaskManager.py` and the cache `core/CachedLookups.json`.
- Job on disk: `<project>/CCP4_JOBS/job_<n>/` with `input_params.xml`,
  `params.xml`, `program.xml` (what the report is drawn from), `log.txt`,
  `log_err.txt`, `diagnostic.xml`, `report.html`; sub-jobs in `job_<m>/`.
- Project database: read it with `bin/i2status.py` (see `FIXES.md`).

## Seeing what went wrong

1. A job failed: read that job's `diagnostic.xml`, `log.txt` and `log_err.txt`
   (and the same in its sub-job folders). The traceback names the file.
2. Something in the window misbehaves: start CCP4i2 with
   `bash bin/i2debug.sh`, reproduce it, quit, and read the file it names in
   `~/ccp4i2-debug/`. Python errors in the window appear there.
3. A report page is blank, or graphs appear and then vanish: see below.

## Report pages that do not draw (graphs vanish, blank report)

Reports are web pages shown in Qt WebEngine (`qtgui/CCP4WebView.py`,
`qtgui/CCP4ProjectViewer.py` class `CReportView`); graphs are drawn by
JavaScript in `docs/report_files/0.1.0/` (`mosflmApp.js`, `ccp4Graphing.js`,
jQuery Flot) from data fetched from CCP4i2's own local web server
(`qtcore/CCP4HTTPServerThread.py`). A known problem on macOS: the graphics in a
Refmac report can appear for a moment and then vanish for the rest of the
session. The cause was not found. Work through it in this order:

1. `~/.CCP4I2/logs/report_view.log` now records JavaScript warnings and
   errors from report pages, and every time a page's render process stops
   (`RENDER PROCESS STOPPED`). Reproduce, then read it.
   - `RENDER PROCESS STOPPED` lines: the page's drawing process crashed. The
     page is reloaded automatically up to twice a minute. Try
     `bash bin/i2debug.sh --no-gpu`; if graphs then stay, the graphics path
     is the cause, and the flag can be made permanent (ask the user first).
   - JavaScript errors: they name the file and line under
     `docs/report_files/0.1.0/`.
   - Nothing logged: go to step 2.
2. `bash bin/i2debug.sh --inspect`, open `http://localhost:9222` in Chrome,
   pick the report page, and watch the Console and Network tabs while the
   graphs disappear. A failed request for graph data points at the local web
   server; an element being removed points at a page reload
   (`CReportView.showOutput` / `reloadReportData` in `mosflmApp.js`).
3. Check whether it happens for a finished job opened fresh, only while a job
   is running, or only at the moment a job finishes. The running report is
   redrawn from `program.xml` as it grows; the final report replaces it.
4. The job folder's `report.html` can be opened in a normal browser, but only
   while CCP4i2 is running: the page loads its scripts and data from
   CCP4i2's local web server (`http://127.0.0.1:<port>/...`, the port is in
   the page source and can change between sessions). If the graphs draw
   there, the data is fine and the fault is in the embedded view.

## Coot built from source (`bin/build-coot.sh`)

`bash bin/build-coot.sh` builds the current Coot 1 into `~/coot-build` from
the git working copy `~/coot-src`, with libraries from Homebrew. The Coot 1
task (`wrappers/coot1/script/coot1.py`, `coot1Candidates`) tries
`~/coot-build/bin/coot-1` first. `rebuild` after editing the source, `undo`
to go back to CCP4's Coot, `check` to look only.

The script was written on Linux from Homebrew's recipe and had not been run
on a Mac when it was written, so expect to fix it on first use. When a step
fails: the full output is in `~/coot-build/logs/`; compare the script's steps
with `brew cat brewsci/bio/coot`, which is the maintained recipe for the same
build (libraries, configure options, the two corrections to `configure`, the
environment the launcher sets). A Coot that builds but will not start is
usually a library or Python path in the launcher, `~/coot-build/bin/coot-1`
(kept as `coot-1.new` when the start test fails).

## Sending a problem back

Useful to include: `bash ~/ccp4i2-fixes/bin/install-fixes.sh check` output,
`git -C ~/ccp4i2-fixes log -1 --oneline`, `git -C ~/ccp4i2-fixes diff`,
the job folder's `diagnostic.xml` and `log.txt`, and for report problems
`~/.CCP4I2/logs/report_view.log` and the `~/ccp4i2-debug/` session file.
Leave out the user's data files unless they say to include them.
