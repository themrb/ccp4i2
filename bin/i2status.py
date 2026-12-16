"""
Read-only view of a CCP4i2 database from the command line.

Meant to be used alongside an open CCP4i2 window: it shows what is in a
project (including jobs started from the window a moment ago), so a script or
an assistant in Terminal can see the current state and then start the next
step with i2run. It only reads; it never writes to the database.

    ccp4-python i2status.py projects
    ccp4-python i2status.py jobs    PROJECT [--last N] [--all]
    ccp4-python i2status.py files   PROJECT JOBNUMBER
    ccp4-python i2status.py watch   PROJECT [--seconds S]
    ccp4-python i2status.py progress PROJECT [--last N]

projects  list projects, most recently used first
jobs      list jobs in a project (top-level jobs unless --all)
files     list the input and output files of one job, with full paths
watch     print a line whenever a job in the project is created or changes
          status, until interrupted (or for S seconds)
progress  list the jobs that recorded R-factors (refinement, molecular
          replacement), with the change in R-free from one to the next

Starting a step that appears in the open window (it polls the database once a
second) uses the existing i2run command with the same project name, e.g.

    i2run prosmart_refmac --projectName PROJECT \\
        --XYZIN fileUse=-1.XYZOUT --F_SIGF fileUse=3.HKLOUT --NCYCLES 10

where fileUse=JOB.PARAM takes a file from job number JOB (negative numbers
count back from the newest job).

Uses only the Python standard library.
"""

import argparse
import os
import sqlite3
import sys
import time

STATUS = ['Unknown', 'Pending', 'Queued', 'Running', 'Interrupted', 'Failed', 'Finished',
          'Running remotely', 'File holder', 'To delete', 'Unsatisfactory']


def defaultDatabase():
    home = os.environ.get('CCP4_LOCAL_DOTDIR') or os.path.expanduser('~')
    return os.path.join(home, '.CCP4I2', 'db', 'database.sqlite')


def connect(path):
    if not os.path.isfile(path):
        sys.exit('No database at %s (use --db to say where it is)' % path)
    connection = sqlite3.connect('file:%s?mode=ro' % path.replace('?', '%3f').replace('#', '%23'), uri=True, timeout=10)
    connection.row_factory = sqlite3.Row
    return connection


def when(stamp):
    if not stamp:
        return '-'
    return time.strftime('%Y-%m-%d %H:%M:%S', time.localtime(float(stamp)))


def statusText(code):
    try:
        return STATUS[int(code)]
    except (TypeError, ValueError, IndexError):
        return str(code)


def numberKey(jobNumber):
    key = []
    for part in str(jobNumber).split('.'):
        key.append(int(part) if part.isdigit() else 0)
    return key


def getProject(connection, name):
    row = connection.execute('SELECT * FROM Projects WHERE ProjectName = ?', (name,)).fetchone()
    if row is None:
        names = [r['ProjectName'] for r in connection.execute('SELECT ProjectName FROM Projects ORDER BY ProjectName')]
        sys.exit('No project called %s. Projects: %s' % (name, ', '.join(names) or 'none'))
    return row


def jobDirectory(project, jobNumber):
    parts = ['job_' + part for part in str(jobNumber).split('.')]
    return os.path.join(project['ProjectDirectory'] or '', 'CCP4_JOBS', *parts)


def listProjects(connection):
    rows = connection.execute('SELECT ProjectName, ProjectDirectory, LastJobNumber, LastAccess, ProjectCreated FROM Projects').fetchall()
    rows.sort(key=lambda r: r['LastAccess'] or r['ProjectCreated'] or 0, reverse=True)
    for row in rows:
        print('%-30s %5s jobs  last used %s  %s' % (row['ProjectName'], row['LastJobNumber'] or 0,
                                                     when(row['LastAccess'] or row['ProjectCreated']), row['ProjectDirectory'] or ''))
    if not rows:
        print('No projects')


def jobRows(connection, project, everything=False):
    query = 'SELECT JobNumber, TaskName, Status, JobTitle, CreationTime, FinishTime, ParentJobID FROM Jobs WHERE ProjectID = ?'
    rows = connection.execute(query, (project['ProjectID'],)).fetchall()
    if not everything:
        rows = [row for row in rows if row['ParentJobID'] is None]
    rows.sort(key=lambda row: numberKey(row['JobNumber']))
    return rows


def formatJob(row):
    return '%-8s %-26s %-14s %s  %s' % (row['JobNumber'], row['TaskName'], statusText(row['Status']),
                                        when(row['FinishTime'] or row['CreationTime']), row['JobTitle'] or '')


def listJobs(connection, projectName, last=None, everything=False):
    project = getProject(connection, projectName)
    rows = jobRows(connection, project, everything)
    if last:
        rows = rows[-last:]
    for row in rows:
        print(formatJob(row))
    if not rows:
        print('No jobs')


def listFiles(connection, projectName, jobNumber):
    project = getProject(connection, projectName)
    job = connection.execute('SELECT * FROM Jobs WHERE ProjectID = ? AND JobNumber = ?', (project['ProjectID'], str(jobNumber))).fetchone()
    if job is None:
        sys.exit('No job %s in project %s' % (jobNumber, projectName))
    print(formatJob(job))
    print('folder: ' + jobDirectory(project, job['JobNumber']))
    made = connection.execute('SELECT * FROM Files WHERE JobID = ? AND (PathFlag IS NULL OR PathFlag != 2) ORDER BY JobParamName', (job['JobID'],)).fetchall()
    print('\noutput files:')
    for row in made:
        print('  %-22s %s' % (row['JobParamName'] or '?', filePath(connection, project, row)))
        if row['Annotation']:
            print('  %-22s   %s' % ('', row['Annotation']))
    if not made:
        print('  none')
    used = connection.execute('SELECT Files.*, FileUses.JobParamName AS UsedAs FROM FileUses JOIN Files ON Files.FileID = FileUses.FileID '
                              'WHERE FileUses.JobID = ? AND FileUses.RoleID = 1 ORDER BY FileUses.JobParamName', (job['JobID'],)).fetchall()
    print('\ninput files:')
    for row in used:
        print('  %-22s %s' % (row['UsedAs'] or '?', filePath(connection, project, row)))
    if not used:
        print('  none')


