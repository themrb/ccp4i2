"""
Find antibody Fab fragments in a model and split them at the elbow.

A Fab is two chains (heavy and light), each made of two domains. The angle
between the variable pair (VH + VL) and the constant pair (CH1 + CL), the
"elbow", differs between antibodies, so a whole Fab is a poor molecular
replacement search model. The usual remedy is to search with the variable and
constant halves as two separate models, or to refine them as two rigid bodies.

Needs only gemmi, so it runs under ccp4-python:

    ccp4-python fab_domains.py check  model.pdb
    ccp4-python fab_domains.py split  model.pdb [-o PREFIX]
    ccp4-python fab_domains.py groups model.pdb

check   say whether the model contains a Fab and where each chain is cut
split   write PREFIX_fabN_variable and PREFIX_fabN_constant files
groups  print rigid-body groups (one per Fab half, one per other chain) as
        rows for the Refmac task's rigid body table and as Refmac keywords

The cut is found from the structure, not from residue numbers, so it works
whatever numbering scheme the model uses.
"""

import argparse
import os
import sys

import gemmi

CONTACT = 8.0  # CA-CA distance (A) counted as a contact
MIN_LENGTH = 180  # residues with a CA atom, for a chain to be a Fab chain
MAX_LENGTH = 280
MIN_PAIR_CONTACTS = 15  # VH-VL and CH1-CL contacts needed to call a Fab
MAX_CUT_CONTACTS = 40  # contacts allowed across the cut within one chain


class FabChain:
    def __init__(self, name, residues, cut, cutContacts):
        self.name = name
        self.residues = residues  # gemmi residues that have a CA atom
        self.cut = cut  # index of the first residue of the constant domain
        self.cutContacts = cutContacts

    @staticmethod
    def _label(residue):
        icode = residue.seqid.icode.strip()
        return str(residue.seqid.num) + icode

    def variableRange(self):
        return self.residues[0], self.residues[self.cut - 1]

    def constantRange(self):
        return self.residues[self.cut], self.residues[-1]

    def describe(self):
        v0, v1 = self.variableRange()
        c0, c1 = self.constantRange()
        return "chain %s: variable %s-%s, constant %s-%s" % (
            self.name, self._label(v0), self._label(v1), self._label(c0), self._label(c1))


class Fab:
    def __init__(self, first, second, variableContacts, constantContacts):
        self.chains = [first, second]
        self.variableContacts = variableContacts
        self.constantContacts = constantContacts


def _caResidues(chain):
    residues = []
    for residue in chain.get_polymer():
        if residue.find_atom("CA", "*") is not None:
            residues.append(residue)
    return residues


def _positions(residues):
    return [residue.find_atom("CA", "*").pos for residue in residues]


def _countContacts(first, second):
    count = 0
    for a in first:
        for b in second:
            if a.dist(b) < CONTACT:
                count += 1
    return count


