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


def metalNotice(structure, makeLink=False, restoreMetalLinks=False):
    """Metal ions with no LINK record get no metal distance restraints."""
    if makeLink:
        return None
    if restoreMetalLinks:
        trial = structure.clone()
        removed = removeDanglingLinks(trial)
        added = addMetalLinks(trial)
        stillBare = unlinkedMetals(trial)
        parts = []
        if removed:
            parts.append('%d LINK record(s) pointed at an atom that is not in the model (left behind when a residue '
                         'or atom was deleted) and were left out for this run.' % removed)
        if added:
            parts.append('%d metal ion(s) had no LINK record in the model, or had lost some, so they would have been '
                         'refined with no or fewer distance restraints to the atoms around them. The missing LINK '
                         'records were added for this run (ion: number added): %s. To stop this, untick "Add LINK '
                         'records for metal ions that have none".' % (len(added), someOf(added, 8)))
        if stillBare:
            parts.append('%d metal ion(s) have no LINK record and no atom close enough in the same copy of the '
                         'molecule to link to (%s), so they are refined without distance restraints.'
                         % (len(stillBare), someOf(stillBare)))
        return ' '.join(parts) if parts else None
    unlinked = unlinkedMetals(structure)
    dangling = len(danglingLinks(structure))
    if not unlinked:
        if dangling:
            return ('%d LINK record(s) point at an atom that is not in the model (left behind when a residue or '
                    'atom was deleted).' % dangling)
        return None
    return ('%d metal ion(s) have no LINK record in the model (%s). Distance restraints to the atoms '
            'around a metal are only added for metals that have LINK records, so these will be refined '
            'without them. To restrain them, tick "Detect and apply covalent linkages based on the '
            'current atomic coordinates", or keep the LINK records in the model.'
            % (len(unlinked), someOf(unlinked)))


def unlinkedMetals(structure):
    """Labels of residues holding a metal atom that has no LINK record. A metal inside a
    larger residue (haem iron) is bonded through its dictionary and is not counted."""
    linked = metalAtomKeys(structure)
    labels = []
    for chain in structure[0]:
        for residue in chain:
            for atom in residue:
                if atom.element.is_metal and len(residue) == 1 and \
                        (chain.name, str(residue.seqid), atom.name, atom.altloc) not in linked:
                    label = residueLabel(chain, residue)
                    if label not in labels:
                        labels.append(label)
    return labels


# Longest metal-to-atom distance (Angstrom) taken as a bond to the metal
METAL_REACH = {'NA': 2.9, 'K': 3.2, 'CA': 2.9, 'SR': 3.0, 'BA': 3.2}
METAL_REACH_DEFAULT = 2.7
METAL_PARTNERS = ('N', 'O', 'S', 'SE', 'F', 'CL', 'BR', 'I')


def metalAtomKeys(structure):
    """Metal atoms that already have a LINK record."""
    model = structure[0]
    linked = set()
    for connection in structure.connections:
        for partner in (connection.partner1, connection.partner2):
            cra = model.find_cra(partner)
            if cra.atom is not None and cra.atom.element.is_metal:
                linked.add((cra.chain.name, str(cra.residue.seqid), cra.atom.name, cra.atom.altloc))
    return linked


def danglingLinks(structure):
    """LINK records with an atom that is not in the model (left behind when a residue or
    atom is deleted in a model-building program). Returns their positions in
    structure.connections."""
    model = structure[0]
    dangling = []
    for index, connection in enumerate(structure.connections):
        if connection.type == gemmi.ConnectionType.Hydrog:
            continue
        if model.find_cra(connection.partner1).atom is None or model.find_cra(connection.partner2).atom is None:
            dangling.append(index)
    return dangling


def removeDanglingLinks(structure):
    """Remove LINK records with a missing atom. Returns how many were removed."""
    doomed = danglingLinks(structure)
    for index in reversed(doomed):
        del structure.connections[index]
    return len(doomed)


