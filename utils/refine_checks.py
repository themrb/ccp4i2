"""
Checks on a model before refinement with refmacat (Servalcat driving Refmac5).

Each check looks for something that changes what the refinement does without
any error being raised. modelNotices() returns plain sentences for the log and
the report; it changes nothing in the model or the run.

    ccp4-python refine_checks.py model.pdb [dictionary.cif ...]

Uses only gemmi and the standard library.
"""

import os
import sys

import gemmi

# Residues Servalcat knows without the monomer library being consulted here
WATER_NAMES = ('HOH', 'WAT', 'H2O', 'DOD')


def residueLabel(chain, residue):
    return '%s %s %s%s' % (chain.name, residue.name, residue.seqid.num, residue.seqid.icode.strip())


def someOf(labels, limit=5):
    text = ', '.join(labels[:limit])
    if len(labels) > limit:
        text += ' and %d more' % (len(labels) - limit)
    return text


def metalNotice(structure, makeLink=False):
    """Metal ions with no LINK record get no metal distance restraints."""
    if makeLink:
        return None
    model = structure[0]
    linked = set()
    for connection in structure.connections:
        for partner in (connection.partner1, connection.partner2):
            cra = model.find_cra(partner)
            if cra.atom is not None and cra.atom.element.is_metal:
                linked.add((cra.chain.name, str(cra.residue.seqid), cra.atom.name))
    unlinked = []
    for chain in model:
        for residue in chain:
            for atom in residue:
                if atom.element.is_metal and (chain.name, str(residue.seqid), atom.name) not in linked:
                    unlinked.append(residueLabel(chain, residue))
    if not unlinked:
        return None
    unlinked = sorted(set(unlinked), key=unlinked.index)
    return ('%d metal ion(s) have no LINK record in the model (%s). Distance restraints to the atoms '
            'around a metal are only added for metals that have LINK records, so these will be refined '
            'without them. To restrain them, tick "Detect and apply covalent linkages based on the '
            'current atomic coordinates", or keep the LINK records in the model.'
            % (len(unlinked), someOf(unlinked)))


def dictionaryNames(dictionaryPaths):
    names = set()
    for path in dictionaryPaths or []:
        try:
            document = gemmi.cif.read(str(path))
        except Exception:
            continue
        for block in document:
            if block.name.startswith('comp_') and block.name != 'comp_list':
                names.add(block.name[5:])
            for value in block.find_values('_chem_comp.id'):
                names.add(gemmi.cif.as_string(value))
    return names


def inMonomerLibrary(name, monomerDir):
    return os.path.isfile(os.path.join(monomerDir, name[0].lower(), name + '.cif')) or \
           os.path.isfile(os.path.join(monomerDir, name[0].lower(), name.upper() + '.cif'))


def ligandNotice(structure, dictionaryPaths=None, monomerDir=None, exitOnNewLigand=True):
    """Residues with no geometry dictionary stop the run, or are held to their current shape."""
    if monomerDir is None:
        monomerDir = os.environ.get('CLIBD_MON')
    if not monomerDir or not os.path.isdir(monomerDir):
        return None
    supplied = dictionaryNames(dictionaryPaths)
    unknown = []
    for chain in structure[0]:
        for residue in chain:
            name = residue.name
            if not name or name in WATER_NAMES or name in supplied or name in unknown:
                continue
            if not inMonomerLibrary(name, monomerDir):
                unknown.append(name)
    if not unknown:
        return None
    if exitOnNewLigand:
        consequence = 'The refinement will stop before it starts.'
    else:
        consequence = ('It will be restrained to the shape it has in this model, whatever that is, '
                       'so errors in its geometry are kept.')
    return ('No geometry dictionary was found for %s. %s Make a dictionary (Make Ligand task) and '
            'give it as the ligand geometry file.' % (someOf(unknown), consequence))


def zeroOccupancyNotice(structure):
    """Atoms at zero occupancy get no geometry restraints."""
    count = 0
    where = []
    for chain in structure[0]:
        for residue in chain:
            found = False
            for atom in residue:
                if atom.occ == 0 and not atom.is_hydrogen():
                    count += 1
                    found = True
            if found:
                where.append(residueLabel(chain, residue))
    if count == 0:
        return None
    return ('%d atom(s) in %d residue(s) have zero occupancy (%s). Atoms at zero occupancy are given no '
            'bond or angle restraints, so they can drift over repeated rounds of refinement.'
            % (count, len(where), someOf(where)))


def chainNameNotice(structure):
    """Chain names longer than one character are shortened in the output PDB file."""
    longNames = [chain.name for chain in structure[0] if len(chain.name) > 1]
    if not longNames:
        return None
    longNames = sorted(set(longNames), key=longNames.index)
    return ('Chain name(s) longer than one character (%s) are shortened to one character in the PDB file '
            'that refinement writes, so chains can change name between rounds. The mmCIF output keeps '
            'the full names.' % someOf(longNames))


def modelNotices(path, dictionaryPaths=None, monomerDir=None, makeLink=False, exitOnNewLigand=True):
    """All notices for the model at path, as a list of sentences (empty when there is nothing to say)."""
    structure = gemmi.read_structure(str(path))
    if len(structure) == 0:
        return []
    checks = (lambda: metalNotice(structure, makeLink=makeLink),
              lambda: ligandNotice(structure, dictionaryPaths, monomerDir, exitOnNewLigand),
              lambda: zeroOccupancyNotice(structure),
              lambda: chainNameNotice(structure))
    notices = []
    for check in checks:
        notice = check()
        if notice:
            notices.append(notice)
    return notices


if __name__ == '__main__':
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    found = modelNotices(sys.argv[1], dictionaryPaths=sys.argv[2:])
    for line in found:
        print('- ' + line)
    if not found:
        print('Nothing to report')
