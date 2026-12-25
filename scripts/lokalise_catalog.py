#!/usr/bin/env python3
"""
Exchange the app's String Catalog with Lokalise.

Usage:
    scripts/lokalise_catalog.py source <catalog> <output>
    scripts/lokalise_catalog.py merge <download> <catalog>
    scripts/lokalise_catalog.py stale <source> <keys>...
"""

import argparse
import json
import re
from collections import Counter
from pathlib import Path

# A literal percent sign, a name (`%arg`, `%#@name@`) or a printf specifier with its position.
_SPECIFIER = re.compile(
    r"%(?:%|(arg|#@[^@]+@)"
    r"|(?:(\d+)\$)?([-+ #0']*[\d*]*(?:\.[\d*]*)?(?:hh?|ll?|[qLztj])?[a-zA-Z@]))"
)


def main():
    """Run the subcommand given on the command line."""
    parser = argparse.ArgumentParser(description="Exchange the String Catalog with Lokalise.")
    commands = parser.add_subparsers(dest="command", required=True)
    source = commands.add_parser("source", help="write the copy of the catalog to upload")
    source.add_argument("catalog", type=Path)
    source.add_argument("output", type=Path)
    merge = commands.add_parser("merge", help="merge downloaded translations into the catalog")
    merge.add_argument("download", type=Path)
    merge.add_argument("catalog", type=Path)
    stale = commands.add_parser("stale", help="count the keys that are only in Lokalise")
    stale.add_argument("source", type=Path)
    stale.add_argument("keys", type=Path, nargs="+")
    args = parser.parse_args()

    if args.command == "source":
        upload = source_catalog(_read(args.catalog))
        _write(args.output, upload)
        print(f"{len(upload['strings'])} source strings")
    elif args.command == "merge":
        catalog, download = _read(args.catalog), _read(args.download)
        merged = merge_translations(catalog, download)
        _write(args.catalog, merged)
        print(_summary(merged))
        for code, key in refused_translations(catalog, download):
            name = json.dumps(key, ensure_ascii=False)
            print(f"{code}: {name}: the variables differ from the English text")
    else:
        names = {key["key_name"]["ios"] for path in args.keys for key in _read(path)["keys"]}
        print(len(stale_keys(_read(args.source), names)), len(names))


def source_catalog(catalog):
    """
    Return a copy of the catalog with only the source text of each translatable string.

    Every string carries its source text explicitly. Strings marked as not
    translatable and strings that are no longer in the code are left out.
    """
    language = catalog["sourceLanguage"]
    strings = {}
    for key, entry in catalog["strings"].items():
        if _is_translatable(entry):
            source = _source_text(key, entry, language)
            strings[key] = {**entry, "localizations": {language: source}}
    return {**catalog, "strings": strings}


def merge_translations(catalog, download):
    """
    Return a copy of the catalog with its translations replaced by the downloaded ones.

    The source language and the set of strings stay as they are in the catalog. A
    translation that is not in the download, or that is only partly done there, is
    left out, and so is every translation of a string that is not sent to Lokalise.
    A translation whose variables do not fit the source text is left out as well, see
    `refused_translations`.
    """
    language = catalog["sourceLanguage"]
    strings = {}
    for key, entry in catalog["strings"].items():
        ours = entry.get("localizations", {})
        source = _source_text(key, entry, language)
        merged = {
            code: text
            for code, text in _complete_translations(key, entry, download, language).items()
            if _has_source_variables(text, source)
        }
        if language in ours:
            merged[language] = ours[language]
        entry = {name: value for name, value in entry.items() if name != "localizations"}
        if merged:
            entry["localizations"] = dict(sorted(merged.items()))
        # Xcode sorts the properties of an entry by name.
        strings[key] = dict(sorted(entry.items()))
    return {**catalog, "strings": strings}


def refused_translations(catalog, download):
    """Return the sorted language and key of each translation refused for its variables."""
    language = catalog["sourceLanguage"]
    return sorted(
        (code, key)
        for key, entry in catalog["strings"].items()
        for code, text in _complete_translations(key, entry, download, language).items()
        if not _has_source_variables(text, _source_text(key, entry, language))
    )


def stale_keys(source, names):
    """Return the names of the keys in Lokalise that the uploaded source catalog does not have."""
    return set(names) - _key_names(source)


