#!/usr/bin/env python3
"""
check_derived_lists.py -- the same affliction fact, written in several places,
compared.

Adding one affliction to svof used to mean typing its name into several lists
spread over five files. None of them is enforced, so missing one means the
affliction quietly does not work in that one way, and nothing complains. They
have already drifted: herb lists in *Empty cure handling* disagree with the
dictionary's own cure fields, and the tree triggers disagree with
empty.treecurables.

The four handler families are derived now and no longer among them - what is
left is *Empty cure handling*, which records what a cure that cured nothing
rules out. Its tree, focus and herb lists are filled from the entries by
dict_setup, and its other handlers are still written by hand. The two cure-line
maps in *Main trigger functions* are derived from the entries too, so nothing
is compared there; this confirms the derivation is still in place and that
neither map has become a literal again.

This derives what it can from `svo.dict` and diffs it against whatever else
holds the same information - a literal, or, since the handler families were
inverted, the triggers. Counts are printed rather than written down here,
because a count in a comment near this gate has gone stale three times.

Some comparisons are real today because they derive from entry shape. Others
wait on a declared field and read 0 until it exists, and the left-hand count
climbing to meet the right-hand one is what adding that field looks like.

Differences that are deliberate live in a baseline file with a digest each, the
way verify_merged.py does it, so this fails on anything new AND on any change to
a difference already accepted:

    python tools/check_derived_lists.py --baseline tools/derived_lists_baseline.json

Without --baseline it lists everything and exits non-zero, which is fine for
looking and useless as a gate. When a difference is intended, regenerate in the
same commit that causes it:

    python tools/check_derived_lists.py --write-baseline tools/derived_lists_baseline.json

Three things this had to get right, each of which had already caught somebody:

  Every literal is read by brace-walking from its opening `{`, never by a
  greedy regex, because a regex that runs past the close silently absorbs the
  next table.

  An `empty.eat_<herb>` can be generated in a loop and then REDEFINED below
  it. Reading the generated map alone reports the wrong set for that herb.
  This reads the live definition and says so. bloodroot was redefined that way
  until its three names went into the loop entry.

  A condition can be commented out beneath a bare `return false`, as `fear`'s
  focus condition was, so matching raw text reads a deliberately disabled block
  as live. Comments go before any condition is read.

Two guards of its own. Every literal has a floor, because a reformat that breaks
one of these patterns makes it read zero names, and zero names compared against
zero declared names is a clean run reporting nothing. And every file is read
with line endings normalised, because these are stored in git as LF and
core.autocrlf rewrites them to CRLF on a Windows checkout - raw-byte reads have
failed on Linux CI twice in this repo already.
"""
import argparse
import hashlib
import io
import json
import os
import re
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS = os.path.join(REPO, "src", "scripts")

# The core script folder was renamed by #851; accept either so this runs on a
# checkout from before it.
CORE = None
for _cand in ("svo (core)", "svo (install me in module manager)"):
    if os.path.isdir(os.path.join(SCRIPTS, _cand)):
        CORE = _cand


def read(*parts):
    """Source with line endings normalised to LF.

    These files are stored as LF and arrive as CRLF on a Windows checkout. Every
    count below is of names, not bytes, so CRLF would not change a number - but
    the digests written into the baseline are over text, and a baseline recorded
    on Windows must match one measured on Linux CI. The duplicated-resource
    check and the reference-xml hash pin both shipped without this and both
    failed on CI.
    """
    path = os.path.join(SCRIPTS, *parts)
    with io.open(path, "rb") as fh:
        return fh.read().replace(b"\r\n", b"\n").decode("utf-8", "replace")


def digest(*parts):
    h = hashlib.sha256()
    for p in parts:
        h.update(repr(p).encode("utf-8"))
        h.update(b"\0")
    return h.hexdigest()[:16]


# --------------------------------------------------------------------------
# reading the dictionary literal
# --------------------------------------------------------------------------

LONG_OPEN = re.compile(r"\[(=*)\[")


