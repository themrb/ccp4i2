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
    # A Coot built on this machine with bin/build-coot.sh comes first: it was
    # built on purpose ("build-coot.sh undo" takes it out of this list).
    if system != "win32":
        candidates.append(Path(env.get("HOME") or Path.home(), "coot-build", "bin", "coot-1"))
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


def newestBackup(workDir, inputPaths, since, env=None, home=None):
    # Coot backs a model up before each change. Returns the newest backup file
    # written after 'since' (a time), or None. Backups in the job's own
    # coot-backup folder all belong to this session; in Coot's shared folders
    # only files named after one of this job's input models are taken (Coot
    # names a backup after the model's path, with / and spaces turned to _).
    env = environ if env is None else env
    home = Path(home) if home is not None else Path.home()
    own = Path(workDir, "coot-backup")
    shared = []
    if env.get("COOT_BACKUP_DIR"):
        shared.append(Path(env["COOT_BACKUP_DIR"]))
    if env.get("XDG_CACHE_HOME"):
        shared.append(Path(env["XDG_CACHE_HOME"], "coot-backup"))
    shared.extend([home / ".cache" / "Coot" / "coot-backup", home / "coot-backup", Path(workDir, "coot-backup")])
    stems = []
    for inputPath in inputPaths:
        text = str(inputPath)
        for old in ("/", "\\", " ", "(", ")"):
            text = text.replace(old, "_")
        stems.append(text)
        stems.append(str(inputPath).replace("/", "_").replace(" ", "_"))
    best = None
    seen = set()
    for folder in [own] + shared:
        try:
            if not folder.is_dir() or folder.resolve() in seen:
                continue
            seen.add(folder.resolve())
            for path in folder.iterdir():
                name = path.name
                if "_modification_" not in name or not name.endswith((".pdb.gz", ".cif.gz", ".pdb", ".cif")):
                    continue
                if folder.resolve() != own.resolve() and not any(name.startswith(stem) for stem in stems):
                    continue
                mtime = path.stat().st_mtime
                if mtime > since and (best is None or mtime > best[0]):
                    best = (mtime, path)
        except OSError:
            continue
    return best[1] if best else None


def copyBackup(backup, workDir):
    # Unpack a Coot backup into the job folder. Returns the new path.
    import gzip
    import shutil
    name = backup.name[:-3] if backup.name.endswith(".gz") else backup.name
    target = Path(workDir, "recovered-from-coot-backup" + Path(name).suffix)
    if backup.name.endswith(".gz"):
        with gzip.open(backup, "rb") as source, target.open("wb") as sink:
            shutil.copyfileobj(source, sink)
    else:
        shutil.copyfile(backup, target)
    return target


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

        # Coot's automatic backups (one before each change to a model) go into
        # the job folder, so that work not saved before a crash, or before the
        # window was closed, can be offered as an output of this job.
        backupDir = Path(self.getWorkDirectory(), "coot-backup")
        try:
            backupDir.mkdir(exist_ok=True)
        except OSError:
            pass
        script = [
            "import os",
            f"os.environ['COOT_BACKUP_DIR'] = {str(backupDir)!r}",
            "import coot",
        ]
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
        # Shows Coot's "Save Mol to CCP4i2" button (Coot 1.1.12 and later; an
        # older Coot prints a warning about the option and carries on).
        self.appendCommandLine("--show-ccp4i2-save-button")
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
            # the job folder, and the folder Coot's "Save Mol to CCP4i2" button writes to
            for path in list(workDir.glob(pattern)) + list(workDir.glob("coot-ccp4i2/" + pattern)):
                if path.name.startswith("recovered-from-coot-backup"):
                    continue
                if not hasAtoms(path):
                    print(f"Coot 1: not registering {path.name} as a model (no atoms could be read from it)")
                    continue
                found.append((path.stat().st_mtime, path, contentFlag))
        # Newest save first: follow-on tasks take the first file as their default
        found.sort(key=lambda item: item[0], reverse=True)
        # Work that was changed in Coot but not saved: Coot's newest backup, if it
        # is newer than the newest save. It goes last, so that a model the user
        # saved stays the default for the next task.
        recovered = None
        try:
            scriptPath = workDir / "coot_script.py"
            since = scriptPath.stat().st_mtime if scriptPath.is_file() else 0.0
            if found:
                since = max(since, found[0][0])
            inputPaths = [str(path) for path in self.container.inputData.XYZIN_LIST] if self.container.inputData.XYZIN_LIST.isSet() else []
            backup = newestBackup(workDir, inputPaths, since)
            if backup is not None:
                recovered = copyBackup(backup, workDir)
                if hasAtoms(recovered):
                    flag = CPdbDataFile.CONTENT_FLAG_MMCIF if recovered.suffix == ".cif" else CPdbDataFile.CONTENT_FLAG_PDB
                    found.append((0.0, recovered, flag))
                    print(f"Coot 1: changes made after the last save were recovered from Coot's backup {backup}")
                else:
                    recovered = None
        except Exception as error:
            print(f"Coot 1: looking for unsaved work in Coot's backups failed ({error})")
            recovered = None
        index = 0
        for _, path, contentFlag in found:
            # The list has no slots when the job was not set up from a task page
            while len(xyzout) <= index:
                xyzout.append(xyzout.makeItem())
            xyzout[index].setFullPath(str(path))
            if recovered is not None and path == recovered:
                xyzout[index].annotation.set("Recovered from Coot's automatic backup: changes that were NOT saved in Coot (state before the last change)")
            else:
                xyzout[index].annotation.set(f"Coot output: {path.name}")
            xyzout[index].subType.set(CPdbDataFile.SUBTYPE_MODEL)
            xyzout[index].contentFlag.set(contentFlag)
            index += 1
        self.container.outputData.XYZOUT.set(xyzout[:index])
        return CPluginScript.SUCCEEDED
