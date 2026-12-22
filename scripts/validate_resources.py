#!/usr/bin/env python3
"""Validate OpenSLR resources/*/info.txt and resources/*/about.html.

Exits with status 1 if any security or structural errors are found.
Pass --strict to treat warnings (legacy markup, missing optional hygiene) as errors.
"""

from __future__ import annotations

import argparse
from html.parser import HTMLParser
from pathlib import Path
import re
import sys

VALID_ID_RE = re.compile(r"^[1-9][0-9]{0,9}$")
CTRL_CHAR_RE = re.compile(r"[\x00-\x1f\x7f]")
URL_SCHEME_RE = re.compile(r"^([a-zA-Z][a-zA-Z0-9+.-]*):")
SCRIPT_EXT_RE = re.compile(r"\.(?:php[0-9]?|phtml|phar|cgi|pl|py|sh)$", re.IGNORECASE)
MANDATORY_KEYS = ("name:", "summary:", "category:", "license:")

FORBIDDEN_TAGS = frozenset(
    {
        "script",
        "iframe",
        "frame",
        "frameset",
        "object",
        "embed",
        "applet",
        "svg",
        "math",
        "form",
        "input",
        "button",
        "textarea",
        "select",
        "base",
        "link",
    }
)
WARN_TAGS = frozenset({"html", "head", "body", "meta", "title", "style"})
URL_ATTRS = frozenset({"href", "src", "action", "formaction", "data", "poster"})
FORBIDDEN_SCHEMES = frozenset({"javascript", "vbscript", "data", "file"})