def linkedPairs(structure):
    """Atom pairs that already have a LINK record, as a set of two-atom frozensets."""
    model = structure[0]
    pairs = set()
    for connection in structure.connections:
        a = model.find_cra(connection.partner1)
        b = model.find_cra(connection.partner2)
        if a.atom is None or b.atom is None:
            continue
        pairs.add(frozenset(((a.chain.name, str(a.residue.seqid), a.atom.name, a.atom.altloc),
                             (b.chain.name, str(b.residue.seqid), b.atom.name, b.atom.altloc))))
    return pairs


def addMetalLinks(structure):
    """Add the LINK records that are missing between each metal ion and the atoms bound to it.

    A metal with no LINK record gets all of them; a metal that has lost some (a model-building
    program can drop part of them when a neighbouring residue is deleted) gets the missing ones.
    Only contacts inside the same copy of the molecule are used (no symmetry mates), and never
    atoms of the metal's own residue. Returns one line of text per metal that gained links.
    """
    model = structure[0]
    linked = linkedPairs(structure)
    search = gemmi.NeighborSearch(model, structure.cell, 4.0).populate()
    added = []
    serial = 0
    for chain in model:
        for residue in chain:
            for atom in residue:
                if not atom.element.is_metal:
                    continue
                metalKey = (chain.name, str(residue.seqid), atom.name, atom.altloc)
                reach = METAL_REACH.get(atom.element.name.upper(), METAL_REACH_DEFAULT)
                count = 0
                for mark in search.find_atoms(atom.pos, atom.altloc, radius=reach):
                    if mark.image_idx != 0:
                        continue
                    cra = mark.to_cra(model)
                    other = cra.atom
                    if other is atom or other.element.is_metal or other.element.name.upper() not in METAL_PARTNERS:
                        continue
                    if cra.chain.name == chain.name and cra.residue.seqid == residue.seqid and cra.residue.name == residue.name:
                        # an atom of the metal's own residue (haem iron to its nitrogens): the dictionary has that bond
                        continue
                    if cra.atom.pos.dist(atom.pos) > reach:
                        continue
                    pair = frozenset((metalKey, (cra.chain.name, str(cra.residue.seqid), other.name, other.altloc)))
                    if pair in linked:
                        continue
                    linked.add(pair)
                    connection = gemmi.Connection()
                    serial += 1
                    connection.name = 'metalc_i2_%d' % serial
                    connection.type = gemmi.ConnectionType.MetalC
                    connection.asu = gemmi.Asu.Same
                    connection.partner1 = gemmi.AtomAddress(chain.name, residue.seqid, residue.name, atom.name, atom.altloc)
                    connection.partner2 = gemmi.AtomAddress(cra.chain.name, cra.residue.seqid, cra.residue.name, other.name, other.altloc)
                    connection.reported_distance = cra.atom.pos.dist(atom.pos)
                    structure.connections.append(connection)
                    count += 1
                if count > 0:
                    added.append('%s: %d' % (residueLabel(chain, residue), count))
    return added


def writeWithMetalLinks(pathIn, pathOut):
    """Write a copy of the model with its metal LINK records put in order: records with a
    missing atom removed, and the missing links between metal ions and the atoms bound to
    them added.

    The copy keeps the format of pathOut's extension (.pdb or .cif). Returns the list from
    addMetalLinks, with a first line about removed records if any were removed; nothing is
    written when there was nothing to change.
    """
    structure = gemmi.read_structure(str(pathIn))
    if len(structure) == 0:
        return []
    removed = removeDanglingLinks(structure)
    added = addMetalLinks(structure)
    if removed:
        added.insert(0, '%d LINK record(s) with a missing atom removed' % removed)
    if added:
        if str(pathOut).lower().endswith(('.cif', '.mmcif')):
            structure.make_mmcif_document().write_file(str(pathOut))
        else:
            structure.write_pdb(str(pathOut))
    return added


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


def modelNotices(path, dictionaryPaths=None, monomerDir=None, makeLink=False, exitOnNewLigand=True,
                 restoreMetalLinks=False):
    """All notices for the model at path, as a list of sentences (empty when there is nothing to say)."""
    structure = gemmi.read_structure(str(path))
    if len(structure) == 0:
        return []
    checks = (lambda: metalNotice(structure, makeLink=makeLink, restoreMetalLinks=restoreMetalLinks),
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
