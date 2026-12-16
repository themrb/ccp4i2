from os import environ
from pathlib import Path
from shutil import which
from sys import platform
from core.CCP4PluginScript import CPluginScript
from core.CCP4ModelData import CPdbDataFile


def coot1Command():
    # PATH first, then the fixed locations used before version 2.7.0, then the
    # bare name so the usual "executable not found" error and the Preferences
    # lookup apply instead of a command of None.
    found = which("coot-1")
    if found:
        return found
    ccp4 = environ.get("CCP4")
    if ccp4:
        if platform == "win32":
            candidate = Path(ccp4, "..", "WinCoot1", "wincoot.bat")
        elif platform == "darwin":
            candidate = Path(ccp4, "libexec", "coot-1")
        else:
            candidate = Path(ccp4, "coot_py3", "bin", "coot-1")
        if candidate.is_file():
            return str(candidate)
    return "coot-1"


def hasAtoms(path):
    # False for a file that is not a model: a restraint dictionary, an empty
    # file or one that cannot be read as coordinates.
    try:
        import gemmi
    except ImportError:
        return True
    try:
        structure = gemmi.read_structure(str(path))
        for model in structure:
            for chain in model:
                for residue in chain:
                    if len(residue) > 0:
                        return True
    except Exception:
        pass
    return False


class coot1(CPluginScript):
    TASKNAME = "coot1"
    TASKMODULE = "model_building"
    TASKTITLE = "Coot 1"
    TASKCOMMAND = coot1Command()
    TASKVERSION = 0.1
    ASYNCHRONOUS = True
    TIMEOUT_PERIOD = 9999999.9
    MAINTAINER = "paul.bond@york.ac.uk"
    WHATNEXT = ["prosmart_refmac", "coot_rebuild",'coot1', "modelcraft"]

    ERROR_CODES = {}

    def makeCommandAndScript(self, container=None):
        inputData = self.container.inputData

        if inputData.XYZIN_LIST.isSet():
            for path in inputData.XYZIN_LIST:
                self.appendCommandLine(["--coords", path])

        if inputData.DICT.isSet():
            self.appendCommandLine(["--dictionary", inputData.DICT])

        script = ["import coot"]
        if inputData.FPHIIN_LIST.isSet():
            for path in inputData.FPHIIN_LIST:
                script.append(f"coot.read_mtz({str(path)!r}, 'F', 'PHI', '', False, False)")
        if inputData.DELFPHIIN_LIST.isSet():
            for path in inputData.DELFPHIIN_LIST:
                script.append(f"coot.read_mtz({str(path)!r}, 'F', 'PHI', '', False, True)")
        if inputData.DELFPHIINANOM_LIST.isSet():
            for path in inputData.DELFPHIINANOM_LIST:
                script.append(
                    f"imap = coot.read_mtz({str(path)!r}, 'F', 'PHI', '', False, True)"
                )
                script.append("coot.set_map_colour(imap, 0.75, 0.9, 0.75)")
        # Coot 1 keeps the symmetry switch only in its state script, which is
        # not run here (--no-state-script), so it is off at every start.
        controlParameters = getattr(self.container, "controlParameters", None)
        if controlParameters is not None and controlParameters.SHOW_SYMMETRY:
            script.append("coot.set_show_symmetry_master(1)")
        scriptPath = Path(self.getWorkDirectory(), "coot_script.py")
        with scriptPath.open("w", encoding="utf-8") as stream:
            stream.write("\n".join(script))
        self.appendCommandLine(["--script", scriptPath])
        self.appendCommandLine("--no-state-script")

        return CPluginScript.SUCCEEDED

    def postProcess(self, processId=-1, data={}):
        # Coot is interactive, so a crash or non-zero exit can come after
        # models were saved. Register those saves instead of dropping them.
        try:
            rv, exitStatus, exitCode = self.postProcessCheck(processId)
        except Exception:
            return super().postProcess(processId=processId, data=data)
        if rv == CPluginScript.SUCCEEDED:
            return super().postProcess(processId=processId, data=data)
        try:
            self.processOutputFiles()
            saved = len(self.container.outputData.XYZOUT)
        except Exception:
            saved = 0
        if saved > 0:
            print(
                f"Coot 1 exited abnormally (status {exitStatus}, code {exitCode}); "
                f"registered {saved} model(s) saved before it stopped"
            )
            return self.reportStatus(CPluginScript.SUCCEEDED)
        self.handleProcessFailed(processId, exitStatus, exitCode)
        self.appendErrorReport(47, f"exit status and  code: {exitStatus} {exitCode}")
        return self.reportStatus(rv)

    def processOutputFiles(self):
        xyzout = self.container.outputData.XYZOUT
        workDir = Path(self.getWorkDirectory())
        found = []
        for pattern, contentFlag in [
            ("*.cif", CPdbDataFile.CONTENT_FLAG_MMCIF),
            ("*.pdb", CPdbDataFile.CONTENT_FLAG_PDB),
        ]:
            for path in workDir.glob(pattern):
                if not hasAtoms(path):
                    print(f"Coot 1: not registering {path.name} as a model (no atoms could be read from it)")
                    continue
                found.append((path.stat().st_mtime, path, contentFlag))
        # Newest save first: follow-on tasks take the first file as their default
        found.sort(key=lambda item: item[0], reverse=True)
        index = 0
        for _, path, contentFlag in found:
            # The list has no slots when the job was not set up from a task page
            while len(xyzout) <= index:
                xyzout.append(xyzout.makeItem())
            xyzout[index].setFullPath(str(path))
            xyzout[index].annotation.set(f"Coot output: {path.name}")
            xyzout[index].subType.set(CPdbDataFile.SUBTYPE_MODEL)
            xyzout[index].contentFlag.set(contentFlag)
            index += 1
        self.container.outputData.XYZOUT.set(xyzout[:index])
        return CPluginScript.SUCCEEDED