def filePath(connection, project, fileRow):
    # PathFlag 2 marks a file kept in the project's imported-files folder
    if fileRow['PathFlag'] == 2:
        return os.path.join(project['ProjectDirectory'] or '', 'CCP4_IMPORTED_FILES', fileRow['Filename'])
    owner = connection.execute('SELECT JobNumber FROM Jobs WHERE JobID = ?', (fileRow['JobID'],)).fetchone()
    if owner is None:
        return fileRow['Filename']
    return os.path.join(jobDirectory(project, owner['JobNumber']), fileRow['Filename'])


def progress(connection, projectName, last=None):
    project = getProject(connection, projectName)
    try:
        rows = connection.execute(
            'SELECT Jobs.JobNumber, Jobs.TaskName, Jobs.Status, Jobs.FinishTime, Jobs.CreationTime, KeyTypes.KeyTypeName, JobKeyValues.Value '
            'FROM JobKeyValues JOIN Jobs ON Jobs.JobID = JobKeyValues.JobID JOIN KeyTypes ON KeyTypes.KeyTypeID = JobKeyValues.KeyTypeID '
            "WHERE Jobs.ProjectID = ? AND Jobs.ParentJobID IS NULL AND KeyTypes.KeyTypeName IN ('RFactor', 'RFree')",
            (project['ProjectID'],)).fetchall()
    except sqlite3.OperationalError as e:
        sys.exit('This database does not hold R-factors in the expected tables (%s)' % e)
    jobs = {}
    for row in rows:
        job = jobs.setdefault(row['JobNumber'], {'number': row['JobNumber'], 'task': row['TaskName'], 'status': row['Status'],
                                                 'when': row['FinishTime'] or row['CreationTime']})
        job[row['KeyTypeName']] = row['Value']
    ordered = sorted(jobs.values(), key=lambda job: numberKey(job['number']))
    if last:
        ordered = ordered[-last:]
    if not ordered:
        print('No job in this project has recorded R-factors yet')
        return
    print('%-6s %-18s %-12s %7s %7s %7s %9s  %s' % ('job', 'task', 'status', 'R', 'R-free', 'gap', 'R-free', 'finished'))
    print('%-6s %-18s %-12s %7s %7s %7s %9s' % ('', '', '', '', '', '', 'change'))
    previous = None
    for job in ordered:
        r, rfree = job.get('RFactor'), job.get('RFree')
        gap = '%.3f' % (rfree - r) if r is not None and rfree is not None else '-'
        change = '%+.3f' % (rfree - previous) if rfree is not None and previous is not None else '-'
        print('%-6s %-18s %-12s %7s %7s %7s %9s  %s' % (job['number'], job['task'][:18], statusText(job['status']),
                                                       '%.3f' % r if r is not None else '-',
                                                       '%.3f' % rfree if rfree is not None else '-', gap, change, when(job['when'])))
        if rfree is not None:
            previous = rfree
    best = [job for job in ordered if job.get('RFree') is not None]
    if best:
        lowest = min(best, key=lambda job: job['RFree'])
        print('Lowest R-free: %.3f in job %s' % (lowest['RFree'], lowest['number']))


def watch(connection, projectName, seconds=None, interval=1.0, out=sys.stdout):
    project = getProject(connection, projectName)
    seen = dict((row['JobNumber'], row['Status']) for row in jobRows(connection, project))
    print('Watching %s (%d jobs so far). Ctrl-C to stop.' % (projectName, len(seen)), file=out)
    out.flush()
    started = time.time()
    try:
        while seconds is None or time.time() - started < seconds:
            time.sleep(interval)
            for row in jobRows(connection, project):
                if seen.get(row['JobNumber']) != row['Status']:
                    label = 'new    ' if row['JobNumber'] not in seen else 'changed'
                    seen[row['JobNumber']] = row['Status']
                    print(label + ' ' + formatJob(row), file=out)
                    out.flush()
    except KeyboardInterrupt:
        pass


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--db', default=None, help='database file (default: the one the CCP4i2 window uses)')
    commands = parser.add_subparsers(dest='command', required=True)
    commands.add_parser('projects')
    jobs = commands.add_parser('jobs')
    jobs.add_argument('project')
    jobs.add_argument('--last', type=int, default=None)
    jobs.add_argument('--all', action='store_true', help='include sub-jobs')
    files = commands.add_parser('files')
    files.add_argument('project')
    files.add_argument('jobnumber')
    watcher = commands.add_parser('watch')
    watcher.add_argument('project')
    watcher.add_argument('--seconds', type=float, default=None)
    progressParser = commands.add_parser('progress')
    progressParser.add_argument('project')
    progressParser.add_argument('--last', type=int, default=None)
    args = parser.parse_args(argv)

    connection = connect(args.db or defaultDatabase())
    if args.command == 'projects':
        listProjects(connection)
    elif args.command == 'jobs':
        listJobs(connection, args.project, last=args.last, everything=args.all)
    elif args.command == 'files':
        listFiles(connection, args.project, args.jobnumber)
    elif args.command == 'progress':
        progress(connection, args.project, last=args.last)
    elif args.command == 'watch':
        watch(connection, args.project, seconds=args.seconds)
    return 0


if __name__ == '__main__':
    sys.exit(main())