def long_bracket_end(src, k):
    """Where the Lua long bracket opening at src[k] ends, or None if none opens
    there. Covers every level: [[...]], [=[...]=], [==[...]==] and so on."""
    m = LONG_OPEN.match(src, k)
    if not m:
        return None
    close = "]" + m.group(1) + "]"
    e = src.find(close, m.end())
    return len(src) if e < 0 else e + len(close)


def blank_noncode(src):
    """src with every comment and string literal blanked to spaces - quoted,
    long-bracket, all levels - and newlines kept, so offsets and line counts
    still line up and only code is left to read. For a reader that splits code
    by braces, as check_dict_fields' top_level_keys does: a brace or a
    `key = value` inside a string or a comment is not code."""
    out, k, n = list(src), 0, len(src)

    def wipe(a, b):
        for i in range(a, b):
            if out[i] != "\n":
                out[i] = " "

    while k < n:
        if src.startswith("--", k):
            e = long_bracket_end(src, k + 2)
            if e is None:
                e = src.find("\n", k)
                e = n if e < 0 else e
            wipe(k, e)
            k = e
            continue
        e = long_bracket_end(src, k)
        if e is not None:
            wipe(k, e)
            k = e
            continue
        if src[k] in "\"'":
            # a quoted string cannot cross a raw newline in Lua, so stopping at
            # one keeps a stray quote from blanking the rest of the source
            q, j = src[k], k + 1
            while j < n and src[j] != q and src[j] != "\n":
                if src[j] == "\\":
                    j += 1
                j += 1
            j = min(j + 1, n)
            wipe(k, j)
            k = j
            continue
        k += 1
    return "".join(out)


def entries(src):
    """{entry: {balance: body}} and {entry: whole body}, from the main literal.

    Hand-walks the source rather than matching it, so a string or a comment
    holding a brace cannot move the depth count. That includes Lua long
    brackets, as strings ([[...]]) and as comments (--[[...]]), at every level.
    Before they were skipped, the trigger code givewarning hands
    tempRegexTrigger as a long string was read as dictionary code, and survived
    only because it holds no brace and its quotes pair up: a `{` in a long
    string turned every later entry into a balance of that one, and the
    apostrophe in "can't" swallowed everything up to the next quote. All three
    gates that read the dictionary use this one walker.
    """
    i = src.index("svo.dict = {")
    j = src.index("{", i)
    depth, k, n = 0, j, len(src)
    cur = bal = bopen = eopen = None
    bals, whole = {}, {}
    while k < n:
        if src.startswith("--", k):
            e = long_bracket_end(src, k + 2)
            if e is None:
                e = src.find("\n", k)
                e = n if e < 0 else e + 1
            k = e
            continue
        e = long_bracket_end(src, k)
        if e is not None:
            k = e
            continue
        c = src[k]
        if c in "\"'":
            k += 1
            while k < n and src[k] != c:
                if src[k] == "\\":
                    k += 1
                k += 1
            k += 1
            continue
        if c == "{":
            depth += 1
            if depth == 2:
                m = re.search(r"([A-Za-z_]\w*)\s*=\s*$", src[max(0, k - 80):k])
                cur = m.group(1) if m else None
                eopen = k
            elif depth == 3 and cur:
                m = re.search(r"([A-Za-z_]\w*)\s*=\s*$", src[max(0, k - 60):k])
                bal, bopen = (m.group(1) if m else None), k
        elif c == "}":
            if depth == 3 and cur and bal:
                bals.setdefault(cur, {})[bal] = src[bopen:k + 1]
                bal = None
            elif depth == 2 and cur:
                whole[cur] = src[eopen:k + 1]
                cur = None
            depth -= 1
            if depth == 0:
                break
        k += 1
    return bals, whole


def strip_comments(src):
    """Block and line comments blanked, so a commented-out body cannot be read
    as live code. Newlines are kept so offsets and line counts still line up."""
    out, i, n = list(src), 0, len(src)

    def wipe(a, b):
        for k in range(a, b):
            if out[k] != "\n":
                out[k] = " "

    while i < n:
        if src.startswith("--[[", i):
            e = src.find("]]", i)
            e = n if e < 0 else e + 2
            wipe(i, e)
            i = e
            continue
        if src.startswith("--", i):
            e = src.find("\n", i)
            e = n if e < 0 else e
            wipe(i, e)
            i = e
            continue
        i += 1
    return "".join(out)


