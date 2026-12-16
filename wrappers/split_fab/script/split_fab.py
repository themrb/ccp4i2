"""
    split_fab.py: CCP4 GUI Project

    This library is free software: you can redistribute it and/or
    modify it under the terms of the GNU Lesser General Public License
    version 3, modified in accordance with the provisions of the
    license to address the requirements of UK law.

    You should have received a copy of the modified GNU Lesser General
    Public License along with this library.  If not, copies may be
    downloaded from http://www.ccp4.ac.uk/ccp4license.php

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU Lesser General Public License for more details.
"""

import pathlib

from core import CCP4Utils
from core.CCP4PluginScript import CPluginScript


class split_fab(CPluginScript):

    TASKMODULE = 'bioinformatics'
    TASKTITLE = 'Split an antibody Fab at the elbow'
    TASKNAME = 'split_fab'
    TASKVERSION = 0.1
    MAINTAINER = 'Nobody'
    WHATNEXT = ['phaser_pipeline', 'phaser_simple']
    ERROR_CODES = {201: {'description': 'No antibody Fab was found in the input model'}}
    TASKCOMMAND = 'None'
    RUNEXTERNALPROCESS = False

    def makeCommandAndScript(self, **kw):
        return

    def startProcess(self, comList, **kw):
        import gemmi
        from utils import fab_domains

        xyzin = str(self.container.inputData.XYZIN.fullPath)
        self.structure = gemmi.read_structure(xyzin)
        self.structure.setup_entities()
        self.fabs, self.others = fab_domains.findFabs(self.structure)
        if len(self.fabs) == 0:
            self.appendErrorReport(201, xyzin)
            return CPluginScript.FAILED

        outputData = self.container.outputData
        isCif = xyzin.lower().endswith(('.cif', '.mmcif'))
        for half, dataFile in (('variable', outputData.XYZOUT_VARIABLE), ('constant', outputData.XYZOUT_CONSTANT)):
            path = pathlib.Path(str(dataFile.fullPath))
            if isCif:
                path = path.with_suffix('.cif')
                dataFile.setFullPath(str(path))
            fab_domains.writeHalf(self.structure, self.fabs[0], half, path)
        for line in fab_domains.describe(self.structure):
            print(line)
        return CPluginScript.SUCCEEDED

    def processOutputFiles(self):
        from lxml import etree
        from utils import fab_domains

        fab = self.fabs[0]
        chains = ' and '.join(chain.name for chain in fab.chains)
        outputData = self.container.outputData
        outputData.XYZOUT_VARIABLE.annotation.set('Fab variable half (chains %s)' % chains)
        outputData.XYZOUT_CONSTANT.annotation.set('Fab constant half (chains %s)' % chains)

        root = etree.Element('SplitFab')
        etree.SubElement(root, 'NumberOfFabs').text = str(len(self.fabs))
        for line in fab_domains.describe(self.structure):
            etree.SubElement(root, 'Description').text = line
        for group, chain, first, last, note in fab_domains.rigidGroups(self.structure):
            node = etree.SubElement(root, 'RigidGroup')
            etree.SubElement(node, 'Group').text = str(group)
            etree.SubElement(node, 'Chain').text = str(chain)
            etree.SubElement(node, 'First').text = str(first)
            etree.SubElement(node, 'Last').text = str(last)
            etree.SubElement(node, 'Note').text = str(note)
        for warning in fab_domains.insertionCodeWarnings(self.structure):
            etree.SubElement(root, 'Warning').text = warning
        with open(self.makeFileName('PROGRAMXML'), 'w') as outputFile:
            CCP4Utils.writeXML(outputFile, etree.tostring(root, pretty_print=True))
        return CPluginScript.SUCCEEDED
