#!/usr/bin/env python3
"""Generate KnownDumps.json from No-Intro's data for each system.

Download "Nintendo - Game Boy", "Nintendo - Game Boy Color" and "Nintendo - Game
Boy Advance" from DAT-o-MATIC's download page in a browser, using the DB column. A
.zip holding the one .xml file works as well as the .xml itself. Never script the
download: DAT-o-MATIC bans clients it takes for bots (docs/product.md, "No-Intro
data"). A system left out keeps the records it has in the output file.

The DB export lists every file No-Intro knows for a game: its own trusted dumps,
and scene releases it hasn't dumped itself. Each game becomes one record holding
those files' SHA-1s, sizes and bad-dump flags, its parent, and the fields No-Intro
records separately from the name: title, region, languages, development status,
version, and whether it is aftermarket or unlicensed. SHA-1 is the key because
the export lacks SHA-256 for many Game Boy Color files; every file has a SHA-1.

Game Boy Advance can also come from the standard DAT, a .dat file. It lists only
No-Intro's own dumps and has no separate fields, so they are read from the name by
No-Intro's naming convention.

A clone names its parent by number. A clone whose parent the export doesn't
include stands alone and is counted in the summary. Records sort by system and
name, one per line, so the same input gives the same bytes and a refresh's diff
reads game by game. The summary printed at the end, the games added, removed and
renamed against the file being replaced, is the pull request description.

Usage: generate-known-dumps.py [--gb FILE] [--gbc FILE] [--gba FILE] <output .json>
"""

import argparse
import datetime
import io
import json
import pathlib
import re
import sys
import xml.etree.ElementTree as ElementTree
import zipfile

SOURCE = "No-Intro, DAT-o-MATIC"
SYSTEMS = (
    ("gb", "Nintendo - Game Boy"),
    ("gbc", "Nintendo - Game Boy Color"),
    ("gba", "Nintendo - Game Boy Advance"),
)
# The systems whose standard DAT is accepted. For the others it would drop the scene releases
# their DB export lists.
STANDARD_DAT_SYSTEMS = {"gba"}

# Each region a name can give, with the language No-Intro leaves out of the name when it is the
# game's only one.
REGION_LANGUAGES = {
    "Australia": "En", "Brazil": "Pt", "Canada": "En", "China": "Zh", "Denmark": "Da", "Europe": "En",
    "France": "Fr", "Germany": "De", "Greece": "El", "Hong Kong": "Zh", "Italy": "It", "Japan": "Ja",
    "Korea": "Ko", "Netherlands": "Nl", "Russia": "Ru", "Spain": "Es", "Sweden": "Sv", "Taiwan": "Zh",
    "USA": "En", "United Kingdom": "En", "Unknown": None, "World": "En",
}
LANGUAGE = r"[A-Z][a-z](?:-[A-Z][A-Za-z]+)?"
LANGUAGES = re.compile(rf"{LANGUAGE}(?:[,+]{LANGUAGE})*")
VERSION = re.compile(r"Rev \w+|[vV]\d[\w.]*")
STATUS = re.compile(r"(?:Possible )?(?:Alpha|Beta|Proto|Demo|Sample|Debug|Test Program)(?: \w+)?")


class DatError(Exception):
    pass


def read_export(path):
    """The export's file name and bytes, from the .xml or .dat, or the only one inside a .zip."""
    path = pathlib.Path(path)
    data = path.read_bytes()
    if data[:2] != b"PK":
        return path.name, data
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        names = [name for name in archive.namelist() if name.lower().endswith((".xml", ".dat"))]
        if len(names) != 1:
            raise DatError(f"{path}: expected one .xml or .dat in the archive, found {names}")
        return pathlib.PurePath(names[0]).name, archive.read(names[0])


