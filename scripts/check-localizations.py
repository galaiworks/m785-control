"""8言語のカタログと表示原文の整合を、外部依存なしで検査する。"""

from collections import Counter
from pathlib import Path
import plistlib
import re

from localize_swift import SwiftStrings


LANGUAGES = ("ja", "en", "zh-Hans", "ko", "es", "fr", "de", "pt")
TOKEN = re.compile(r"\{(0|[1-9][0-9]*)\}")


def placeholders(text):
    """番号の多重集合を返し、非標準番号や生の波括弧は拒否する。"""
    if re.search(r"[{}]", TOKEN.sub("", text)):
        raise ValueError("Invalid placeholder: " + text)
    return Counter(TOKEN.findall(text))


def main():
    """キー欠落・空訳・引数の欠落や重複・未登録の表示原文を検出する。"""
    root = Path(__file__).resolve().parents[1]
    resources = root / "Sources/M785Core/Resources"
    tables = {}
    for language in LANGUAGES:
        file = resources / (language + ".lproj/Localizable.strings")
        tables[language] = plistlib.loads(file.read_bytes())
    japanese = tables["ja"]
    assert japanese and all(k == v for k, v in japanese.items()), "Japanese source changed"
    for language, table in tables.items():
        assert table.keys() == japanese.keys(), (language, "Different key set")
        for key, value in table.items():
            assert isinstance(value, str) and value.strip(), (language, key, "Empty translation")
            assert placeholders(key) == placeholders(value), (language, key, "Different arguments")
    source_keys = set()
    for file in (root / "Sources").rglob("*.swift"):
        # nativeNameは選択肢を各言語自身で表示する契約なので翻訳対象外。
        if file.name == "Localization.swift":
            continue
        scanner = SwiftStrings(file.read_text())
        scanner.run()
        source_keys.update(scanner.keys)
    assert source_keys <= japanese.keys(), ("Unregistered source", sorted(source_keys - japanese.keys()))
    for language in LANGUAGES:
        print(f"{language}: {len(tables[language])} keys / placeholders OK")
    print(f"Source coverage: {len(source_keys)} keys / OK")


if __name__ == "__main__":
    main()
