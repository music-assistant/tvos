"""Tests for lokalise_catalog.py."""

import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import lokalise_catalog

CATALOG = Path(__file__).parent.parent / "MusicAssistant" / "Localizable.xcstrings"


def text(value, state="translated"):
    """Return a localization with a single text."""
    return {"stringUnit": {"state": state, "value": value}}


def plural(one, other, state="translated"):
    """Return a localization with a singular and a plural form."""
    return {"variations": {"plural": {"one": text(one, state), "other": text(other, state)}}}


def points(value, one, other, state="translated"):
    """Return a localization in which the `points` count is substituted into the text."""
    return {
        **text(value, state),
        "substitutions": {
            "points": {"argNum": 2, "formatSpecifier": "lld", **plural(one, other, state)}
        },
    }


ENGLISH = {
    "%@ of %@": text("%1$@ of %2$@", "new"),
    "%@ wins with %lld points": points("%1$@ wins with %#@points@", "%arg point", "%arg points"),
    "%lld players": plural("%lld player", "%lld players"),
}


def repo_catalog():
    """Return a catalog with every kind of entry the app has."""
    return {
        "sourceLanguage": "en",
        "strings": {
            "%@ of %@": {"comment": "Position", "localizations": {"en": ENGLISH["%@ of %@"]}},
            "%@ wins with %lld points": {
                "localizations": {"en": ENGLISH["%@ wins with %lld points"]}
            },
            "%lld": {"shouldTranslate": False},
            "%lld correct": {},
            "%lld players": {"localizations": {"en": ENGLISH["%lld players"]}},
            "Back": {},
            "Gone": {"extractionState": "stale"},
        },
        "version": "1.0",
    }


def download(**translations):
    """Return a Lokalise download; each language maps its keys to localizations."""
    strings = {}
    for key in ("Back", *ENGLISH):
        # The source text differs from the catalog's, so a test notices when it is taken over.
        strings[key] = {"localizations": {"en": text("English from Lokalise")}}
    for code, localizations in translations.items():
        for key, localization in localizations.items():
            strings.setdefault(key, {"localizations": {}})["localizations"][code] = localization
    return {"sourceLanguage": "en", "strings": strings, "version": "1.0"}


class SerializeTests(unittest.TestCase):
    def test_reproduces_the_app_catalog(self):
        raw = CATALOG.read_bytes()
        self.assertEqual(lokalise_catalog.serialize(json.loads(raw)).encode(), raw)


class SourceTests(unittest.TestCase):
    def setUp(self):
        self.strings = lokalise_catalog.source_catalog(repo_catalog())["strings"]

    def test_uses_the_key_when_no_source_text_is_stored(self):
        self.assertEqual(self.strings["Back"], {"localizations": {"en": text("Back")}})

    def test_keeps_stored_source_texts(self):
        for key, english in ENGLISH.items():
            with self.subTest(key):
                self.assertEqual(self.strings[key]["localizations"], {"en": english})

    def test_keeps_the_comment(self):
        self.assertEqual(self.strings["%@ of %@"]["comment"], "Position")

    def test_leaves_out_translations(self):
        catalog = repo_catalog()
        catalog["strings"]["Back"] = {"localizations": {"nl": text("Terug")}}
        strings = lokalise_catalog.source_catalog(catalog)["strings"]
        self.assertEqual(strings["Back"], {"localizations": {"en": text("Back")}})

    def test_leaves_out_untranslatable_and_stale_strings(self):
        self.assertEqual(repo_catalog()["strings"].keys() - self.strings.keys(), {"%lld", "Gone"})


