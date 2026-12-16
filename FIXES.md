# Fixes and additions in this copy of CCP4i2

This is CCP4i2 with fixes for a data reduction, molecular replacement, model
building and refinement workflow (Aimless, Phaser, Coot 1, Refmac), plus a few
additions for antibody Fab complexes and for driving CCP4i2 from Terminal.
It is installed with `bin/install-fixes.sh` and removed with
`bash ~/ccp4i2-fixes/bin/install-fixes.sh undo`.

None of the changes to the CCP4i2 screens had been run inside CCP4 when this
was written. The stand-alone tools below were run on published structures.
If something behaves oddly, `undo` puts the original back.

## If you are an assistant working on this machine

- The working copy is `~/ccp4i2-fixes` (a git checkout; CCP4i2 runs from it).
  A change to a `.py` file is live the next time CCP4i2 starts.
- Set up a Terminal first: `source /Applications/ccp4-*/bin/ccp4.setup-sh`
  (use the real folder name), then use `ccp4-python`.
- Each task lives in `wrappers/<name>/script/` or `pipelines/<name>/script/`:
  `<name>.py` runs it, `<name>_gui.py` draws its page, `<name>_report.py`
  draws its report, `<name>.def.xml` lists its parameters.
- A job's folder is `<project folder>/CCP4_JOBS/job_<n>/`; `log.txt` and
  `diagnostic.xml` there say what happened. Sub-jobs are in `job_<n>/job_<m>/`.
- Before a CCP4 update, run `undo`; install again afterwards.
- To send a problem back: the job folder's `log.txt`, `diagnostic.xml`, and the
  output of `bash ~/ccp4i2-fixes/bin/install-fixes.sh check`.

## Driving CCP4i2 from Terminal while its window is open

All three work beside an open CCP4i2 window, which checks the project database
about once a second.

    ccp4-python ~/ccp4i2-fixes/bin/i2status.py projects
    ccp4-python ~/ccp4i2-fixes/bin/i2status.py jobs    PROJECT [--last N]
    ccp4-python ~/ccp4i2-fixes/bin/i2status.py files   PROJECT JOBNUMBER
    ccp4-python ~/ccp4i2-fixes/bin/i2status.py watch   PROJECT
    ccp4-python ~/ccp4i2-fixes/bin/i2status.py progress PROJECT [--last N]

`progress` lists the jobs that recorded R-factors with the change in R-free
from one to the next, which shows at a glance when a round made things worse.
`i2status` only reads. To prepare a job for the user to check, without
running it (it appears in the job list after about five seconds):

    i2run prosmart_refmac --projectName PROJECT --prefill \
        --XYZIN fileUse=-1.XYZOUT --F_SIGF fileUse=3.HKLOUT \
        --FREERFLAG fileUse=3.FREEROUT --NCYCLES 10

Here job 3 is the data reduction job: `HKLOUT` is its merged data and
`FREEROUT` its free-R set. Leave `--FREERFLAG` out and the job runs but
reports no R-free. `i2run` is CCP4's own launcher (on the PATH after the
`ccp4.setup-sh` line) and runs this copy; do not use the `i2run` inside
`~/ccp4i2-fixes/bin`. A project name with a space in it does not survive
`i2run`.

`fileUse=JOB.PARAM` takes a file from job number JOB; negative numbers count
back from the newest job. `i2run TASK --help` lists a task's parameters.
Without `--prefill`, `i2run` runs the job straight away. To start a prefilled
job (the open window runs it, as if Run had been pressed):

    ccp4-python ~/ccp4i2-fixes/bin/i2trigger.py PROJECT JOBNUMBER --wait

A job the user filled in by hand should be started with its own Run button.

## Stand-alone tools (work without installing anything)

    ccp4-python utils/refine_checks.py model.pdb [dictionary.cif ...]
    ccp4-python utils/fab_domains.py check  model.pdb
    ccp4-python utils/fab_domains.py split  fab_model.pdb
    ccp4-python utils/fab_domains.py groups solved_model.pdb

`refine_checks` reports metal ions with no LINK record, residues with no
geometry dictionary, atoms at zero occupancy and chain names longer than one
character. `fab_domains` finds antibody Fabs and the elbow between the
variable and constant halves; `split` writes the two halves as separate
search models; `groups` prints rigid body groups.