def serialize(value, indent=""):
    """Return the value as JSON in the exact format in which Xcode writes a String Catalog."""
    if not isinstance(value, dict):
        return json.dumps(value, ensure_ascii=False)
    if not value:
        return f"{{\n\n{indent}}}"
    nested = indent + "  "
    items = (
        f"{nested}{json.dumps(name, ensure_ascii=False)} : {serialize(item, nested)}"
        for name, item in value.items()
    )
    return "{\n" + ",\n".join(items) + f"\n{indent}}}"


def _is_translatable(entry):
    """Return whether the string is in the code and open for translation."""
    return entry.get("shouldTranslate") is not False and entry.get("extractionState") != "stale"


def _source_text(key, entry, language):
    """Return the source localization of a string."""
    # Xcode stores no source text when it equals the key; Lokalise would read that as empty.
    return entry.get("localizations", {}).get(language) or {
        "stringUnit": {"state": "translated", "value": key}
    }


def _key_names(source):
    """Return the names under which Lokalise holds the strings of a source catalog."""
    names = set()
    for key, entry in source["strings"].items():
        names.add(key)
        # Lokalise holds a substitution as a string of its own.
        for name in entry["localizations"][source["sourceLanguage"]].get("substitutions", {}):
            names.add(f"{key}::substitution.{name}")
    return names


def _complete_translations(key, entry, download, language):
    """Return the downloaded translations of a string that are whole, by language."""
    if not _is_translatable(entry):
        return {}
    source = _source_text(key, entry, language)
    strip = all(value == value.strip() for value in _texts(source))
    translations = {
        code: _translated(text, strip)
        for code, text in download["strings"].get(key, {}).get("localizations", {}).items()
        if code != language
    }
    return {code: text for code, text in translations.items() if _is_complete(text, source)}


def _is_complete(text, source):
    """Return whether a translation has a text, the source's substitutions and nothing empty."""
    # Lokalise holds a substitution as a string of its own, so one half can arrive without
    # the other, and a plural form that is still open arrives as an empty text.
    return (
        ("stringUnit" in text or "variations" in text)
        and text.get("substitutions", {}).keys() == source.get("substitutions", {}).keys()
        and all(_texts(text))
    )


def _has_source_variables(text, source):
    """Return whether a whole translation has the same variables as its source text."""
    expected = _variables(_forms(source)["other"])
    for form, value in _forms(text).items():
        variables = _variables(value)
        # Only a form for a single count can say its number in words, such as "one point".
        in_words = form in ("zero", "one", "two")
        if not variables <= expected or (variables != expected and not in_words):
            return False
    return all(
        _has_source_variables(item, source["substitutions"][name])
        for name, item in text.get("substitutions", {}).items()
    )


def _forms(localization):
    """Return the text of each plural form; a text without plural forms counts as "other"."""
    forms = localization.get("variations", {}).get("plural", {"other": localization})
    return {form: item["stringUnit"]["value"] for form, item in forms.items()}


def _variables(value):
    """Return the variables in a text, each as its argument number and its specifier."""
    variables = set()
    unnumbered = 0
    for name, position, specifier in _SPECIFIER.findall(value):
        if name:
            # The catalog holds the argument number of a substitution next to its plural forms.
            variables.add((None, name))
        elif specifier:
            if not position:
                unnumbered += 1
            variables.add((int(position or unnumbered), specifier))
    return variables


def _texts(node):
    """Yield every text in the localization."""
    for name, item in node.items():
        if isinstance(item, dict):
            yield from _texts(item)
        elif name == "value":
            yield item


def _translated(node, strip):
    """
    Return the localization as Xcode writes it, with every state set to translated.

    With `strip`, its texts lose the whitespace at their start and end.
    """
    # Lokalise can return a translation with the state of its source text, such as "new",
    # and lists plural forms by count, where Xcode sorts every property by name.
    if not isinstance(node, dict):
        return node.strip() if strip and isinstance(node, str) else node
    return {
        name: "translated" if name == "state" else _translated(item, strip)
        for name, item in sorted(node.items())
    }


def _summary(catalog):
    """Return one line with the number of translated strings per language."""
    counts = Counter(
        code
        for entry in catalog["strings"].values()
        for code in entry.get("localizations", {})
        if code != catalog["sourceLanguage"]
    )
    return "Translated strings: " + (
        ", ".join(f"{code} {count}" for code, count in sorted(counts.items())) or "none"
    )


def _read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def _write(path, catalog):
    path.write_text(serialize(catalog), encoding="utf-8")


if __name__ == "__main__":
    main()