class MergeTests(unittest.TestCase):
    def test_adds_translations_as_translated(self):
        cases = {
            "Back": lambda state: text("Terug", state),
            "%lld players": lambda state: plural("%lld speler", "%lld spelers", state),
            "%@ wins with %lld points": lambda state: points(
                "%1$@ wint met %#@points@", "%arg punt", "%arg punten", state
            ),
        }
        dutch = {key: localization("new") for key, localization in cases.items()}
        merged = lokalise_catalog.merge_translations(repo_catalog(), download(nl=dutch))
        for key, localization in cases.items():
            with self.subTest(key):
                self.assertEqual(
                    merged["strings"][key]["localizations"]["nl"], localization("translated")
                )

    def test_keeps_the_source_language(self):
        dutch = {key: text("Nederlands") for key in ("Back", *ENGLISH)}
        merged = lokalise_catalog.merge_translations(repo_catalog(), download(nl=dutch))
        self.assertEqual(merged["strings"]["Back"]["localizations"], {"nl": text("Nederlands")})
        for key, english in ENGLISH.items():
            with self.subTest(key):
                self.assertEqual(merged["strings"][key]["localizations"]["en"], english)

    def test_ignores_unknown_strings(self):
        merged = lokalise_catalog.merge_translations(
            repo_catalog(), download(nl={"Back": text("Terug"), "Unknown": text("Onbekend")})
        )
        self.assertEqual(merged["strings"].keys(), repo_catalog()["strings"].keys())

    def test_removes_a_language_that_is_not_in_the_download(self):
        catalog = lokalise_catalog.merge_translations(
            repo_catalog(), download(nl={"Back": text("Terug")}, de={"Back": text("Zurück")})
        )
        self.assertEqual(list(catalog["strings"]["Back"]["localizations"]), ["de", "nl"])
        merged = lokalise_catalog.merge_translations(
            catalog, download(nl={"Back": text("Terug")})
        )
        self.assertEqual(merged["strings"]["Back"]["localizations"], {"nl": text("Terug")})

    def test_leaves_out_translations_of_strings_that_are_not_uploaded(self):
        dutch = {key: text("Nederlands") for key in ("%lld", "Gone", "Back")}
        merged = lokalise_catalog.merge_translations(repo_catalog(), download(nl=dutch))
        self.assertEqual(merged["strings"]["%lld"], {"shouldTranslate": False})
        self.assertEqual(merged["strings"]["Gone"], {"extractionState": "stale"})
        self.assertIn("nl", merged["strings"]["Back"]["localizations"])

    def test_keeps_a_plural_translation_of_a_text_without_plural(self):
        polish = plural("%lld poprawna", "%lld poprawnych")
        merged = lokalise_catalog.merge_translations(
            repo_catalog(), download(pl={"%lld correct": polish})
        )
        self.assertEqual(merged["strings"]["%lld correct"]["localizations"], {"pl": polish})

    def test_leaves_out_a_half_translated_substitution(self):
        key = "%@ wins with %lld points"
        whole = points("%1$@ wint met %#@points@", "%arg punt", "%arg punten")
        halves = {
            "text": {"stringUnit": whole["stringUnit"]},
            "substitution": {"substitutions": whole["substitutions"]},
        }
        for name, half in halves.items():
            with self.subTest(name):
                merged = lokalise_catalog.merge_translations(
                    repo_catalog(), download(nl={key: half, "Back": text("Terug")})
                )
                self.assertNotIn("nl", merged["strings"][key]["localizations"])
                self.assertIn("nl", merged["strings"]["Back"]["localizations"])

    def test_leaves_out_a_plural_with_an_open_form(self):
        open_forms = {
            "%lld players": plural("%lld speler", ""),
            "%@ wins with %lld points": points("%1$@ wint met %#@points@", "%arg punt", ""),
        }
        merged = lokalise_catalog.merge_translations(
            repo_catalog(), download(nl={**open_forms, "Back": text("Terug")})
        )
        for key in open_forms:
            with self.subTest(key):
                self.assertNotIn("nl", merged["strings"][key]["localizations"])
        self.assertIn("nl", merged["strings"]["Back"]["localizations"])

    def test_leaves_out_a_translation_with_other_variables(self):
        cases = {
            "renamed": ("%lld correct", text("{0} goed")),
            "other type": ("%lld correct", text("%@ goed")),
            "other type in a plural form": ("%lld players", plural("%lld speler", "%@ spelers")),
            "other type at a position": ("%@ of %@", text("%2$@ van %1$lld")),
            "dropped": ("%@ of %@", text("%1$@")),
            "renamed in every plural form": (
                "%lld players", plural("{0} speler", "{0} spelers")
            ),
            "dropped from the general plural form": (
                "%lld players", plural("één speler", "spelers")
            ),
            "dropped from a plural form for many": (
                "%lld players",
                {"variations": {"plural": {"many": text("spelers"), "other": text("%lld")}}},
            ),
            "dropped substitution": (
                "%@ wins with %lld points", points("%1$@ wint", "%arg punt", "%arg punten")
            ),
            "renamed substitution": (
                "%@ wins with %lld points",
                points("%1$@ wint met %#@punten@", "%arg punt", "%arg punten"),
            ),
            "renamed in every form of a substitution": (
                "%@ wins with %lld points",
                points("%1$@ wint met %#@points@", "{0} punt", "{0} punten"),
            ),
            "translated number of a substitution": (
                "%@ wins with %lld points",
                points("%1$@ wint met %#@points@", "%arg punt", "%aantal punten"),
            ),
            "other type in a substitution": (
                "%@ wins with %lld points",
                points("%1$@ wint met %#@points@", "%arg punt", "%lld punten"),
            ),
            "stray percent sign": ("%lld correct", text("%lld goed, 100% ok")),
        }
        for name, (key, dutch) in cases.items():
            with self.subTest(name):
                catalog, translations = repo_catalog(), download(nl={key: dutch})
                merged = lokalise_catalog.merge_translations(catalog, translations)
                self.assertNotIn("nl", merged["strings"][key].get("localizations", {}))
                self.assertEqual(
                    lokalise_catalog.refused_translations(catalog, translations), [("nl", key)]
                )

    def test_keeps_a_translation_with_the_same_variables(self):
        cases = {
            "reordered": ("%@ of %@", text("%2$@, daarvan %1$@")),
            "without positions": ("%@ of %@", text("%@ van %@")),
            "literal percent sign": ("%lld correct", text("%lld goed, 100%% ok")),
            "plural form without its number": (
                "%lld players", plural("één speler", "%lld spelers")
            ),
            "reordered substitution without its number": (
                "%@ wins with %lld points",
                points("%#@points@ voor %1$@", "één punt", "%arg punten"),
            ),
        }
        for name, (key, dutch) in cases.items():
            with self.subTest(name):
                catalog, translations = repo_catalog(), download(nl={key: dutch})
                merged = lokalise_catalog.merge_translations(catalog, translations)
                localizations = merged["strings"][key].get("localizations", {})
                self.assertEqual(localizations.get("nl"), dutch)
                self.assertEqual(
                    lokalise_catalog.refused_translations(catalog, translations), []
                )

    def test_keeps_a_number_in_a_form_that_the_source_says_in_words(self):
        catalog = repo_catalog()
        catalog["strings"]["%lld players"]["localizations"]["en"] = plural(
            "One player", "%lld players"
        )
        russian = {"%lld players": plural("%lld игрок", "%lld игроков")}
        merged = lokalise_catalog.merge_translations(catalog, download(ru=russian))
        self.assertEqual(
            merged["strings"]["%lld players"]["localizations"]["ru"], russian["%lld players"]
        )

    def test_strips_whitespace_that_the_source_text_does_not_have(self):
        spaced = {
            "Back": text(" Terug\n"),
            "%lld players": plural(" %lld speler", " %lld spelers"),
            "%@ wins with %lld points": points(
                " %1$@ wint met %#@points@", " %arg punt", " %arg punten"
            ),
        }
        stripped = {
            "Back": text("Terug"),
            "%lld players": plural("%lld speler", "%lld spelers"),
            "%@ wins with %lld points": points(
                "%1$@ wint met %#@points@", "%arg punt", "%arg punten"
            ),
        }
        merged = lokalise_catalog.merge_translations(repo_catalog(), download(nl=spaced))
        for key, dutch in stripped.items():
            with self.subTest(key):
                self.assertEqual(merged["strings"][key]["localizations"]["nl"], dutch)

    def test_keeps_whitespace_when_the_source_text_has_it(self):
        catalog = repo_catalog()
        catalog["strings"].update({" and ": {}, "by ": {}})
        dutch = {" and ": text(" en "), "by ": text("door ")}
        merged = lokalise_catalog.merge_translations(catalog, download(nl=dutch))
        for key, localization in dutch.items():
            with self.subTest(key):
                self.assertEqual(merged["strings"][key]["localizations"], {"nl": localization})

    def test_writes_plural_forms_in_xcode_order(self):
        forms = {form: text(f"%lld {form}") for form in ("one", "few", "many", "other")}
        merged = lokalise_catalog.merge_translations(
            repo_catalog(), download(pl={"%lld players": {"variations": {"plural": forms}}})
        )
        polish = merged["strings"]["%lld players"]["localizations"]["pl"]
        self.assertEqual(list(polish["variations"]["plural"]), ["few", "many", "one", "other"])

    def test_writes_languages_and_properties_in_xcode_order(self):
        catalog = repo_catalog()
        catalog["strings"]["Back"] = {"comment": "Button", "shouldTranslate": True}
        merged = lokalise_catalog.merge_translations(
            catalog, download(nl={"Back": text("Terug")}, de={"Back": text("Zurück")})
        )
        entry = merged["strings"]["Back"]
        self.assertEqual(list(entry), ["comment", "localizations", "shouldTranslate"])
        self.assertEqual(list(entry["localizations"]), ["de", "nl"])