def brace_body(src, open_idx):
    depth, k = 0, open_idx
    while k < len(src):
        if src[k] == "{":
            depth += 1
        elif src[k] == "}":
            depth -= 1
            if depth == 0:
                return src[open_idx:k + 1]
        k += 1
    return src[open_idx:]


def quoted(text):
    """Every quoted name in text, in either quote style. The entries mostly
    write 'kelp', but crescendo writes "ash", and reading single quotes alone
    made ash look as if it cured one fewer affliction than it does."""
    return [m.group(2) for m in re.finditer(r"(['\"])(\w+)\1", text)]


TRIGGERS = os.path.join(REPO, "src", "triggers")


def tree_trigger_names():
    """Affliction names the tree-cure triggers pass to svo.valid.tree_cured.

    Since the handlers were inverted this is where "svof recognises tree curing
    it" is written, so it is what empty.treecurables has to agree with. The
    other strings the handler accepts - 'burn', 'all burns' and
    '<fracture> cured' - are instructions to touchtree.misc.oncompleted rather
    than affliction names, so they are left out.
    """
    names = set()
    for d, _, fs in os.walk(TRIGGERS):
        for f in fs:
            if not f.endswith(".lua"):
                continue
            with io.open(os.path.join(d, f), "rb") as fh:
                body = fh.read().replace(b"\r\n", b"\n").decode("utf-8", "replace")
            for m in re.finditer(r"svo\.valid\.tree_cured\('([^']+)'\)", body):
                what = m.group(1)
                if what not in ("burn", "all burns") and not what.endswith(" cured"):
                    names.add(what)
    return sorted(names)


# --------------------------------------------------------------------------
# the literals, and the floor under each
# --------------------------------------------------------------------------

# A pattern that stops matching returns no names, and an empty derived side
# compared against an empty literal is a clean run that has checked nothing.
# These are floors, not expected values: well below today's counts, so a real
# edit passes and a broken read does not.
FLOORS = {
    "treecurables": 60,
    "tree triggers": 60,
}
FOCUS_BLOCK_FLOOR = 12
HERB_MAP_FLOOR = 6
SMOKE_HANDLER_FLOOR = 1
CURE_MAP_KINDS = ("smoke", "herb")
CURES_BY_ITEM_FLOOR = 15
DICT_ENTRY_FLOOR = 200


def collect():
    """Everything read out of src/, or a list of reasons it could not be."""
    if CORE is None:
        return None, ["no core script folder under %s" % SCRIPTS]

    DICT = read("svo (actions dictionary)",
                "Dictionary_of_actions_(affs-defs-misc).lua")
    EMPTY = read("svo (setup, misc, empty, funnies, dor)",
                 "Empty_cure_handling.lua")
    TRIG = read("svo (trigger functions)", "Main_trigger_functions.lua")

    bals, whole = entries(DICT)

    # No diag and no afflist entries. Diag_trigger_functions.lua used to hold
    # two lists of names that generated one handler each; they are now a single
    # svo.valid.diag(name, ...) that the trigger passes its own name to. And
    # Simple_aff_trigger_functions.lua's afflist is gone too: the simple family
    # is generated from the dictionary now, one handler per entry with an `aff`
    # block, so there is nothing left for a derived list to disagree with.
    literals = {
        # the entries marked treecures = true, which dict_setup fills
        # empty.treecurables from
        "treecurables": [n for n, b in whole.items() if re.search(
            r"^ {6}treecures = true,", strip_comments(b), re.M)],
        # Not a literal any more. The tree-cure handlers were inverted into
        # svo.valid.tree_cured(what), so "svof recognises tree curing this" is
        # written in the triggers now - which is where the game's wording lives
        # - and the triggers are what empty.treecurables has to agree with.
        "tree triggers": tree_trigger_names(),
    }

    fails = []
    if len(whole) < DICT_ENTRY_FLOOR:
        fails.append("read only %d dictionary entries, expected at least %d - "
                     "the literal walk is not working"
                     % (len(whole), DICT_ENTRY_FLOOR))
    for name, floor in sorted(FLOORS.items()):
        if len(literals[name]) < floor:
            fails.append("read only %d names from %r, expected at least %d - "
                         "the pattern for it has stopped matching"
                         % (len(literals[name]), name, floor))

    return (bals, whole, literals, EMPTY, TRIG), fails


