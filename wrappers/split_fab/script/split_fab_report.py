from report.CCP4ReportParser import *


class split_fab_report(Report):
    TASKNAME = 'split_fab'
    RUNNING = False

    def __init__(self, xmlnode=None, jobInfo={}, jobStatus=None, **kw):
        Report.__init__(self, xmlnode=xmlnode, jobInfo=jobInfo, jobStatus=jobStatus, **kw)
        self.addDiv(style="clear:both;")
        fold = self.addFold(label="Fab found", brief="Fab", initiallyOpen=True)
        for node in xmlnode.findall('.//Description'):
            fold.addText(text=str(node.text))
            fold.addDiv(style="clear:both;")
        numbers = xmlnode.findall('.//NumberOfFabs')
        if len(numbers) > 0 and int(numbers[0].text) > 1:
            fold.addText(text="The model contains %s Fabs. The output files hold the two halves of Fab 1." % numbers[0].text)
            fold.addDiv(style="clear:both;")
        fold.addText(text="Use the variable and constant output files as two separate search models in Phaser.")

        groups = xmlnode.findall('.//RigidGroup')
        if len(groups) > 0:
            groupFold = self.addFold(label="Rigid body groups for refinement", brief="Groups", initiallyOpen=True)
            groupFold.addText(text="To refine the halves as separate rigid bodies in Refmac, use these rows in the rigid body table:")
            table = groupFold.addTable(transpose=False)
            for title, tag in (("Group", "Group"), ("Chain", "Chain"), ("First residue", "First"), ("Last residue", "Last"), ("Part", "Note")):
                table.addData(title=title, data=[str(group.findall(tag)[0].text) for group in groups])
        for node in xmlnode.findall('.//Warning'):
            self.addText(text="Note: " + str(node.text))
