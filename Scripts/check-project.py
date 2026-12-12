#!/usr/bin/env python3
"""检查翻译键、格式参数和仓库文档。只使用Python标准库。"""
import json
from pathlib import Path
import re
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ROOT / "Sources"
QUOTED = r'"(?:[^"\\\n]|\\.)*"'
STRING_PAIR = re.compile(rf"({QUOTED})\s*=\s*({QUOTED});")
CALL = re.compile(rf"\bL\(\s*({QUOTED})")
SLOT = re.compile(r"%([1-9][0-9]*\$)?@")
errors = []


def check_format(key, value, location):
    slots = SLOT.findall(value)
    # Foundation收到的参数都是字符串，不能与其他格式符混用。
    expected = key.count("%@")
    ordered = [int(slot[:-1]) if slot else i for i, slot in enumerate(slots, 1)]
    if (sorted(ordered) != list(range(1, expected + 1))
            or (any(slots) and not all(slots))
            or (expected and "%" in SLOT.sub("", value))):
        errors.append(f"{location} 占位符不匹配 {key} → {value}")


def check_strings(language, used):
    table = SOURCES / "PicWingCore" / "Resources" / f"{language}.lproj" / "Localizable.strings"
    keys = set()
    for line, raw in enumerate(table.read_text(encoding="utf-8").splitlines(), 1):
        if not raw.strip() or raw.lstrip().startswith("//"):
            continue
        location = f"{table.name} [{language}] {line}"
        match = STRING_PAIR.fullmatch(raw.strip())
        if not match:
            errors.append(f"{location} 请每行写一对键值")
            continue
        key, value = map(json.loads, match.groups())
        if not value.strip() or key in keys:
            errors.append(f"{location} 空译文或重复键 {key}")
        keys.add(key)
        check_format(key, value, location)
    for key in sorted(used - keys):
        errors.append(f"{language} 缺少翻译 {key}")
    for key in sorted(keys - used):
        errors.append(f"{language} 未使用 {key}")


def check_docs():
    files = [*ROOT.glob("*.md"), *(ROOT / "docs").rglob("*.md"), *(ROOT / ".github").rglob("*.md")]
    for path in files:
        body = path.read_text(encoding="utf-8")
        for example in re.findall(r"^~~~json\n(.*?)^~~~", body.replace(chr(96) * 3, "~~~"), re.M | re.S):
            try:
                json.loads(example)
            except ValueError as error:
                errors.append(f"{path.name} JSON示例无法解析 {error}")
        # Markdown示例可能包含虚构的链接和图片地址。
        body = re.sub(r"^```.*?^```", "", body, flags=re.M | re.S)
        body = re.sub(r"`[^`\n]*`", "", body)
        for target in re.findall(r'(?:\]\(|(?:src|srcset|href)=")([^)\s"]+)', body):
            parts = urlsplit(target)
            if parts.scheme or not parts.path:
                continue
            destination = (path.parent / unquote(parts.path)).resolve()
            if not destination.exists() or ROOT not in destination.parents:
                errors.append(f"{path.name} 无效的相对路径 {target}")
    return len(files)


used = {json.loads(key) for file in SOURCES.rglob("*.swift")
        for key in CALL.findall(file.read_text(encoding="utf-8"))}
for language in ("zh-Hans", "en"):
    check_strings(language, used)
count = check_docs()
if errors:
    raise SystemExit("\n".join(errors))
print(f"已检查{len(used)}个中英文翻译键和{count}份文档。")
