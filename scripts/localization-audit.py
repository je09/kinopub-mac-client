#!/usr/bin/env python3

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "KinoPubAppleClient/Resources/Localizable.xcstrings"
SOURCE_ROOTS = (
    ROOT / "KinoPubAppleClient",
    ROOT / "Packages/KinoPubUI/Sources/KinoPubUI",
)


def source_keys() -> set[str]:
    keys: set[str] = set()
    literal = r'"([^"\\]*(?:\\.[^"\\]*)*)"'
    calls = (
        "Text",
        "Button",
        "Label",
        "Section",
        "navigationTitle",
        "accessibilityLabel",
        "help",
    )
    for source_root in SOURCE_ROOTS:
        for path in source_root.rglob("*.swift"):
            source = path.read_text()
            keys.update(re.findall(rf"{literal}\.localized", source))
            for call in calls:
                keys.update(re.findall(rf"{call}\(\s*{literal}", source))
    return {key for key in keys if "\\(" not in key}


def shipped_locales() -> list[str]:
    project = (ROOT / "KinoPubAppleClient.xcodeproj/project.pbxproj").read_text()
    match = re.search(r"knownRegions = \((.*?)\);", project, re.DOTALL)
    if match is None:
        raise RuntimeError("knownRegions is missing")
    return [
        region.strip().strip('"')
        for region in match.group(1).split(",")
        if region.strip() and region.strip() != "Base"
    ]


def placeholders(value: str) -> list[str]:
    return sorted(
        re.sub(r"^%\d+\$", "%", placeholder)
        for placeholder in re.findall(r"%(?:\d+\$)?(?:lld|ld|d|@|f|%)", value)
    )


def localized_value(entry: dict, locale: str) -> str | None:
    return (
        entry.get("localizations", {})
        .get(locale, {})
        .get("stringUnit", {})
        .get("value")
    )


def main() -> int:
    catalog = json.loads(CATALOG.read_text())
    strings = catalog["strings"]
    catalog_keys = set(strings)
    used_keys = source_keys()
    missing = sorted(used_keys - catalog_keys)
    if missing:
        print("Missing localization keys:")
        for key in missing:
            print(f"- {key}")
        return 1

    locales = shipped_locales()
    unknown = sorted(
        locale
        for value in strings.values()
        for locale in value.get("localizations", {})
        if locale not in locales
    )
    if unknown:
        print("Catalog contains locales not shipped by the project:")
        for locale in sorted(set(unknown)):
            print(f"- {locale}")
        return 1

    # English is the source/fallback language and Russian is the primary translated UI. Requiring
    # both prevents newly added controls and accessibility labels from silently shipping in only one
    # language while the remaining shipped regions can continue to fall back to English.
    incomplete = [
        (key, locale)
        for key in sorted(used_keys)
        for locale in ("en", "ru")
        if not localized_value(strings[key], locale)
    ]
    if incomplete:
        print("Used keys missing a required English or Russian value:")
        for key, locale in incomplete:
            print(f"- [{locale}] {key}")
        return 1

    invalid_placeholders = []
    for key in used_keys:
        entry = strings[key]
        expected = placeholders(key)
        for locale, localization in entry.get("localizations", {}).items():
            value = localization.get("stringUnit", {}).get("value")
            if value is not None and placeholders(value) != expected:
                invalid_placeholders.append((key, locale, value))
    if invalid_placeholders:
        print("Localized values with mismatched format placeholders:")
        for key, locale, value in invalid_placeholders:
            print(f"- [{locale}] {key!r} -> {value!r}")
        return 1

    print(
        f"Localization audit passed: {len(used_keys)} used keys have en/ru values; "
        f"{len(locales)} known regions have valid placeholders"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
