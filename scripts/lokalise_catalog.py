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
from collections import Counter
from pathlib import Path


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
        catalog = merge_translations(_read(args.catalog), _read(args.download))
        _write(args.catalog, catalog)
        print(_summary(catalog))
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
    """
    language = catalog["sourceLanguage"]
    strings = {}
    for key, entry in catalog["strings"].items():
        ours = entry.get("localizations", {})
        theirs = {}
        if _is_translatable(entry):
            theirs = download["strings"].get(key, {}).get("localizations", {})
        source = _source_text(key, entry, language)
        merged = {
            code: _translated(text)
            for code, text in theirs.items()
            if code != language and _is_complete(text, source)
        }
        if language in ours:
            merged[language] = ours[language]
        entry = {name: value for name, value in entry.items() if name != "localizations"}
        if merged:
            entry["localizations"] = dict(sorted(merged.items()))
        # Xcode sorts the properties of an entry by name.
        strings[key] = dict(sorted(entry.items()))
    return {**catalog, "strings": strings}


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


def _is_complete(text, source):
    """Return whether a translation has a text, the source's substitutions and nothing empty."""
    # Lokalise holds a substitution as a string of its own, so one half can arrive without
    # the other, and a plural form that is still open arrives as an empty text.
    return (
        ("stringUnit" in text or "variations" in text)
        and text.get("substitutions", {}).keys() == source.get("substitutions", {}).keys()
        and all(_texts(text))
    )


def _texts(node):
    """Yield every text in the localization."""
    for name, item in node.items():
        if isinstance(item, dict):
            yield from _texts(item)
        elif name == "value":
            yield item


def _translated(node):
    """Return the localization as Xcode writes it, with every state set to translated."""
    # Lokalise can return a translation with the state of its source text, such as "new",
    # and lists plural forms by count, where Xcode sorts every property by name.
    if not isinstance(node, dict):
        return node
    return {
        name: "translated" if name == "state" else _translated(item)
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
