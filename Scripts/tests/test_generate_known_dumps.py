#!/usr/bin/env python3
"""Tests for generate-known-dumps.py against the made-up data beside this file."""

import datetime
import importlib.util
import json
import pathlib
import subprocess
import sys
import tempfile
import unittest
import zipfile

HERE = pathlib.Path(__file__).resolve().parent
SCRIPT = HERE.parent / "generate-known-dumps.py"
GB = HERE / "known-dumps" / "Nintendo - Game Boy (DB Export) (20261006-105659).xml"
GBC = HERE / "known-dumps" / "Nintendo - Game Boy Color (DB Export) (20261006-110346).xml"
GBA = HERE / "known-dumps" / "Nintendo - Game Boy Advance (20261006-111201).dat"



def load(path):
    spec = importlib.util.spec_from_file_location(path.stem.replace("-", "_"), path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


generator = load(SCRIPT)
age = load(HERE.parent / "check-known-dumps-age.py")


class GenerateKnownDumpsTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.dir = pathlib.Path(self.temp.name)

    def tearDown(self):
        self.temp.cleanup()

    def games(self):
        return {game["name"]: game for game in generator.generate({"gb": GB, "gbc": GBC})[0]["games"]}

    def write(self, source, text):
        path = self.dir / source.name
        path.write_text(text, encoding="utf-8")
        return path

    def test_both_systems_become_one_file_sorted_by_system_and_name(self):
        result, skipped, unlinked = generator.generate({"gb": GB, "gbc": GBC})
        self.assertEqual(
            [(s["system"], s["version"], s["games"], s["files"]) for s in result["systems"]],
            [("gb", "20261006-105659", 6, 7), ("gbc", "20261006-110346", 2, 2)],
        )
        keys = [(game["system"], game["name"]) for game in result["games"]]
        self.assertEqual(keys, sorted(keys))
        self.assertEqual(skipped, ["gb: Lost Ledger (USA) (Proto)"])
        self.assertEqual(unlinked, ["gb: Star Seed (World) (Demo) (Aftermarket) (Unl)"])

    def test_a_game_keeps_every_file_once_with_bad_copies_flagged(self):
        games = self.games()
        red = games["Pocket Critters - Red Version (USA, Europe)"]
        # Listed under both its trusted dump and a scene release, the same file counts once.
        self.assertEqual(red["files"], [{"sha1": "aa00000000000000000000000000000000000001", "size": 1048576}])
        aka = games["Pocket Critters - Aka (Japan)"]
        self.assertEqual([item.get("bad", False) for item in aka["files"]], [False, True])
        # A game No-Intro hasn't dumped itself still has its scene release's file.
        self.assertEqual(len(games["Pocket Critters - Rot (Germany)"]["files"]), 1)

    def test_structured_fields_come_from_the_archive_record(self):
        games = self.games()
        red = games["Pocket Critters - Red Version (USA, Europe)"]
        self.assertEqual((red["title"], red["region"], red["languages"]), ("Pocket Critters - Red Version", "USA, Europe", "En"))
        self.assertNotIn("aftermarket", red)
        moon = games["Moon Garden (World) (v1.1) (Aftermarket) (Unl)"]
        self.assertEqual(moon["version"], "v1.1")
        self.assertTrue(moon["aftermarket"])
        self.assertTrue(moon["unlicensed"])
        self.assertNotIn("languages", moon, "nolang is no language")
        self.assertEqual(games["Pocket Critters - Aka (Japan) (Rev 1)"]["version"], "Rev 1")
        self.assertEqual(games["Star Seed (World) (Demo) (Aftermarket) (Unl)"]["status"], "Demo")

    def test_a_parent_is_the_family_root(self):
        games = self.games()
        root = "Pocket Critters - Red Version (USA, Europe)"
        self.assertNotIn("parent", games[root])
        self.assertEqual(games["Pocket Critters - Aka (Japan)"]["parent"], root)
        # A clone of a clone points at the root, so a family is one level deep.
        self.assertEqual(games["Pocket Critters - Aka (Japan) (Rev 1)"]["parent"], root)
        self.assertEqual(games["Pocket Critters - Rot (Germany)"]["parent"], root)
        self.assertNotIn("parent", games["Star Seed (World) (Demo) (Aftermarket) (Unl)"], "a missing parent leaves it alone")
        self.assertEqual(games["Pocket Critters - Crystal Version (Europe) (Fr)"]["system"], "gbc")

    def test_the_same_input_gives_the_same_bytes_one_game_per_line(self):
        output = self.dir / "KnownDumps.json"
        runs = []
        for _ in range(2):
            subprocess.run([sys.executable, SCRIPT, "--gb", GB, "--gbc", GBC, output], check=True, capture_output=True)
            runs.append(output.read_bytes())
        self.assertEqual(runs[0], runs[1])
        written = json.loads(runs[0])
        self.assertEqual(written["source"], generator.SOURCE)
        self.assertEqual(runs[0].decode().count("\n"), len(written["games"]) + 2)

    def test_a_zip_download_reads_like_the_xml(self):
        archive = self.dir / "gb.zip"
        with zipfile.ZipFile(archive, "w") as zipped:
            zipped.write(GB, GB.name)
        self.assertEqual(generator.generate({"gb": archive, "gbc": GBC})[0], generator.generate({"gb": GB, "gbc": GBC})[0])

    def test_swapped_files_are_refused(self):
        with self.assertRaisesRegex(generator.DatError, "not the 'Nintendo - Game Boy' DB export"):
            generator.generate({"gb": GBC, "gbc": GB})

    def test_a_file_shared_by_two_games_is_refused(self):
        shared = self.write(GBC, GBC.read_text(encoding="utf-8").replace(
            "1200000000000000000000000000000000000012", "1100000000000000000000000000000000000011",
        ))
        with self.assertRaisesRegex(generator.DatError, "share the file"):
            generator.generate({"gb": GB, "gbc": shared})

    def test_the_summary_lists_added_removed_renamed_and_left_out(self):
        new, skipped, unlinked = generator.generate({"gb": GB, "gbc": GBC})
        old = json.loads(json.dumps(new))
        old["games"] = [game for game in old["games"] if not game["name"].startswith("Moon Garden")]
        old["games"].append({"name": "Gone Game (USA)", "system": "gb", "title": "Gone Game",
                             "files": [{"sha1": "ff" * 20, "size": 1}]})
        for game in old["games"]:
            if game["name"] == "Pocket Critters - Aka (Japan)":
                game["name"] = "Pocket Critters - Aka (Japan) (Old Name)"
        text = generator.summary(new, old, skipped, unlinked)
        self.assertIn("Added: 1\n- gb: Moon Garden (World) (v1.1) (Aftermarket) (Unl)", text)
        self.assertIn("Removed: 1\n- gb: Gone Game (USA)", text)
        self.assertIn("Renamed: 1\n- gb: Pocket Critters - Aka (Japan) (Old Name) -> gb: Pocket Critters - Aka (Japan)", text)
        self.assertIn("no game file in the data: 1\n- gb: Lost Ledger (USA) (Proto)", text)
        self.assertIn("kept on their own: 1\n- gb: Star Seed", text)

    def test_a_standard_dat_gives_the_fields_in_its_names(self):
        result, skipped, unlinked = generator.generate({"gba": GBA})
        games = {game["name"]: game for game in result["games"]}
        self.assertEqual([(s["system"], s["version"], s["games"], s["files"]) for s in result["systems"]],
                         [("gba", "20261006-111201", 6, 6)])
        root = "Lantern Isle (USA, Europe) (En,Fr,De) (Rev 1)"
        self.assertEqual(games[root], {
            "name": root, "system": "gba", "title": "Lantern Isle", "region": "USA, Europe",
            "languages": "En,Fr,De", "version": "Rev 1", "files": [{"sha1": "a1" * 20, "size": 4194304}],
        })
        beta = games["Lantern Isle (Japan) (Beta 2) (2003-05-01)"]
        self.assertEqual((beta["languages"], beta["status"], beta["parent"]),
                         ("Ja", "Beta 2", root), "a language the name leaves out is the region's own")
        self.assertNotIn("version", beta, "a build date isn't a version")
        pack = games["2 Games in 1 - Orchard + Quarry (Europe) (En,Fr+En,De)"]
        self.assertEqual(pack["languages"], "En,Fr,De")
        homebrew = games["Tide Clock (Blue) (World) (v1.2) (Aftermarket) (Unl)"]
        self.assertEqual((homebrew["title"], homebrew["version"]), ("Tide Clock (Blue)", "v1.2"))
        self.assertTrue(homebrew["aftermarket"] and homebrew["unlicensed"])
        bad = games["Orchard (Europe) (Unl)"]
        self.assertEqual(bad["files"], [{"sha1": "a5" * 20, "size": 1048576, "bad": True}], "[b] leaves the name")
        self.assertNotIn("languages", games["Quarry (Unknown) (Pirate)"])
        self.assertEqual(len(games["Quarry (Unknown) (Pirate)"]["files"]), 1, "only .gba files are games")
        self.assertEqual(skipped, ["gba: [BIOS] Pocket Boot ROM (World)"])
        self.assertEqual(unlinked, ["gba: Orchard (Europe) (Unl)"])

    def test_a_standard_dat_is_refused_where_the_db_export_lists_more(self):
        standard = self.dir / "Nintendo - Game Boy (20261006-105659).dat"
        standard.write_bytes(GBA.read_bytes())
        with self.assertRaisesRegex(generator.DatError, "not the 'Nintendo - Game Boy' DB export"):
            generator.generate({"gb": standard})

    def test_an_unknown_region_is_refused(self):
        odd = self.write(GBA, GBA.read_text(encoding="utf-8").replace("(World)", "(Atlantis)"))
        with self.assertRaisesRegex(generator.DatError, "gives no region"):
            generator.generate({"gba": odd})

    def test_a_system_without_new_data_keeps_its_records(self):
        both = generator.generate({"gb": GB, "gbc": GBC})[0]
        added = generator.generate({"gba": GBA}, both)[0]
        self.assertEqual([system["system"] for system in added["systems"]], ["gb", "gbc", "gba"])
        self.assertEqual([game for game in added["games"] if game["system"] != "gba"], both["games"])
        text = generator.summary(added, both, [], [])
        self.assertIn("Added: 6\n", text)
        self.assertIn("Removed: 0\n", text)

    def test_the_age_check_goes_by_the_oldest_system(self):
        data = generator.generate({"gba": GBA}, generator.generate({"gb": GB, "gbc": GBC})[0])[0]
        oldest = datetime.date(2026, 10, 6)
        self.assertIsNone(age.message(data, oldest + datetime.timedelta(days=age.MAX_AGE_DAYS)))
        text = age.message(data, oldest + datetime.timedelta(days=age.MAX_AGE_DAYS + 1))
        self.assertIn("data for Nintendo - Game Boy is from 2026-10-06, 91 days ago", text)
        self.assertIn("is empty", age.message({"games": []}, oldest))


if __name__ == "__main__":
    unittest.main()