def parse_db_export(path, system, data):
    """The export's version, its records with the number of each one's parent, the name each
    number belongs to, and the games with no file."""
    # The export puts <header> and <datafile> side by side, so they need one root to parse.
    text = re.sub(r"^\s*<\?xml[^>]*\?>", "", data.decode("utf-8"))
    root = ElementTree.fromstring(f"<export>{text}</export>")
    version = (root.findtext("header/version") or "").strip()
    games = root.findall("datafile/game")
    if not games:
        raise DatError(f"{path}: the export lists no games")

    by_number = {game.find("archive").get("number"): game.get("name") for game in games}
    records, no_files = {}, []
    for game in games:
        name = game.get("name")
        files, seen = [], set()
        for part in game.findall("source") + game.findall("release"):
            for item in part.findall("file"):
                sha1 = (item.get("sha1") or "").lower()
                if not sha1 or sha1 in seen:
                    continue
                seen.add(sha1)
                entry = {"sha1": sha1, "size": int(item.get("size"))}
                if item.get("bad") == "1":
                    entry["bad"] = True
                files.append(entry)
        if not files:
            no_files.append(name)
            continue
        archive = game.find("archive")
        record = {"name": name, "system": system, "title": archive.get("name") or name}
        # `version` is as No-Intro writes it, a revision ("Rev 1") or a version ("v1.1").
        for key, attribute in (("region", "region"), ("languages", "languages"),
                               ("status", "devstatus"), ("version", "version1")):
            if archive.get(attribute) and archive.get(attribute) != "nolang":
                record[key] = archive.get(attribute)
        if archive.get("aftermarket") == "1":
            record["aftermarket"] = True
        if archive.get("licensed") == "0":
            record["unlicensed"] = True
        record["files"] = sorted(files, key=lambda entry: entry["sha1"])
        records[name] = (record, archive.get("clone"))
    return version, records, by_number, no_files


def fields_from_name(name):
    """The title, region, languages, status, version and flags a No-Intro name gives."""
    groups = list(re.finditer(r" \(([^)]*)\)", name))
    region = next((group for group in groups if all(part in REGION_LANGUAGES for part in group[1].split(", "))), None)
    if region is None:
        raise DatError(f"{name!r} gives no region in REGION_LANGUAGES")
    fields = {"title": name[:region.start()], "region": region[1]}
    tags = [group[1] for group in groups if group.start() > region.start()]
    for key, pattern in (("languages", LANGUAGES), ("status", STATUS), ("version", VERSION)):
        value = next((tag for tag in tags if pattern.fullmatch(tag)), None)
        if key == "languages":
            # A compilation joins its games' languages with "+", repeating the ones they share.
            languages = re.split("[,+]", value) if value else [REGION_LANGUAGES[part] for part in region[1].split(", ")]
            value = ",".join(dict.fromkeys(language for language in languages if language))
        if value:
            fields[key] = value
    if "Aftermarket" in tags:
        fields["aftermarket"] = True
    if "Unl" in tags:
        fields["unlicensed"] = True
    return fields


def parse_standard_dat(path, system, data):
    """What `parse_db_export` gives, from the standard DAT. Only files with the system's own
    extension are games: the DAT also lists boot ROMs."""
    root = ElementTree.fromstring(data)
    version = (root.findtext("header/version") or "").strip()
    games = root.findall("game")
    if not games:
        raise DatError(f"{path}: the DAT lists no games")
    records, by_number, no_files = {}, {}, []
    for game in games:
        # The DAT marks a bad dump in the name too, which the DB export doesn't.
        name = game.get("name").removesuffix(" [b]")
        files = []
        for item in game.findall("rom"):
            if not item.get("name").endswith(f".{system}"):
                continue
            entry = {"sha1": item.get("sha1").lower(), "size": int(item.get("size"))}
            if item.get("status") == "baddump":
                entry["bad"] = True
            files.append(entry)
        if not files:
            no_files.append(name)
            continue
        if name in records:
            raise DatError(f"{path}: {name!r} is listed twice")
        by_number[game.get("id")] = name
        record = {"name": name, "system": system, **fields_from_name(name)}
        record["files"] = sorted(files, key=lambda entry: entry["sha1"])
        records[name] = (record, game.get("cloneofid"))
    return version, records, by_number, no_files


def parse_system(path, system, dat_name):
    """The data's version, its game records, the games with no file, and the clones whose parent
    is missing."""
    file_name, data = read_export(path)
    if file_name.startswith(f"{dat_name} (DB Export)"):
        parse = parse_db_export
    elif system in STANDARD_DAT_SYSTEMS and re.match(re.escape(dat_name) + r" \(\d{8}-\d{6}\)", file_name):
        parse = parse_standard_dat
    else:
        raise DatError(f"{path}: {file_name!r} is not the {dat_name!r} DB export")
    version, records, by_number, no_files = parse(path, system, data)

    # A parent is the family's root: follow clones of clones, and stop at one that's missing.
    unlinked = []
    for name, (record, clone) in records.items():
        parent, visited = None, {name}
        while clone and clone != "P":
            name_of_parent = by_number.get(clone)
            if name_of_parent not in records or name_of_parent in visited:
                break
            parent = name_of_parent
            visited.add(parent)
            clone = records[parent][1]
        if clone and clone != "P" and parent is None:
            unlinked.append(name)
        if parent:
            record["parent"] = parent
    return version, [record for record, _ in records.values()], no_files, unlinked