# --------------------------------------------------------------------------
# the comparisons
# --------------------------------------------------------------------------

# There is nothing left to compare a declared field against, so the machinery
# that did it is gone with the last list it read.
#
# All four handler families are derived now. diag, generic and tree_cured were
# each inverted into one name-taking function, so the trigger became the only
# place the fact is written. simple kept its per-name functions - doc/index.rst
# documents them and svo.vaff probes them by name - but generates them from
# svo.dict, one per entry with an `aff` block, so there is no list to drift
# from either. Between them that supersedes the guide's Step 1: the `diag`,
# `generic`, `tree` and `simpletrigger` fields it proposed adding to every
# entry would each record something now read off the entry's own shape or off
# the trigger that names it.
#
# What survives from the tree half is the disagreement between the tree
# triggers and empty.treecurables, which is a different fact and is compared
# below.

CURE_BALANCES = ("herb", "salve", "smoke", "sip", "purgative")


def compare(data):
    """Returns (differences, lines, broken). Differences are baselineable;
    lines are what a human reads; broken lists reads that came back below
    their floor, which are never baselineable.

    The three floors below used to be filed as ordinary differences. A
    behaviour-identical reformat of the herb map (`goldenseal = {` written as
    `["goldenseal"] = {`) read 2 herbs instead of 9, the gate failed on a new
    `floor|empty_map` difference, and regenerating the baseline - what this
    file's own docstring says to do - wrote that difference in and turned the
    gate green with seven herb comparisons gone. collect()'s floors already
    refused; these do the same now."""
    # whole (the full body of each entry) is read for the treecures marks and
    # the entry floor in collect() and nothing here needs it any more - the
    # comparison that did went with afflist.
    bals, _, literals, EMPTY, TRIG = data
    diffs, out, broken = [], [], []

    def diff(id_, text, *extra):
        diffs.append({"id": id_, "digest": digest(id_, *extra), "text": text})

    # One derived set against one list: a line for a human, and a difference
    # for each name only one side has.
    def side_by_side(label, listname, d, l, idbase, listkey, says_dict, says_list):
        same = d == l
        out.append("  %-25s vs %-14s %3d %s %3d %s"
                   % (label, listname, len(d), "==" if same else "!=", len(l),
                      "OK" if same else ""))
        if same:
            return
        w = max(len("dictionary"), len(listname)) + 1
        if d - l:
            out.append("                   only in the %-*s %s"
                       % (w, "dictionary:", ", ".join(sorted(d - l))))
        if l - d:
            out.append("                   only in the %-*s %s"
                       % (w, listname + ":", ", ".join(sorted(l - d))))
        for n in sorted(d - l):
            diff("%s|only_dictionary|%s" % (idbase, n), says_dict(n))
        for n in sorted(l - d):
            diff("%s|%s|%s" % (idbase, listkey, n), says_list(n))

    # --- two places that hold the same fact about tree, and disagree ---------
    # "tree can cure this" is written twice: in the triggers, which carry the
    # game's wording for each cure, and on the entries as treecures = true,
    # which dict_setup fills empty.treecurables from and which is what gets
    # cleared when a tree touch cures nothing. The second cannot be
    # derived from the first - a tree that cured nothing tells you about
    # afflictions you did NOT have - so both are real, and their disagreement
    # is a list of open questions rather than a bug to fix mechanically.
    t, tc = set(literals["tree triggers"]), set(literals["treecurables"])
    out.append("")
    out.append("  %-13s vs %-33s %3d and %3d, disagreeing in %d names"
               % ("tree triggers", "treecurables", len(t), len(tc), len(t ^ tc)))
    if t - tc:
        out.append("                   only a trigger:       %s"
                   % ", ".join(sorted(t - tc)))
    if tc - t:
        out.append("                   only in treecurables: %s"
                   % ", ".join(sorted(tc - t)))
    for n in sorted(t - tc):
        diff("tree|only_tree_list|%s" % n,
             "tree: %s has a tree-cure trigger and is not in treecurables" % n)
    for n in sorted(tc - t):
        diff("tree|only_treecurables|%s" % n,
             "tree: %s is in treecurables and has no tree-cure trigger" % n)

    # --- focus is derived from the blocks -------------------------------------
    # dict_setup fills empty.focuscurables with every entry whose focus block
    # isn't marked disabled, so there is no list to compare. What can drift is
    # the mark: a block that can never run must carry it, or an empty focus
    # rules out something a focus doesn't cure, and one that can run must not.
    # aff_defaults gives a block with no isadvisable one that can run, or one
    # that can't when it's marked
    focus_blocks = {n for n, b in bals.items() if "focus" in b}
    if len(focus_blocks) < FOCUS_BLOCK_FLOOR:
        broken.append("read only %d focus blocks, expected at least %d"
                      % (len(focus_blocks), FOCUS_BLOCK_FLOOR))
    off = []
    for n in sorted(focus_blocks):
        # Comments out first: one can hold a condition that's switched off,
        # and fear's says what the mark is for.
        cond = strip_comments(bals[n]["focus"])
        m = re.search(r"isadvisable = function\(\)(.*?)\bend\b", cond, re.S)
        never = bool(m and m.group(1).split() == ["return", "false"])
        marked = bool(re.search(r"\bdisabled\s*=\s*true\b", cond))
        if marked:
            off.append(n)
        if never != marked and (never or "isadvisable" in cond):
            broken.append("%s's focus block %s" % (n, (
                "can never run and isn't marked disabled = true, so "
                "empty.focuscurables would list it" if never else
                "is marked disabled and its isadvisable isn't a bare "
                "return false")))
    out.append("")
    out.append("  empty.focuscurables is derived by dict_setup: %d focus blocks, "
               "%d disabled (%s)"
               % (len(focus_blocks), len(off), ", ".join(off)))

    # a name written into either list by hand would be emptied away
    for listname in ("treecurables", "focuscurables"):
        m = re.search(r"empty\.%s = \{([^}]*)\}" % listname, EMPTY)
        if not m:
            broken.append("empty.%s = {} is gone from Empty_cure_handling.lua"
                          % listname)
        elif m.group(1).strip():
            broken.append(
                "empty.%s lists names by hand. dict_setup empties it and fills "
                "it from the entries, so put the fact on the entry instead"
                % listname)

    # --- cures_by_item IS derivable from shape today -------------------------
    # A block marked `def = true` puts a defence up rather than curing an
    # affliction - waterbubble eats pear for airpocket - and an empty handler
    # only ever clears afflictions, so it has nothing to say about those.
    by_item = {}
    for n, b in bals.items():
        for bal in CURE_BALANCES:
            if bal not in b:
                continue
            if re.search(r"\bdef\s*=\s*true\b", strip_comments(b[bal])):
                continue
            m = re.search(r"(eatcure|applycure|smokecure|sipcure) = \{([^}]*)\}",
                          b[bal])
            if m:
                for item in quoted(m.group(2)):
                    by_item.setdefault(item, set()).add(n)

    if len(by_item) < CURES_BY_ITEM_FLOOR:
        broken.append("derived cures for only %d items, expected at least %d"
                      % (len(by_item), CURES_BY_ITEM_FLOOR))

    # the herbs the herb loop makes handlers for, empty.herb_affs. dict_setup
    # fills each list from the entries' eatcure, so there is nothing to
    # compare: the lists ARE cures_by_item. A name written into one by hand
    # would be emptied away by dict_setup, so that is what is checked
    gen = brace_body(EMPTY, EMPTY.index(
        "{", EMPTY.index("empty.herb_affs = {")))
    derived = {m.group(1): set(quoted(m.group(2)))
               for m in re.finditer(r"(\w+) = \{([^}]*)\}", gen)}
    if len(derived) < HERB_MAP_FLOOR:
        broken.append("read only %d herbs from the empty map, expected at least %d"
                      % (len(derived), HERB_MAP_FLOOR))
    for herb in sorted(derived):
        if derived[herb]:
            broken.append(
                "empty.herb_affs.%s lists %s by hand. dict_setup fills it from "
                "the entries and empties it first, so put the cure on the "
                "entry's eatcure instead"
                % (herb, ", ".join(sorted(derived[herb]))))
    out.append("")
    out.append("  empty.herb_affs is derived by dict_setup, for %s"
               % ", ".join(sorted(derived)))

    # A later `empty.eat_<herb> = function()` SHADOWS the generated one, so a
    # derived herb that is redefined stops following the dictionary. Ginger
    # and pear exist only as hand-written handlers, and are compared below.
    empty_map = {}
    for m in re.finditer(r"^empty\.eat_(\w+) = function", EMPTY, re.M):
        herb = m.group(1)
        end = EMPTY.index("\nend", m.start())
        affs = set(quoted(EMPTY[m.start():end]))
        if herb in derived:
            out.append("  note: empty.eat_%s is redefined after the loop, so it "
                       "no longer follows the dictionary\n        live      %s"
                       % (herb, ", ".join(sorted(affs))))
            diff("shadow|%s" % herb,
                 "empty.eat_%s is generated and then redefined; live set is %s"
                 % (herb, ", ".join(sorted(affs))),
                 sorted(affs), sorted(by_item.get(herb, set())))
        empty_map[herb] = affs

    out.append("")
    for herb in sorted(empty_map):
        side_by_side("cures_by_item." + herb, "empty map",
                     by_item.get(herb, set()), empty_map[herb],
                     "cures|" + herb, "only_empty_map",
                     lambda n, h=herb: "cures: the dictionary says %s cures %s, "
                     "empty.eat_%s does not clear it" % (h, n, h),
                     lambda n, h=herb: "cures: empty.eat_%s clears %s, no "
                     "dictionary entry names %s as its cure" % (h, n, h))

    # --- the smoke handlers and the cure-line maps ---------------------------
    # empty.smoke_<pipe> holds, for a smoke that cured nothing, what
    # empty.eat_<herb> holds for an herb. The two maps in Main trigger
    # functions decide which cure in flight a cure line belongs to; they are
    # derived from the entries now, and checked further down for staying so.
    # Comments go first, because smoke_elm's quotes a smokecure field.
    smokes = {}
    for m in re.finditer(r"^empty\.smoke_(\w+) = function", EMPTY, re.M):
        end = EMPTY.index("\nend", m.start())
        smokes[m.group(1)] = set(quoted(strip_comments(EMPTY[m.start():end])))
    if len(smokes) < SMOKE_HANDLER_FLOOR:
        broken.append("read only %d smoke handlers from the empty handlers, "
                      "expected at least %d" % (len(smokes), SMOKE_HANDLER_FLOOR))

    out.append("")
    for pipe in sorted(smokes):
        side_by_side("cures_by_item." + pipe, "empty map",
                     by_item.get(pipe, set()), smokes[pipe],
                     "smokes|" + pipe, "only_empty_map",
                     lambda n, p=pipe: "smokes: the dictionary says %s cures %s, "
                     "empty.smoke_%s does not clear it" % (p, n, p),
                     lambda n, p=pipe: "smokes: empty.smoke_%s clears %s, no "
                     "dictionary entry names %s as its cure" % (p, n, p))

    # The two cure-line maps are derived from the entries when Main trigger
    # functions loads, so there is no literal left to compare. What this checks
    # instead is that the derivation is still there and that no literal came
    # back: reading nothing from a literal that has moved is a clean run that
    # compared nothing. tools/test_cure_line_maps.lua checks what it produces.
    out.append("")
    for kind in sorted(CURE_MAP_KINDS):
        derived = re.search(r"^for \w+, \w+ in pairs\(cure_groups\('%s', "
                            % kind, strip_comments(TRIG), re.M)
        literal = re.search(r"^-- normal %ss\nfor \w+, \w+ in pairs\(\{" % kind,
                            TRIG, re.M)
        out.append("  normal %-7s cure-line map: %s"
                   % (kind, "derived by cure_groups" if derived else "NOT derived"))
        if not derived:
            broken.append("the normal %s cure-line map in Main trigger functions "
                          "is no longer built by cure_groups from the dictionary"
                          % kind)
        if literal:
            broken.append("the normal %s cure-line map in Main trigger functions "
                          "is a literal table again; it has to stay derived" % kind)
    if "local function cure_groups(" not in strip_comments(TRIG):
        broken.append("cure_groups, which derives the cure-line maps, is gone "
                      "from Main trigger functions")

    return diffs, out, broken