## What is different in the screens

Coot 1
- Found even when `coot-1` is not on the PATH; the job log prints where it
  looked. A launcher that points at a missing file is skipped.
- Tick box "Show symmetry-related molecules when Coot opens" (on).
- Every model saved in the session is registered, newest first; saves made
  before a crash are kept and the job is not marked failed.
- The report lists what was registered, or says nothing was saved.
- Coot's automatic backups (one before each change) are kept in the job
  folder (`coot-backup/`). If changes were made after the last save, or
  nothing was saved, or Coot crashed, the newest backup is registered as an
  extra output, `recovered-from-coot-backup`, listed last and labelled. The
  Coot that CCP4 9 ships closes without asking about unsaved changes.
- Coot's "Save Mol to CCP4i2" button is switched on (Coot 1.1.12 and later)
  and what it saves is picked up. Ctrl-S also saves into the job. File >
  Save Coordinates can save elsewhere, where CCP4i2 does not look.
- A newer Coot, built on your Mac. The installer offers it as its second
  part and walks through it, asking before each step (Apple's command line
  tools, Homebrew, then the build); to run it on its own:
  `bash ~/ccp4i2-fixes/bin/build-coot.sh` (add ` check` to look only).
  Homebrew supplies the libraries; Coot itself
  is compiled from `~/coot-src`, a git working copy that can be edited, into
  `~/coot-build`. The Coot 1 task uses it when it is there (the job's log
  names the Coot it started). `... rebuild` after an edit; `... undo` goes
  back to CCP4's Coot. CCP4 itself is not touched. Not yet run on a Mac.
- If Coot 1 hangs the first time it is opened after logging in (reported on
  macOS Tahoe with the Coot in CCP4 9), force-quit it and open it again.

Phaser
- New task "Split an antibody Fab at the elbow" (bioinformatics list) writes variable and
  constant halves to use as two search models.
- A notice in the report when a whole Fab was used as one search model.
- A run with no solution ends as "unsatisfactory" instead of crashing.
- A low resolution limit given alone is no longer sent as a high-resolution cut.

Refmac
- "Notes on the input model" at the top of the report (the `refine_checks`
  items above).
- Restraints tab, under "Advanced Options": "Add LINK records for metal ions
  that have none, so that they are restrained" (on; hidden when "Detect and
  apply covalent linkages" is ticked). Metal ions with no LINK record are
  otherwise refined without distance restraints. Ions that have lost only
  some of their links get the missing ones back (Coot can drop part of them
  when a neighbouring residue is deleted), and LINK records left pointing at
  a deleted atom are left out. The note names each ion. Untick to stop it.
- Parameterisation tab, rigid body: "Antibody Fabs: split each at the elbow
  into two rigid bodies automatically" makes one rigid group per Fab half
  and one per other chain; the group table is then not used.
- A failed run shows the program's own error and the end of its log.
- Custom resolution: a high limit alone works; a low limit alone is refused
  with a message.
- The TLS setting no longer overrides "Reset all B-factors at start".
- Add waters keeps the first refinement in the results.

Aimless
- A single resolution value is used as the high-resolution limit if it is
  below 10 A and as the low-resolution limit if it is 10 A or more, whichever
  box it is typed in. The log says which.
- The automatic cut keeps a low-resolution limit you typed.
- Report: resolution estimates, merging table and log links corrected.

Reports
- JavaScript errors from report pages, and a report page's drawing process
  stopping, are recorded in `~/.CCP4I2/logs/report_view.log`. A page whose
  drawing process stops is loaded again automatically.
- `bash ~/ccp4i2-fixes/bin/i2debug.sh [--no-gpu] [--inspect]` starts CCP4i2
  with its output saved, for diagnosing report pages that do not draw.
  `CLAUDE.md` has the steps.

## Known limits

- The Fab finder treats a T-cell receptor as a Fab and does not find Fabs in
  an intact antibody.
- Models whose Fab residues carry insertion codes: the cut is reported with a
  warning; check it.
- A ligand with no geometry dictionary still stops refinement: a dictionary
  has to be made from its chemistry (Make Ligand task).
