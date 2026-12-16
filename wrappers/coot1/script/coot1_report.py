from report.CCP4ReportParser import Report

class coot1_report(Report):
    TASKNAME = 'coot1'
    RUNNING = False
    USEPROGRAMXML = False

    def __init__(self, xmlnode=None, jobInfo={}, jobStatus=None, **kw):
        super(). __init__(xmlnode=xmlnode, jobInfo=jobInfo, **kw)
        self.addDiv(style="clear:both;")
        # Say what the session left behind: a session with no save otherwise looks like a success
        try:
            names = [str(fileInfo.get('filename', '')) for fileInfo in jobInfo['outputfiles']]
        except Exception:
            names = None
        if names is None:
            self.addText(text='Happily finished')
        elif len(names) == 0:
            self.addText(text='No model was saved in the job folder, so this job has no output model.')
        elif len(names) == 1:
            self.addText(text='1 model was registered from this session: ' + names[0])
        else:
            self.addText(text='%d models were registered from this session: %s' % (len(names), ', '.join(names)))
