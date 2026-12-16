from qtgui.CCP4TaskWidget import CTaskWidget


class split_fab_gui(CTaskWidget):

    TASKNAME = 'split_fab'
    TASKVERSION = 0.1
    TASKMODULE = 'bioinformatics'
    TASKTITLE = 'Split an antibody Fab at the elbow'
    SHORTTASKTITLE = 'Split Fab'
    DESCRIPTION = 'Cut a Fab into its variable and constant halves, to use as two separate molecular replacement search models'
    MGDISPLAYFILES = ['XYZIN', 'XYZOUT_VARIABLE', 'XYZOUT_CONSTANT']

    def __init__(self, parent):
        CTaskWidget.__init__(self, parent)

    def drawContents(self):
        self.openFolder(folderFunction='inputData', followFrom=False)
        self.createLine(['subtitle', 'Antibody Fab model'])
        self.createLine(['tip', 'Model containing a Fab (heavy and light chain)', 'widget', 'XYZIN'])
        self.createLine(['label', 'The elbow angle between the variable and constant halves of a Fab differs between antibodies, so a whole Fab is often placed badly by molecular replacement.'])
        self.createLine(['label', 'This task writes the two halves as separate models. Give both to Phaser as two search models.'])
        self.createLine(['label', 'If the model contains more than one Fab, the first is used.'])