def generate(paths, old=None, today=None):
    """The file's contents from the data at `paths`, by system. A system without a path keeps what
    it has in `old`."""
    systems, games, skipped, unlinked = [], [], [], []
    for system, name in SYSTEMS:
        if system not in paths:
            systems += [entry for entry in (old or {}).get("systems", []) if entry["system"] == system]
            games += [game for game in (old or {}).get("games", []) if game["system"] == system]
            continue
        version, records, no_files, orphans = parse_system(paths[system], system, name)
        systems.append({
            "system": system, "dat": name, "version": version, "games": len(records),
            "files": sum(len(record["files"]) for record in records),
        })
        games += records
        skipped += [f"{system}: {game}" for game in no_files]
        unlinked += [f"{system}: {game}" for game in orphans]

    owners = {}
    for game in games:
        for item in game["files"]:
            other = owners.setdefault(item["sha1"], game)
            if other is not game:
                raise DatError(f"{game['name']!r} and {other['name']!r} share the file {item['sha1']}")

    return {
        "source": SOURCE,
        "generated": (today or datetime.date.today()).isoformat(),
        "systems": systems,
        "games": sorted(games, key=lambda game: (game["system"], game["name"])),
    }, skipped, unlinked


def summary(new, old, skipped, unlinked):
    """What changed against the file being replaced, for the pull request."""
    def by_file(data):
        return {item["sha1"]: f"{game['system']}: {game['name']}"
                for game in (data or {}).get("games", []) for item in game["files"]}
    old_files, new_files = by_file(old), by_file(new)
    old_names, new_names = set(old_files.values()), set(new_files.values())
    renamed = sorted({
        (old_files[key], new_files[key]) for key in new_files.keys() & old_files.keys()
        if old_files[key] != new_files[key]
    })
    renamed_from = {before for before, _ in renamed}
    renamed_to = {after for _, after in renamed}
    added = sorted(new_names - old_names - renamed_to)
    removed = sorted(old_names - new_names - renamed_from)
    lines = ["No-Intro data " + ", ".join(
        f"{s['dat']} {s['version']} ({s['games']} games, {s['files']} files)" for s in new["systems"]
    ) + "."]
    for title, items in (("Added", added), ("Removed", removed)):
        lines.append(f"\n{title}: {len(items)}")
        lines += [f"- {item}" for item in items]
    lines.append(f"\nRenamed: {len(renamed)}")
    lines += [f"- {before} -> {after}" for before, after in renamed]
    if skipped:
        lines.append(f"\nLeft out, no game file in the data: {len(skipped)}")
        lines += [f"- {item}" for item in skipped]
    if unlinked:
        lines.append(f"\nClones whose parent the data doesn't include, kept on their own: {len(unlinked)}")
        lines += [f"- {item}" for item in unlinked]
    return "\n".join(lines)


def render(data):
    """JSON with one game per line: compact, and a refresh's diff shows each game changed."""
    head = {key: value for key, value in data.items() if key != "games"}
    lines = [json.dumps(head, ensure_ascii=False)[:-1] + ', "games": [']
    rows = [json.dumps(game, ensure_ascii=False, separators=(",", ":")) for game in data["games"]]
    lines += [row + ("," if index < len(rows) - 1 else "") for index, row in enumerate(rows)]
    lines.append("]}")
    return "\n".join(lines) + "\n"


def main(argv):
    parser = argparse.ArgumentParser(description="Generate KnownDumps.json from No-Intro's data.")
    for system, name in SYSTEMS:
        parser.add_argument(f"--{system}", metavar="FILE", help=f"the data for {name}")
    parser.add_argument("output", type=pathlib.Path)
    arguments = parser.parse_args(argv[1:])
    paths = {system: getattr(arguments, system) for system, _ in SYSTEMS if getattr(arguments, system)}
    if not paths:
        parser.error("give the data for at least one system")
    output = arguments.output
    try:
        old = json.loads(output.read_text(encoding="utf-8")) if output.exists() else None
        new, skipped, unlinked = generate(paths, old)
    except (DatError, ElementTree.ParseError, OSError, ValueError, zipfile.BadZipFile) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    output.write_text(render(new), encoding="utf-8")
    print(summary(new, old, skipped, unlinked))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