class StaleTests(unittest.TestCase):
    def setUp(self):
        self.source = lokalise_catalog.source_catalog(repo_catalog())

    def test_finds_a_key_that_is_not_in_the_source(self):
        self.assertEqual(lokalise_catalog.stale_keys(self.source, ["Back", "Old"]), {"Old"})

    def test_keeps_the_substitutions_of_a_string_in_the_source(self):
        key = "%@ wins with %lld points"
        names = [key, f"{key}::substitution.points"]
        self.assertEqual(lokalise_catalog.stale_keys(self.source, names), set())

    def test_finds_the_substitution_of_a_string_that_is_not_in_the_source(self):
        name = "%@ lost %lld points::substitution.points"
        self.assertEqual(lokalise_catalog.stale_keys(self.source, [name]), {name})

    def test_compares_a_key_with_a_line_break_as_a_whole(self):
        catalog = repo_catalog()
        catalog["strings"]["First\nSecond"] = {}
        source = lokalise_catalog.source_catalog(catalog)
        names = ["First\nSecond", "First\nOther"]
        self.assertEqual(lokalise_catalog.stale_keys(source, names), {"First\nOther"})


class CommandTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.catalog = Path(folder.name) / "catalog.xcstrings"
        self.other = Path(folder.name) / "other.xcstrings"

    def test_merge_without_translations_leaves_the_file_identical(self):
        # An English-only version of the app's catalog, whatever languages it holds by now.
        catalog = json.loads(CATALOG.read_bytes())
        for entry in catalog["strings"].values():
            english = entry.get("localizations", {}).get("en")
            if english:
                entry["localizations"] = {"en": english}
            else:
                entry.pop("localizations", None)
        raw = lokalise_catalog.serialize(catalog).encode()
        self.catalog.write_bytes(raw)
        self.other.write_text(json.dumps(download()), encoding="utf-8")
        self.assertEqual(
            self.run_command("merge", self.other, self.catalog), "Translated strings: none\n"
        )
        self.assertEqual(self.catalog.read_bytes(), raw)

    def test_merge_reports_the_strings_per_language(self):
        self.catalog.write_text(json.dumps(repo_catalog()), encoding="utf-8")
        dutch = {"Back": text("Terug"), "%lld players": plural("%lld speler", "%lld spelers")}
        self.other.write_text(
            json.dumps(download(nl=dutch, de={"Back": text("Zurück")})), encoding="utf-8"
        )
        self.assertEqual(
            self.run_command("merge", self.other, self.catalog), "Translated strings: de 1, nl 2\n"
        )
        self.assertIn("Zurück", self.catalog.read_text(encoding="utf-8"))

    def test_merge_reports_the_translations_with_other_variables(self):
        self.catalog.write_text(json.dumps(repo_catalog()), encoding="utf-8")
        dutch = {
            "Back": text("Terug"),
            "%@ of %@": text("{0} van {1}"),
            "%lld players": plural("%lld speler", ""),
        }
        self.other.write_text(json.dumps(download(nl=dutch)), encoding="utf-8")
        self.assertEqual(
            self.run_command("merge", self.other, self.catalog),
            "Translated strings: nl 1\n"
            'nl: "%@ of %@": the variables differ from the English text\n',
        )

    def test_source_writes_the_upload(self):
        self.catalog.write_text(json.dumps(repo_catalog()), encoding="utf-8")
        self.run_command("source", self.catalog, self.other)
        self.assertEqual(
            json.loads(self.other.read_text(encoding="utf-8")),
            lokalise_catalog.source_catalog(repo_catalog()),
        )

    def test_stale_counts_the_keys_of_all_files_once(self):
        self.catalog.write_text(
            json.dumps(lokalise_catalog.source_catalog(repo_catalog())), encoding="utf-8"
        )
        pages = []
        for number, names in enumerate((["Back", "Old"], ["Old", "Older", "%lld correct"])):
            page = self.catalog.with_name(f"keys-{number}.json")
            keys = [{"key_name": {"ios": name}} for name in names]
            page.write_text(json.dumps({"keys": keys}), encoding="utf-8")
            pages.append(page)
        self.assertEqual(self.run_command("stale", self.catalog, *pages), "2 4\n")

    def run_command(self, *arguments):
        """Run the script with the given arguments and return what it prints."""
        output = io.StringIO()
        with mock.patch("sys.argv", ["lokalise_catalog.py", *map(str, arguments)]):
            with contextlib.redirect_stdout(output):
                lokalise_catalog.main()
        return output.getvalue()


if __name__ == "__main__":
    unittest.main()
