#!/usr/bin/env python3
"""Writes the committed real-loop check recordings (assets/recordings/*.kkkrec, ADR 0029).

Deterministic (seeded). Re-run only to change the sessions; then update the expected hashes in
tests/replay/realloop_test.odin (`make realloop` prints the new ones). Each action is (notation, hold_frames) pairs; the pad keeps its value until the next line.
"""
import random
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "assets" / "recordings"
TOUR_GAP = 40  # tours wait for the longest recovery so every move really starts
GAP = 14  # neutral frames after an attack so the next one is not a cancel / string by accident


def mv(n, hold=3, gap=GAP):
    return [(n, hold), ("n", gap)]


def string(*steps, spacing=8, gap=GAP):
    """Each press then `spacing` neutral frames (inside the link window). A step may be (notation, spacing) for a
    string whose window is later than the default (b+2,1 needs state frame 17..29, d/b+2,2 18..28 ...)."""
    out = []
    for s in steps:
        s, sp = s if isinstance(s, tuple) else (s, spacing)
        out += [(s, 3), ("n", sp)]
    return out + [("n", gap)]


MOVEMENT = {
    "walk_f": [("f", 40), ("n", 6)],
    "walk_b": [("b", 40), ("n", 6)],
    "dash": [("f", 2), ("n", 2), ("f", 18), ("n", 14)],
    "backdash": [("b", 2), ("n", 2), ("b", 12), ("n", 14)],
    "run": [("f", 2), ("n", 2), ("f", 70), ("n", 10)],
    "sidestep_u": [("u", 2), ("n", 20)],
    "sidestep_d": [("d", 2), ("n", 20)],
    "sidewalk": [("u", 40), ("n", 8)],
    "crouch": [("d", 45), ("n", 8)],
    "crouch_f": [("d/f", 30), ("n", 8)],
    "jump": [("u", 3), ("n", 40)],
    "jump_f": [("u/f", 3), ("n", 40)],
    "jump_b": [("u/b", 3), ("n", 40)],
}
SINGLES = ["1", "2", "3", "4"]
DIRECTIONAL = ["d/f+1", "d/f+2", "f+2", "b+2", "b+1", "d+1", "d/b+2", "f+3", "f+4", "d+3", "d+4", "d/b+4",
               "b+3", "b+4", "d/f+3", "d/f+4", "d/b+1", "d/b+3", "f+1", "u/f+3", "u+4"]
STRINGS = {
    "1,2": ["1", "2"], "2,1": ["2", "1"], "b+2,1": [("b+2", 19), "1"], "d/b+2,2": [("d/b+2", 17), "2"],
    "d+3,3": [("d+3", 17), "3"], "d/f+3,3": ["d/f+3", "3"], "f+3~3": ["f+3", "3"], "1,2,3": ["1", "2", "3"],
    "1,2,4": ["1", "2", "4"], "2,2,3": ["2", "2", "3"], "d/f+1,2": ["d/f+1", "2"], "f+2,1,2": ["f+2", "1", "2"],
    "3,4": ["3", "4"], "4,3": ["4", "3"], "d/f+4,3": ["d/f+4", "3"], "1,4": ["1", "4"], "2,3": ["2", "3"],
    "1,d+3": ["1", "d+3"], "1,3,4": ["1", "3", "4"], "1,3,2": ["1", "3", "2"], "1,3,2,1": ["1", "3", "2", "1"],
    "1,3,2,1,4": ["1", "3", "2", "1", "4"], "2,4": ["2", "4"], "2,1,4": ["2", "1", "4"], "d/f+1,4": ["d/f+1", "4"],
    "d/b+2,3": [("d/b+2", 17), "3"], "d/b+2,2,3": [("d/b+2", 17), ("2", 10), "3"], "3,1": ["3", "1"], "3,1,4": ["3", "1", "4"],
    "3,3": ["3", "3"], "f+4,4": ["f+4", "4"], "b+1,2": ["b+1", "2"], "d+1,2": ["d+1", "2"],
}
CHORDS = ["1+2", "f+1+2", "d/f+1+2", "b+1+2", "3+4", "d+3+4"]
RESERVED = ["1+3", "2+4", "1+4", "2+3"]
DEFENCE = {
    "block_stand": [("b", 30), ("n", 4)],
    "block_crouch": [("d/b", 30), ("n", 4)],
    "block_tap": [("b", 12), ("n", 3), ("b", 12), ("n", 4)],
}


