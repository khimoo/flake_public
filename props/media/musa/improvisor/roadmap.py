"""MusicXML のリードシートを演奏順のコード進行に直し、Impro-Visor の分析を JSON で出力する。"""

import argparse
import json
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

DRIVER, VERSION = sys.argv[1:3]
SLOTS_PER_QUARTER = 120
SUFFIXES = {
    "major": "", "minor": "m", "augmented": "+", "diminished": "o",
    "dominant": "7", "dominant-seventh": "7", "dominant-ninth": "7", "dominant-11th": "7", "dominant-13th": "7",
    "major-seventh": "M7", "major-ninth": "M7", "major-13th": "M7",
    "minor-seventh": "m7", "minor-ninth": "m7", "minor-11th": "m7", "minor-13th": "m7",
    "half-diminished": "m7b5", "diminished-seventh": "o7", "major-minor": "mM7",
    "major-sixth": "6", "minor-sixth": "m6", "suspended-fourth": "7sus4", "suspended-second": "sus2",
}


def number(element, path, default=0):
    text = element.findtext(path) if element is not None else None
    return float(text) if text and text.strip() else default


def symbol(harmony):
    """Impro-Visor のコード名。N.C. は None。"""
    kind = harmony.findtext("kind", "major").strip()
    if kind == "none":
        return None
    suffix = SUFFIXES[kind]
    if suffix == "m7" and any(
        number(d, "degree-value") == 5 and number(d, "degree-alter") == -1 for d in harmony.iter("degree")
    ):
        suffix = "m7b5"
    alter = int(number(harmony, "root/root-alter"))
    return harmony.findtext("root/root-step").strip() + ("#" * alter or "b" * -alter) + suffix


def read_measures(part):
    measures, divisions, beats, beat_type = [], 1, 4, 4
    ending = None
    for element in part.findall("measure"):
        divisions = number(element, "attributes/divisions", divisions)
        beats = number(element, "attributes/time/beats", beats)
        beat_type = number(element, "attributes/time/beat-type", beat_type)
        at = extent = 0
        chords = []
        for child in element:
            length = number(child, "duration") / divisions
            if child.tag == "harmony":
                position = at + number(child, "offset") / divisions
                chords.append((position, symbol(child), child.get("type") == "alternate"))
            elif child.tag == "backup":
                at -= length
            elif child.tag == "forward" or child.tag == "note" and child.find("chord") is None:
                at += length
                extent = max(extent, at)
        pickup = element.get("implicit") == "yes"
        for mark in element.findall("barline/ending[@type='start']"):
            ending = [int(n) for n in mark.get("number").replace(",", " ").split()]
        repeat = element.find("barline/repeat[@direction='backward']")
        measures.append({
            "chords": sorted(chords, key=lambda chord: chord[0]),
            "length": extent if pickup and extent else max(extent, beats * 4 / beat_type),
            "pickup": pickup,
            "mark": element.find("direction/direction-type/rehearsal") is not None,
            "ending": ending,
            "forward": element.find("barline/repeat[@direction='forward']") is not None,
            "times": int(repeat.get("times", 2)) if repeat is not None else 0,
        })
        if any(mark.get("type") in ("stop", "discontinue") for mark in element.findall("barline/ending")):
            ending = None
    return measures


def played(measures):
    """繰り返しと括弧を展開した、演奏順の小節。"""
    order, first, turn, i = [], 0, 1, 0
    while i < len(measures):
        measure = measures[i]
        following = measures[i + 1] if i + 1 < len(measures) else None
        if measure["forward"]:
            first = i
        if not measure["ending"] or turn in measure["ending"]:
            order.append(measure)
        i += 1
        if measure["times"] and turn < measure["times"]:
            turn, i = turn + 1, first
        elif measure["times"]:
            first = i
            if not (following and following["ending"]):
                turn = 1
        elif measure["ending"] and not (following and following["ending"]):
            turn = 1
    return order


def progression(bars, alternate):
    """画面の小節番号と拍（0 から）を付けたコード進行。同じコードが続くところは1つにまとめる。"""
    chords, last = [], None
    first_bar = 0 if bars[0]["pickup"] else 1
    for bar, measure in enumerate(bars, first_bar):
        if measure["mark"] and chords:
            chords[-1]["end"] = True
        here = {}
        for position, name, is_alternate in measure["chords"]:
            if position not in here or is_alternate and alternate:
                here[position] = name
        starts = sorted(here)
        if last and (not starts or starts[0] > 0):
            last["length"] += starts[0] if starts else measure["length"]
        for start, stop in zip(starts, starts[1:] + [measure["length"]]):
            name = here[start]
            if name is None:
                last = None
            elif last and last["symbol"] == name and "end" not in last:
                last["length"] += stop - start
            else:
                last = {"symbol": name, "bar": bar, "beat": start, "length": stop - start}
                chords.append(last)
    return chords


def analyze(chords):
    lines = [
        f"{c['symbol']} {round(c['length'] * SLOTS_PER_QUARTER)}{' end' if c.pop('end', False) else ''}\n" for c in chords
    ]
    result = subprocess.run([DRIVER], input="".join(lines), text=True, stdout=subprocess.PIPE, check=True)
    return {"chords": chords, **json.loads(result.stdout)}


parser = argparse.ArgumentParser(prog="improvisor-roadmap", description=__doc__)
parser.add_argument("musicxml", type=Path)
source = parser.parse_args(sys.argv[3:]).musicxml
bars = played(read_measures(ET.parse(source).getroot().find("part")))
variants = {"main": analyze(progression(bars, False))}
if any(alternate for bar in bars for _, _, alternate in bar["chords"]):
    variants["alternate"] = analyze(progression(bars, True))
json.dump({"v": 1, "analyzer": VERSION, "variants": variants}, sys.stdout, ensure_ascii=False)
print()
