from os import environ
from pathlib import Path
from shutil import which
from sys import platform
from core.CCP4PluginScript import CPluginScript
from core.CCP4ModelData import CPdbDataFile


def launcherWorks(path):
    # True for a file that can be started. A small launcher script that hands
    # over to a "coot-1" at a fixed place which is not there (seen on macOS
    # after a CCP4 update) is not usable, so the search moves on.
    path = Path(path)
    if not path.is_file():
        return False
    try:
        if path.stat().st_size > 20000:
            return True
        text = path.read_bytes()
        if not text.startswith(b"#!"):
            return True
        for word in text.decode("utf-8", "replace").replace('"', " ").replace("'", " ").split():
            if word.startswith("/") and word.endswith("/coot-1") and not Path(word).is_file():
                return False
    except OSError:
        pass
    return True


def coot1Candidates(env=None, system=None):
    # Places a Coot 1 can be, in the order they are tried.
    env = environ if env is None else env
    system = platform if system is None else system
    candidates = []
    onPath = which("coot-1", path=env.get("PATH"))
    if onPath:
        candidates.append(onPath)
    roots = []
    if env.get("CCP4"):
        roots.append(Path(env["CCP4"]))
    if system == "darwin":
        def versionKey(folder):
            # ccp4-10 after ccp4-9: compare the numbers, not the text
            return [int(part) for part in "".join(c if c.isdigit() else " " for c in folder.name).split()]
        roots.extend(sorted(Path("/Applications").glob("ccp4-*"), key=versionKey, reverse=True))
    for root in roots:
        if system == "win32":
            candidates.append(Path(root, "..", "WinCoot1", "wincoot.bat"))
            candidates.append(Path(root, "bin", "coot-1.bat"))
        else:
            candidates.append(Path(root, "bin", "coot-1"))
            candidates.append(Path(root, "libexec", "coot-1"))
            candidates.append(Path(root, "coot_py3", "bin", "coot-1"))
    if system == "darwin":
        # Coot 1 installed with Homebrew is called "coot" (Apple Silicon, then Intel)
        candidates.append(Path("/opt/homebrew/bin/coot"))
        if Path("/usr/local/Cellar/coot").is_dir():
            candidates.append(Path("/usr/local/bin/coot"))
    return [str(candidate) for candidate in candidates]


def coot1Command(env=None, system=None):
    # The first place with a Coot 1 that can be started; failing that the bare
    # name, so the usual "executable not found" error and the Preferences
    # lookup apply instead of a command of None.
    for candidate in coot1Candidates(env, system):
        if launcherWorks(candidate):
            return candidate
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
            # Tried under each name the call has had; a Coot without it starts
            # as normal with symmetry off, never with an error.
            script.extend([
                "try:",
                "    coot.set_show_symmetry_master(1)",
                "except Exception:",
                "    try:",
                "        set_show_symmetry_master(1)",
                "    except Exception:",
                "        print('CCP4i2: this Coot has no set_show_symmetry_master; symmetry left off')",
            ])
        scriptPath = Path(self.getWorkDirectory(), "coot_script.py")
        with scriptPath.open("w", encoding="utf-8") as stream:
            stream.write("\n".join(script))
        self.appendCommandLine(["--script", scriptPath])
        self.appendCommandLine("--no-state-script")
        print(f"Coot 1 command: {self.TASKCOMMAND} (places tried in order: {', '.join(coot1Candidates())})")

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
