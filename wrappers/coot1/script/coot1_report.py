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
            self.addText(text='No model was saved in the job folder, so this job has no output model. In Coot, Ctrl-S (Quick Save As) or the "Save Mol to CCP4i2" button saves into the job; File > Save Coordinates can save somewhere else, where CCP4i2 does not look.')
        if names and any(name.startswith('recovered-from-coot-backup') for name in names):
            self.addText(text="Changes made in Coot after the last save (or with no save at all) were recovered from Coot's automatic backup and registered as 'recovered-from-coot-backup'. It is the model as it was just before the last change made in Coot. It is listed last, so a model you saved yourself stays the default for the next task.")
            self.append('<br/>')
        if names is None or len(names) == 0:
            pass
        elif len(names) == 1:
            self.addText(text='1 model was registered from this session: ' + names[0])
        else:
            self.addText(text='%d models were registered from this session: %s' % (len(names), ', '.join(names)))
