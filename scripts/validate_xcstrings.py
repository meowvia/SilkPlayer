#!/usr/bin/env python3
"""
Validation gate for SilkPlayer & SilkCoreKit .xcstrings String Catalogs (Proposal 055).

Checks:
1. Valid JSON structure (`version == "1.0"`, `sourceLanguage == "en"`).
2. All 6 required languages present (`en`, `zh-Hans`, `zh-Hant`, `es`, `fr`, `de`).
3. Non-empty translated stringUnit values (`state == "translated"`).
4. Plural variation completeness (`one` + `other` for en/es/fr/de; `other` for zh-Hans/zh-Hant).
5. Format specifier placeholder consistency against English baseline.
6. Length-bloat warnings when target text exceeds 2.2x English length (min threshold 28 chars).
7. Optional source key audit: verify every key referenced via L10n.localized/SilkCoreL10n.localized exists.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from collections import Counter
from pathlib import Path
from typing import Any

REQUIRED_LANGUAGES = ("en", "zh-Hans", "zh-Hant", "es", "fr", "de")
PLURAL_CATEGORIES = {
    "en": ("one", "other"),
    "es": ("one", "other"),
    "fr": ("one", "other"),
    "de": ("one", "other"),
    "zh-Hans": ("other",),
    "zh-Hant": ("other",),
}

# Matches Apple printf format specifiers while ignoring escaped "%%".
FORMAT_SPEC_RE = re.compile(
    r"%(?:(?P<pos>\d+)\$)?[-+ #0']*(?:\d+|\*)?(?:\.(?:\d+|\*))?(?:hh|h|ll|l|q|z|t|j)?(?P<conv>[@dDiIuUxXoOeEfFgGcCsSp%])"
)


def extract_placeholders(text: str) -> Counter[str]:
    counts: Counter[str] = Counter()
    for m in FORMAT_SPEC_RE.finditer(text):
        conv = m.group("conv")
        if conv == "%":
            continue
        pos = m.group("pos")
        # Normalize integer lengths and decimal formats for structural type matching.
        if conv in ("d", "D", "i", "u", "U"):
            norm = "int"
        elif conv in ("f", "F", "e", "E", "g", "G"):
            norm = "float"
        else:
            norm = conv
        token = f"{pos}${norm}" if pos else norm
        counts[token] += 1
    return counts


def extract_placeholder_types(text: str) -> Counter[str]:
    counts: Counter[str] = Counter()
    for m in FORMAT_SPEC_RE.finditer(text):
        conv = m.group("conv")
        if conv == "%":
            continue
        if conv in ("d", "D", "i", "u", "U"):
            norm = "int"
        elif conv in ("f", "F", "e", "E", "g", "G"):
            norm = "float"
        else:
            norm = conv
        counts[norm] += 1
    return counts


def get_leaf_values(loc_obj: dict[str, Any], lang: str) -> list[tuple[str, str]]:
    """Returns list of (variant_label, text_value) pairs for a language entry."""
    if "stringUnit" in loc_obj:
        unit = loc_obj["stringUnit"]
        state = unit.get("state", "")
        val = unit.get("value", "")
        if state != "translated":
            raise ValueError(f"[{lang}] state is '{state}', expected 'translated'")
        return [("single", val)]

    variations = loc_obj.get("variations")
    if isinstance(variations, dict) and "plural" in variations:
        plural_map = variations["plural"]
        expected = PLURAL_CATEGORIES[lang]
        missing = [cat for cat in expected if cat not in plural_map]
        if missing:
            raise ValueError(f"[{lang}] missing plural categories: {missing}")
        items: list[tuple[str, str]] = []
        for cat, node in plural_map.items():
            unit = node.get("stringUnit", {})
            state = unit.get("state", "")
            val = unit.get("value", "")
            if state != "translated":
                raise ValueError(f"[{lang}.{cat}] state is '{state}', expected 'translated'")
            items.append((cat, val))
        return items

    raise ValueError(f"[{lang}] neither stringUnit nor variations.plural found")


def validate_catalog(path: Path, max_length_ratio: float = 2.2) -> tuple[list[str], list[str], int]:
    errors: list[str] = []
    warnings: list[str] = []

    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        return [f"{path}: invalid JSON ({exc})"], warnings, 0

    if data.get("version") != "1.0":
        errors.append(f"{path}: unexpected version '{data.get('version')}'")
    if data.get("sourceLanguage") != "en":
        errors.append(f"{path}: expected sourceLanguage 'en', got '{data.get('sourceLanguage')}'")

    strings = data.get("strings")
    if not isinstance(strings, dict):
        errors.append(f"{path}: 'strings' must be an object")
        return errors, warnings, 0

    for key, entry in strings.items():
        if not isinstance(entry, dict):
            errors.append(f"{path} [{key}]: entry must be an object")
            continue
        locs = entry.get("localizations")
        if not isinstance(locs, dict):
            errors.append(f"{path} [{key}]: missing 'localizations'")
            continue

        missing_langs = [lang for lang in REQUIRED_LANGUAGES if lang not in locs]
        if missing_langs:
            errors.append(f"{path} [{key}]: missing languages {missing_langs}")
            continue

        parsed_by_lang: dict[str, list[tuple[str, str]]] = {}
        for lang in REQUIRED_LANGUAGES:
            try:
                pairs = get_leaf_values(locs[lang], lang)
            except ValueError as err:
                errors.append(f"{path} [{key}] {err}")
                continue
            for variant, val in pairs:
                if not isinstance(val, str) or not val.strip():
                    errors.append(f"{path} [{key}] [{lang}.{variant}]: empty translation value")
            parsed_by_lang[lang] = pairs

        if "en" not in parsed_by_lang:
            continue

        en_pairs = parsed_by_lang["en"]
        en_is_plural = len(en_pairs) > 1 or en_pairs[0][0] != "single"
        en_baseline_text = next((v for k, v in en_pairs if k in ("other", "single")), en_pairs[0][1])
        en_ph_types = extract_placeholder_types(en_baseline_text)
        en_ph_pos = extract_placeholders(en_baseline_text)

        for lang, pairs in parsed_by_lang.items():
            if lang == "en":
                continue
            lang_is_plural = len(pairs) > 1 or pairs[0][0] != "single"
            if en_is_plural != lang_is_plural:
                errors.append(f"{path} [{key}] [{lang}]: plural/single mismatch vs English baseline")
                continue

            for variant, val in pairs:
                ph_types = extract_placeholder_types(val)
                if variant == "one" and en_is_plural:
                    # Singular forms in natural languages may use words ("one item") or "%lld".
                    # Only enforce that any present placeholders are a subset of baseline types.
                    extra = ph_types - en_ph_types
                    if extra:
                        errors.append(
                            f"{path} [{key}] [{lang}.{variant}]: unexpected placeholders {dict(extra)} vs en {dict(en_ph_types)}"
                        )
                else:
                    if ph_types != en_ph_types:
                        errors.append(
                            f"{path} [{key}] [{lang}.{variant}]: placeholder mismatch {dict(ph_types)} vs en {dict(en_ph_types)}"
                        )
                    elif "%" in en_baseline_text and len(en_ph_types) > 1:
                        # Require explicit positional specifiers when >= 2 placeholders exist.
                        if any("$" not in tok for tok in extract_placeholders(val)):
                            warnings.append(
                                f"{path} [{key}] [{lang}.{variant}]: multiple placeholders without positional index ($)"
                            )
                    _ = en_ph_pos

                # Check length bloat against English baseline
                base_len = len(en_baseline_text.strip())
                val_len = len(val.strip())
                if base_len >= 6 and val_len > max(28, int(base_len * max_length_ratio)):
                    warnings.append(
                        f"{path.name} [{key}] [{lang}.{variant}]: length {val_len} > {max_length_ratio:.1f}x of en ({base_len})"
                    )

    return errors, warnings, len(strings)


def audit_swift_keys(source_dir: Path, xcstrings_path: Path, helper_prefixes: tuple[str, ...]) -> list[str]:
    errors: list[str] = []
    if not source_dir.exists() or not xcstrings_path.exists():
        return errors

    data = json.loads(xcstrings_path.read_text(encoding="utf-8"))
    catalog_keys = set(data.get("strings", {}).keys())

    pattern = re.compile(
        r"\b(?:" + "|".join(re.escape(p) for p in helper_prefixes) + r")\.(?:localized|localizedFormat)\(\s*\"([^\"]+)\""
    )
    referenced_keys: set[str] = set()
    for swift_file in sorted(source_dir.rglob("*.swift")):
        text = swift_file.read_text(encoding="utf-8", errors="ignore")
        for m in pattern.finditer(text):
            key = m.group(1)
            referenced_keys.add(key)
            if key not in catalog_keys:
                errors.append(f"{swift_file}: missing key '{key}' in {xcstrings_path.name}")

    # Also ensure no residual bilingual .tr( calls remain
    tr_re = re.compile(r"\b(?:L10n|SilkCoreL10n)\.tr\s*\(")
    for swift_file in sorted(source_dir.rglob("*.swift")):
        text = swift_file.read_text(encoding="utf-8", errors="ignore")
        for idx, line in enumerate(text.splitlines(), 1):
            if line.strip().startswith("//"):
                continue
            if tr_re.search(line):
                errors.append(f"{swift_file}:{idx}: legacy .tr() call must be migrated to .xcstrings")

    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate SilkPlayer & SilkCoreKit .xcstrings catalogs.")
    parser.add_argument("--repo-root", default=None, help="Path to SilkPlayer repo root (defaults to script parent)")
    parser.add_argument("--core-root", default=None, help="Optional path to SilkCoreKit repo root")
    parser.add_argument("--max-ratio", type=float, default=2.2, help="Max target/English length ratio before warning")
    parser.add_argument("--audit-code", action="store_true", help="Also verify all Swift keys exist in .xcstrings")
    parser.add_argument("--strict-warnings", action="store_true", help="Fail if any length warnings are emitted")
    args = parser.parse_args()

    script_path = Path(__file__).resolve()
    repo_root = Path(args.repo_root).resolve() if args.repo_root else script_path.parent.parent
    core_root = Path(args.core_root).resolve() if args.core_root else (repo_root.parent / "SilkCoreKit")

    targets: list[tuple[Path, Path | None, tuple[str, ...]]] = [
        (
            repo_root / "Sources" / "SilkPlayer" / "Resources" / "Localizable.xcstrings",
            repo_root / "Sources" / "SilkPlayer",
            ("L10n",),
        ),
        (
            repo_root / "Resources" / "InfoPlist.xcstrings",
            None,
            (),
        ),
    ]

    core_xcstrings = core_root / "Sources" / "SilkCoreKit" / "Resources" / "Localizable.xcstrings"
    if core_xcstrings.exists():
        targets.append(
            (
                core_xcstrings,
                core_root / "Sources" / "SilkCoreKit",
                ("SilkCoreL10n",),
            )
        )

    all_errors: list[str] = []
    all_warnings: list[str] = []
    total_keys = 0

    for catalog_path, src_dir, prefixes in targets:
        if not catalog_path.exists():
            all_errors.append(f"Missing catalog: {catalog_path}")
            continue
        errs, warns, key_count = validate_catalog(catalog_path, max_length_ratio=args.max_ratio)
        all_errors.extend(errs)
        all_warnings.extend(warns)
        total_keys += key_count
        print(f"[Checked] {catalog_path}: {key_count} keys, {len(errs)} errors, {len(warns)} warnings")

        if args.audit_code and src_dir is not None and prefixes:
            code_errs = audit_swift_keys(src_dir, catalog_path, prefixes)
            all_errors.extend(code_errs)
            print(f"[Code Audit] {src_dir}: {len(code_errs)} errors")

    if all_warnings:
        print(f"\nWarnings ({len(all_warnings)}):")
        for w in all_warnings[:40]:
            print(f"  WARN: {w}")
        if len(all_warnings) > 40:
            print(f"  ... ({len(all_warnings) - 40} more warnings)")

    if all_errors:
        print(f"\nErrors ({len(all_errors)}):", file=sys.stderr)
        for e in all_errors[:60]:
            print(f"  ERR: {e}", file=sys.stderr)
        return 1

    if args.strict_warnings and all_warnings:
        print("\nFailed due to --strict-warnings.", file=sys.stderr)
        return 1

    print(f"\nValidation passed: {total_keys} catalog entries verified across {len(REQUIRED_LANGUAGES)} languages.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
