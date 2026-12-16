"""
Start a prepared (Pending) CCP4i2 job from the command line.

    ccp4-python i2trigger.py PROJECT JOBNUMBER [--wait]

The job is marked Queued. An open CCP4i2 window checks for queued jobs about
once a second and runs them itself, exactly as if Run had been pressed there,
so the job list and report in the window stay live. If no CCP4i2 window is
open, nothing will run the job; this command says so after a short wait.

Meant for jobs prepared from the command line with "i2run ... --prefill",
which saves the values and records the input files. A job filled in by hand
in the window should be started with its own Run button: Run also saves what
is on screen and records the input files, which this command does not do.

--wait   stay until the job ends and print how it ended.

This changes one value in the database: the status of that one job, and only
if it is currently Pending. Uses only the Python standard library.
"""

import argparse
import os
import sqlite3
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import i2status

PENDING, QUEUED, RUNNING = 1, 2, 3
ENDED = (4, 5, 6, 10)  # Interrupted, Failed, Finished, Unsatisfactory


def queueJob(path, projectName, jobNumber):
    """Mark a Pending job Queued. Returns the job id."""
    if not os.path.isfile(path):
        sys.exit('No database at %s (use --db to say where it is)' % path)
    connection = sqlite3.connect(path, timeout=10)
    connection.row_factory = sqlite3.Row
    try:
        project = i2status.getProject(connection, projectName)
        job = connection.execute('SELECT JobID, Status, TaskName FROM Jobs WHERE ProjectID = ? AND JobNumber = ?',
                                 (project['ProjectID'], str(jobNumber))).fetchone()
        if job is None:
            sys.exit('No job %s in project %s' % (jobNumber, projectName))
        if job['Status'] != PENDING:
            sys.exit('Job %s is %s, not Pending, so it was not started' % (jobNumber, i2status.statusText(job['Status'])))
        changed = connection.execute('UPDATE Jobs SET Status = ? WHERE JobID = ? AND Status = ?',
                                     (QUEUED, job['JobID'], PENDING)).rowcount
        connection.commit()
        if changed != 1:
            sys.exit('Job %s changed status before it could be queued' % jobNumber)
        print('Queued job %s (%s) in project %s' % (jobNumber, job['TaskName'], projectName))
        return job['JobID']
    finally:
        connection.close()


def waitForJob(path, jobId, patience=20.0, interval=1.0, limit=None):
    """Follow a queued job until it ends. Returns the final status code (or the last seen)."""
    connection = i2status.connect(path)
    started = time.time()
    last = None
    warned = False
    while True:
        row = connection.execute('SELECT Status FROM Jobs WHERE JobID = ?', (jobId,)).fetchone()
        if row is None:
            print('The job is no longer in the database (deleted)')
            return last
        status = row['Status']
        if status != last:
            print(i2status.statusText(status))
            sys.stdout.flush()
            last = status
        if status in ENDED:
            return status
        if status == QUEUED and not warned and time.time() - started > patience:
            print('Still queued after %d seconds: is a CCP4i2 window open? Only an open window runs queued jobs.' % patience)
            sys.stdout.flush()
            warned = True
        if limit is not None and time.time() - started > limit:
            return status
        time.sleep(interval)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--db', default=None, help='database file (default: the one the CCP4i2 window uses)')
    parser.add_argument('project')
    parser.add_argument('jobnumber')
    parser.add_argument('--wait', action='store_true')
    args = parser.parse_args(argv)
    path = args.db or i2status.defaultDatabase()
    jobId = queueJob(path, args.project, args.jobnumber)
    if args.wait:
        status = waitForJob(path, jobId)
        return 0 if status == 6 else 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