class AboutHTMLValidator(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.errors: list[str] = []
        self.warnings: list[str] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        self._check_tag(tag, attrs)

    def handle_startendtag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        self._check_tag(tag, attrs)

    def _check_tag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        tag_l = tag.lower()
        line, _ = self.getpos()
        if tag_l in FORBIDDEN_TAGS:
            self.errors.append(f"line {line}: forbidden tag <{tag_l}>")
        elif tag_l in WARN_TAGS:
            self.warnings.append(f"line {line}: discouraged tag <{tag_l}> in fragment")

        attr_map: dict[str, str] = {}
        for raw_name, raw_value in attrs:
            name = raw_name.lower()
            value = "" if raw_value is None else raw_value.strip()
            attr_map[name] = value

            if name.startswith("on"):
                self.errors.append(f"line {line}: forbidden event handler {name} on <{tag_l}>")
            elif name == "srcdoc":
                self.errors.append(f"line {line}: forbidden attribute srcdoc on <{tag_l}>")
            elif name in URL_ATTRS and value:
                compact = re.sub(r"[\x00-\x20]+", "", value)
                match = URL_SCHEME_RE.match(compact)
                if match:
                    scheme = match.group(1).lower()
                    if scheme in FORBIDDEN_SCHEMES:
                        self.errors.append(
                            f"line {line}: forbidden URL scheme '{scheme}:' in {name} on <{tag_l}>"
                        )
                    elif scheme == "http" and tag_l in {"img", "script", "iframe"}:
                        self.warnings.append(f"line {line}: mixed-content http URL in {name} on <{tag_l}>")
            elif name == "style" and value:
                if re.search(r"expression\s*\(|javascript\s*:", value, re.IGNORECASE):
                    self.errors.append(f"line {line}: suspicious CSS value in style on <{tag_l}>")

        if tag_l == "a" and attr_map.get("target", "").lower() == "_blank":
            rel_tokens = set(attr_map.get("rel", "").lower().split())
            if not ({"noopener", "noreferrer"} & rel_tokens):
                self.warnings.append(f"line {line}: target=_blank without rel='noopener noreferrer'")


def is_safe_basename(name: str) -> bool:
    return (
        bool(name)
        and name not in {".", ".."}
        and "/" not in name
        and "\\" not in name
        and CTRL_CHAR_RE.search(name) is None
    )


def validate_info_txt(path: Path, errors: list[str], warnings: list[str]) -> None:
    if path.is_symlink() and not path.exists():
        warnings.append(f"{path}: dangling symlink (expected on hosts without /mnt/resources1)")
        return
    if not path.is_file():
        errors.append(f"{path}: missing info.txt")
        return

    try:
        text = path.read_text(encoding="utf-8")
    except UnicodeDecodeError as exc:
        errors.append(f"{path}: invalid UTF-8 ({exc})")
        return

    seen_keys: dict[str, int] = {k: 0 for k in MANDATORY_KEYS}
    for lineno, raw_line in enumerate(text.splitlines(), start=1):
        line = raw_line.strip()
        if not line:
            continue
        parts = re.split(r"\s+", line, maxsplit=1)
        key = parts[0]
        value = parts[1].lstrip() if len(parts) > 1 else ""

        if key in seen_keys:
            seen_keys[key] += 1
            if seen_keys[key] > 1:
                errors.append(f"{path}:{lineno}: duplicate mandatory field '{key}'")
            if not value:
                errors.append(f"{path}:{lineno}: empty mandatory field '{key}'")
        elif key == "file:":
            if "\t" in raw_line:
                warnings.append(f"{path}:{lineno}: tab character in file entry")
            file_parts = re.split(r"\s+", value, maxsplit=1)
            filename = file_parts[0] if file_parts else ""
            if not is_safe_basename(filename):
                errors.append(f"{path}:{lineno}: unsafe filename {filename!r}")
            elif SCRIPT_EXT_RE.search(filename):
                errors.append(f"{path}:{lineno}: script/executable extension in filename {filename!r}")
        elif key == "alternate_url:":
            url_parts = re.split(r"\s+", value, maxsplit=1)
            url = url_parts[0] if url_parts else ""
            if not url:
                warnings.append(f"{path}:{lineno}: empty alternate_url entry")
                continue
            if not re.match(r"^https?://", url, re.IGNORECASE):
                match = URL_SCHEME_RE.match(url)
                if match and match.group(1).lower() in FORBIDDEN_SCHEMES:
                    errors.append(f"{path}:{lineno}: forbidden alternate_url scheme in {url!r}")
                else:
                    warnings.append(f"{path}:{lineno}: non-http(s) alternate_url {url!r}")

    for key, count in seen_keys.items():
        if count == 0:
            warnings.append(f"{path}: missing mandatory field '{key}'")


def validate_about_html(path: Path, errors: list[str], warnings: list[str]) -> None:
    if path.is_symlink() and not path.exists():
        warnings.append(f"{path}: dangling symlink (expected on hosts without /mnt/resources1)")
        return
    if not path.is_file():
        warnings.append(f"{path}: missing about.html")
        return

    try:
        content = path.read_text(encoding="utf-8")
    except UnicodeDecodeError as exc:
        errors.append(f"{path}: invalid UTF-8 ({exc})")
        return

    parser = AboutHTMLValidator()
    parser.feed(content)
    parser.close()
    errors.extend(f"{path}: {msg}" for msg in parser.errors)
    warnings.extend(f"{path}: {msg}" for msg in parser.warnings)


def main() -> int:
    arg_parser = argparse.ArgumentParser(description=__doc__)
    arg_parser.add_argument(
        "--resources-dir",
        type=Path,
        default=Path(__file__).resolve().parent.parent / "resources",
        help="Path to the resources/ directory",
    )
    arg_parser.add_argument(
        "--strict",
        action="store_true",
        help="Exit non-zero if any warnings are emitted",
    )
    args = arg_parser.parse_args()

    resources_dir: Path = args.resources_dir
    if not resources_dir.is_dir():
        print(f"ERROR: resources directory not found: {resources_dir}", file=sys.stderr)
        return 1

    errors: list[str] = []
    warnings: list[str] = []
    count = 0

    for entry in sorted(resources_dir.iterdir(), key=lambda p: p.name):
        if not VALID_ID_RE.match(entry.name):
            errors.append(f"{entry}: invalid resource directory name")
            continue
        if not entry.is_dir():
            errors.append(f"{entry}: expected directory")
            continue
        count += 1
        validate_info_txt(entry / "info.txt", errors, warnings)
        validate_about_html(entry / "about.html", errors, warnings)

    for msg in errors:
        print(f"ERROR: {msg}")
    for msg in warnings:
        print(f"WARN:  {msg}")

    print(
        f"Checked {count} resources: {len(errors)} error(s), {len(warnings)} warning(s)."
    )
    if errors or (args.strict and warnings):
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