class Pad:
    def __init__(self):
        self.seq = []

    def add(self, steps):
        self.seq += steps

    def length(self):
        return sum(h for _, h in self.seq)

    def pad_to(self, n):
        if self.length() < n:
            self.seq.append(("n", n - self.length()))


def lines(p1, p2, length):
    out = ["kkk-rec 2", f"length {length}"]
    cmds = []
    for who, pad in (("P1", p1), ("P2", p2)):
        f, last = 0, None
        for n, h in pad.seq:
            if f >= length:
                break
            if n != last:
                cmds.append((f, who, n))
                last = n
            f += h
    cmds.sort(key=lambda c: (c[0], c[1]))
    return out + [f"{f} {w} {n}" for f, w, n in cmds]


def build(name, seed, offence, defence_player, length):
    """offence = 0 (P1 attacks) / 1 (P2 attacks) / 2 (both take turns)."""
    rng = random.Random(seed)
    pads = [Pad(), Pad()]
    bag = []
    for n in SINGLES + DIRECTIONAL + CHORDS + RESERVED:
        bag.append(mv(n))
    for s in STRINGS.values():
        bag.append(string(*s))
        bag.append(string(*s, spacing=5))
    for m in MOVEMENT.values():
        bag.append(m)
    for d in DEFENCE.values():
        bag.append(d)
    # deterministic order (moves, then strings, then movement); each recording starts at its own rotation,
    # each attacker walks the bag with its own index, so the three recordings together cover every move
    k = (seed * 7) % len(bag)
    bag = bag[k:] + bag[:k]
    idx = [0, len(bag) // 2]
    while min(p.length() for p in pads) < length:
        # the attacker is whoever is shorter; the other one defends / moves
        a = 0 if pads[0].length() <= pads[1].length() else 1
        if offence != 2 and a != offence:
            # the defender: block, crouch-block, or a small step
            pads[a].add(rng.choice([DEFENCE["block_stand"], DEFENCE["block_crouch"], DEFENCE["block_tap"],
                                    MOVEMENT["walk_b"], MOVEMENT["backdash"], MOVEMENT["sidestep_u"], [("n", 30)]]))
        else:
            pads[a].add(bag[idx[a] % len(bag)])
            if rng.random() < 0.35:
                pads[a].add(rng.choice(list(MOVEMENT.values())))
            idx[a] += 1
    for p in pads:
        p.pad_to(length)
    (OUT / f"{name}.kkkrec").write_text("\n".join(lines(*pads, length)) + "\n")


def tour(name, first):
    """Every move, chord and string once: fighter `first` performs the first half, the other fighter the second half,
    while the opponent holds back-block (crouch-block every third action). Deterministic and independent of the
    opponent's behaviour. Singles wait 56 frames (the longest recovery), strings 40."""
    pads = [Pad(), Pad()]
    acts = [mv(n, gap=56) for n in SINGLES + DIRECTIONAL + CHORDS + RESERVED]
    acts += [string(*v, gap=40) for v in STRINGS.values()]
    for j, a in enumerate(acts):
        who = first if j < len(acts) // 2 else 1 - first
        pads[who].add(a)
        pads[1 - who].add([("d/b" if j % 3 == 2 else "b", sum(h for _, h in a))])
    n = max(p.length() for p in pads)
    for p in pads:
        p.pad_to(n)
    (OUT / f"{name}.kkkrec").write_text("\n".join(lines(*pads, n)) + "\n")


def control_feel(name):
    """ADR 0031: the control-feel session. A knockdown and a wake roll first (the loop the random sessions only reach by accident), then for
    each fighter in turn: a jab and f,f pressed inside its recovery (buffered dash), a jab then Up in the recovery (buffered jump), b,b in the
    recovery (buffered backdash), d,d (buffered sidestep), a move from a held crouch (d+1, d/b+2, d/f+1), a reserved pair 1 then 1+3 one frame
    apart (the cancelled single), a chord 1+2, while the other fighter blocks. Deterministic, no randomness."""
    pads = [Pad(), Pad()]
    pads[0].add([("f", 60), ("n", 3), ("d/b+3", 3), ("n", 150)])
    pads[1].add([("n", 140), ("f", 3), ("n", 100)])
    pads[0].pad_to(max(p.length() for p in pads))
    pads[1].pad_to(pads[0].length())
    drill = (
        [("1", 3), ("n", 17), ("f", 2), ("n", 2), ("f", 18), ("n", 30)]  # jab, f,f in the recovery
        + [("2", 3), ("n", 19), ("u", 3), ("n", 45)]  # right jab, Up in the recovery
        + [("1", 3), ("n", 17), ("b", 2), ("n", 2), ("b", 14), ("n", 30)]  # jab, b,b in the recovery
        + [("1", 3), ("n", 15), ("d", 2), ("n", 2), ("d", 2), ("n", 40)]  # jab, d,d in the recovery
        + [("d", 30), ("d+1", 3), ("n", 40)]  # d+1 from a held crouch
        + [("d/b", 30), ("d/b+2", 3), ("n", 40)]  # d/b+2 from a held crouch block
        + [("d/f", 30), ("d/f+1", 3), ("n", 40)]  # d/f+1 from a crouch walk
        + [("1", 1), ("1+3", 1), ("n", 40)]  # a reserved pair one frame apart: the single is taken back
        + [("3", 1), ("n", 1), ("2+3", 1), ("n", 40)]  # the same two frames apart
        + [("1+2", 3), ("n", 40), ("1", 1), ("2", 1), ("n", 40)]  # a chord, and a chord forgiveness
    )
    n_drill = sum(h for _, h in drill)
    for who in (0, 1):
        pads[who].add(drill)
        pads[1 - who].add([("b", n_drill)])
    n = max(p.length() for p in pads)
    for p in pads:
        p.pad_to(n)
    (OUT / f"{name}.kkkrec").write_text("\n".join(lines(*pads, n)) + "\n")


def stance_attacks(name):
    """ADR 0034: the Phase 6a stance rows. A full crouch (d held 30 frames), then WS+1, WS+2, WS+4 (d released with the button) and FC.d/f+4
    (d/f held), for each fighter in turn, once against a standing guard and once against a neutral defender, with a walk in between so the
    spacing holds. Deterministic."""
    pads = [Pad(), Pad()]
    pads[0].add([("f", 60), ("n", 10)])
    pads[1].add([("n", 70)])
    one = [("f", 12), ("n", 4)]
    for b in ("1", "2", "4"):
        one += [("d", 30), (b, 3), ("n", 45), ("f", 10)]
    one += [("d", 30), ("d/f+4", 3), ("n", 60), ("f", 10)]
    one += [("d", 30), ("n", 2), ("1", 3), ("n", 45)]  # d released first, then the jab inside the Rising window
    one += [("n", 20)]
    n_one = sum(h for _, h in one)
    for who in (0, 1):
        pads[who].add(one + one)
        pads[1 - who].add([("b", n_one), ("n", n_one)])  # a standing guard for the first pass, a neutral defender for the second
    n = max(p.length() for p in pads)
    for p in pads:
        p.pad_to(n)
    (OUT / f"{name}.kkkrec").write_text("\n".join(lines(*pads, n)) + "\n")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    build("p1_offence", 11, 0, 1, 2400)
    build("p2_offence", 23, 1, 0, 2400)
    build("mixed_session", 37, 2, None, 3000)
    tour("tour", 0)
    control_feel("control_feel")
    stance_attacks("stance_attacks")