def findCut(residues):
    """Index that splits a chain into two domains with fewest contacts between them.

    Returns (index, contacts across the cut), or (None, None) if the chain is
    the wrong size to be a Fab chain.
    """
    n = len(residues)
    if n < MIN_LENGTH or n > MAX_LENGTH:
        return None, None
    pos = _positions(residues)
    # ahead[i] = residues j > i + 2 in contact with i; cross(k) is built from these
    partners = [[j for j in range(i + 3, n) if pos[i].dist(pos[j]) < CONTACT] for i in range(n)]
    best = None
    lo, hi = int(0.38 * n), int(0.62 * n)
    crossing = []
    for k in range(lo, hi + 1):
        cross = sum(1 for i in range(k) for j in partners[i] if j >= k)
        crossing.append((cross, k))
    fewest = min(c for c, _ in crossing)
    # Take the middle of the stretch that is at (or within one contact of) the minimum
    plateau = [k for c, k in crossing if c <= fewest + 1]
    best = plateau[len(plateau) // 2]
    return best, fewest


def findFabs(structure):
    """Return (list of Fab, list of names of chains that are not part of a Fab)."""
    model = structure[0]
    candidates = []
    others = []
    for chain in model:
        residues = _caResidues(chain)
        if len(residues) == 0:
            continue
        cut, cutContacts = findCut(residues)
        if cut is None or cutContacts > MAX_CUT_CONTACTS:
            others.append(chain.name)
        else:
            candidates.append(FabChain(chain.name, residues, cut, cutContacts))

    scored = []
    for i in range(len(candidates)):
        for j in range(i + 1, len(candidates)):
            a, b = candidates[i], candidates[j]
            pa, pb = _positions(a.residues), _positions(b.residues)
            vv = _countContacts(pa[:a.cut], pb[:b.cut])
            cc = _countContacts(pa[a.cut:], pb[b.cut:])
            crossed = _countContacts(pa[:a.cut], pb[b.cut:]) + _countContacts(pa[a.cut:], pb[:b.cut])
            if vv >= MIN_PAIR_CONTACTS and cc >= MIN_PAIR_CONTACTS and crossed < min(vv, cc):
                scored.append((vv + cc, i, j, vv, cc))
    scored.sort(reverse=True)
    used = set()
    fabs = []
    for _, i, j, vv, cc in scored:
        if i in used or j in used:
            continue
        used.update((i, j))
        fabs.append(Fab(candidates[i], candidates[j], vv, cc))
    for index, candidate in enumerate(candidates):
        if index not in used:
            others.append(candidate.name)
    for fab in fabs:
        fab.chains.sort(key=lambda chain: chain.name)
    fabs.sort(key=lambda fab: fab.chains[0].name)
    return fabs, others


def describe(structure):
    """Lines of text saying what was found. Empty list if there is no Fab."""
    fabs, others = findFabs(structure)
    lines = []
    for number, fab in enumerate(fabs, start=1):
        lines.append("Fab %d (chains %s and %s)" % (number, fab.chains[0].name, fab.chains[1].name))
        for chain in fab.chains:
            lines.append("  " + chain.describe())
    return lines


def _halfStructure(structure, fab, half):
    out = gemmi.Structure()
    out.name = structure.name
    out.cell = structure.cell
    out.spacegroup_hm = structure.spacegroup_hm
    model = gemmi.Model("1")
    for fabChain in fab.chains:
        chain = gemmi.Chain(fabChain.name)
        chosen = fabChain.residues[:fabChain.cut] if half == "variable" else fabChain.residues[fabChain.cut:]
        for residue in chosen:
            chain.add_residue(residue)
        model.add_chain(chain)
    out.add_model(model)
    out.setup_entities()
    return out


def writeHalf(structure, fab, half, path):
    """Write one half ("variable" or "constant") of a Fab; format follows the file extension."""
    part = _halfStructure(structure, fab, half)
    if str(path).lower().endswith((".cif", ".mmcif")):
        part.make_mmcif_document().write_file(str(path))
    else:
        part.write_pdb(str(path))


def split(structure, prefix, asCif=False):
    """Write a variable and a constant file for each Fab. Returns the paths."""
    fabs, _ = findFabs(structure)
    paths = []
    for number, fab in enumerate(fabs, start=1):
        for half in ("variable", "constant"):
            path = "%s_fab%d_%s.%s" % (prefix, number, half, "cif" if asCif else "pdb")
            writeHalf(structure, fab, half, path)
            paths.append(path)
    return paths


def rigidGroups(structure):
    """Rigid-body groups as (group number, chain, first residue, last residue, note).

    One group per Fab half (two rows each, one per chain) and one group per
    other chain. Residue numbers are without insertion codes, as Refmac's
    RIGID GROUP keyword takes them.
    """
    fabs, others = findFabs(structure)
    rows = []
    group = 0
    for number, fab in enumerate(fabs, start=1):
        for half in ("variable", "constant"):
            group += 1
            for chain in fab.chains:
                first, last = chain.variableRange() if half == "variable" else chain.constantRange()
                rows.append((group, chain.name, first.seqid.num, last.seqid.num, "Fab %d %s" % (number, half)))
    model = structure[0]
    for name in others:
        residues = _caResidues(model[name])
        if len(residues) == 0:
            continue
        group += 1
        rows.append((group, name, residues[0].seqid.num, residues[-1].seqid.num, "chain %s" % name))
    return rows


def insertionCodeWarnings(structure):
    """Cuts that fall on a residue with an insertion code (ambiguous for Refmac)."""
    fabs, _ = findFabs(structure)
    warnings = []
    for fab in fabs:
        for chain in fab.chains:
            for residue in chain.variableRange() + chain.constantRange():
                if residue.seqid.icode.strip():
                    warnings.append(
                        "chain %s residue %s has an insertion code; check this boundary by eye"
                        % (chain.name, FabChain._label(residue)))
    return warnings


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=["check", "split", "groups"])
    parser.add_argument("model", help="PDB or mmCIF file")
    parser.add_argument("-o", "--prefix", help="output prefix for split (default: input name)")
    args = parser.parse_args(argv)

    structure = gemmi.read_structure(args.model)
    structure.setup_entities()
    lines = describe(structure)
    if not lines:
        print("No Fab found in %s" % args.model)
        return 1
    print("\n".join(lines))

    if args.command == "split":
        base = os.path.basename(args.model)
        stem, extension = os.path.splitext(base[:-3] if base.endswith(".gz") else base)
        prefix = args.prefix or stem
        asCif = extension.lower() in (".cif", ".mmcif")
        print("\nWrote:")
        for path in split(structure, prefix, asCif=asCif):
            print("  " + path)
        print("\nUse the variable and constant files as two separate search models.")
    elif args.command == "groups":
        rows = rigidGroups(structure)
        print("\nRows for the rigid body table (group, chain, first residue, last residue):")
        for group, chain, first, last, note in rows:
            print("  %-3d %-3s %6d %6d   %s" % (group, chain, first, last, note))
        print("\nAs Refmac keywords:")
        for group, chain, first, last, note in rows:
            print("RIGID GROUP %d FROM %d %s TO %d %s" % (group, first, chain, last, chain))
        for warning in insertionCodeWarnings(structure):
            print("\nNote: " + warning)
    return 0


if __name__ == "__main__":
    sys.exit(main())