# --------------------------------------------------------------------------

NOTE = ("Differences between what svo.dict can derive and the literals holding "
        "the same information, that are deliberate. check_derived_lists.py "
        "--baseline fails on anything not listed here, and on any of these "
        "whose nature has changed. Regenerate only when you meant to change "
        "one, in the same commit that causes it.")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--baseline", help="fail only on differences not listed here")
    ap.add_argument("--write-baseline", help="record the current differences")
    a = ap.parse_args()

    data, fails = collect()
    for f in fails:
        print("[FAIL] " + f)
    if fails:
        print("\nDERIVED LISTS FAILED - the source could not be read as expected")
        return 1

    diffs, lines, broken = compare(data)

    print("=" * 72)
    print("Derived from svo.dict, against the literals that hold it today")
    print("=" * 72)
    print()
    for line in lines:
        print(line)
    print()

    # Checked before anything is written or compared: a read below its floor
    # is a broken pattern, not a difference anyone can accept.
    if broken:
        for b in broken:
            print("[FAIL] " + b)
        if a.write_baseline:
            print("\nrefusing to record while the reading looks broken - "
                  "%s NOT written" % a.write_baseline)
        print("\nDERIVED LISTS FAILED - the source could not be read as expected")
        return 1

    if a.write_baseline:
        payload = {
            "note": NOTE,
            "accepted": sorted(diffs, key=lambda c: c["id"]),
        }
        with io.open(a.write_baseline, "w", encoding="utf-8", newline="\n") as fh:
            json.dump(payload, fh, indent=2)
            fh.write("\n")
        print("wrote %s: %d accepted differences"
              % (a.write_baseline, len(diffs)))
        return 0

    if not a.baseline:
        print("=" * 72)
        print("%d difference(s). Run with --baseline to fail only on the ones "
              "that are not expected." % len(diffs))
        print("=" * 72)
        return 1 if diffs else 0

    with io.open(a.baseline, encoding="utf-8") as fh:
        base = json.load(fh)
    accepted = {e["id"]: e["digest"] for e in base["accepted"]}

    seen, new, changed = set(), [], []
    for c in diffs:
        seen.add(c["id"])
        if c["id"] not in accepted:
            new.append(c)
        elif accepted[c["id"]] != c["digest"]:
            changed.append(c)
    gone = sorted(set(accepted) - seen)

    for c in new:
        print("[FAIL] unexpected difference: " + c["text"])
    for c in changed:
        print("[FAIL] a known difference changed: " + c["text"])
    for g in gone:
        print("[FAIL] baselined difference no longer present: " + g)
        print("           the two sides now agree here. If that was intended, "
              "regenerate the baseline.")

    bad = len(new) + len(changed) + len(gone)
    print()
    if bad == 0:
        print("DERIVED LISTS OK - every difference matches the baseline")
        print("  %d expected differences" % len(accepted))
        return 0
    print("DERIVED LISTS FAILED - %d problem(s)" % bad)
    return 1


if __name__ == "__main__":
    sys.exit(main())
