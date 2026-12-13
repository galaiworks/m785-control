"""Swiftの文字列と補間を字句解析し、承認済み表示箇所だけを機械変換する。"""

import argparse
import json
from pathlib import Path
import re


JAPANESE = re.compile(r"[\u3040-\u30ff\u3400-\u9fff]")


def decode_literal(value):
    """Swiftの静的なエスケープをカタログの実文字へ戻す。"""
    out = []
    i = 0
    escapes = {"n": "\n", "r": "\r", "t": "\t", "0": "\0", '"': '"', "\\": "\\"}
    while i < len(value):
        if value[i] != "\\":
            out.append(value[i]); i += 1; continue
        if value.startswith("\\u{", i):
            end = value.index("}", i + 3)
            out.append(chr(int(value[i + 3:end], 16))); i = end + 1; continue
        if i + 1 >= len(value) or value[i + 1] not in escapes:
            raise ValueError("Unsupported Swift escape: " + value[i:i + 12])
        out.append(escapes[value[i + 1]]); i += 2
    return "".join(out)


class SwiftStrings:
    """コメントと入れ子の補間式を保護し、表示リテラルだけを処理する。"""

    def __init__(self, source, wrap=False, allowed=None):
        self.source = source
        self.wrap = wrap
        self.allowed = allowed or (lambda pos: True)
        self.keys = set()
        self.occurrences = []

    def comment_end(self, pos):
        source = self.source
        if source.startswith("//", pos):
            end = source.find("\n", pos)
            return len(source) if end < 0 else end
        depth = 1
        i = pos + 2
        while depth and i < len(source):
            if source.startswith("/*", i): depth += 1; i += 2
            elif source.startswith("*/", i): depth -= 1; i += 2
            else: i += 1
        if depth: raise ValueError("Unclosed Swift comment")
        return i

    def expression(self, start):
        """補間内の括弧を対応付け、内側の文字列も独立して変換する。"""
        source = self.source
        result = []
        depth = 1
        i = start
        while i < len(source):
            if source.startswith("//", i) or source.startswith("/*", i):
                end = self.comment_end(i); result.append(source[i:end]); i = end
            elif source[i] == '"':
                value, i = self.string(i); result.append(value)
            elif source[i] == "(":
                depth += 1; result.append(source[i]); i += 1
            elif source[i] == ")":
                depth -= 1
                if depth == 0: return "".join(result), i + 1
                result.append(source[i]); i += 1
            else:
                result.append(source[i]); i += 1
        raise ValueError("Unclosed Swift interpolation")

    def string(self, start):
        source = self.source
        if source.startswith('"""', start) or (start and source[start - 1] == "#"):
            raise ValueError("Raw/multiline Swift string needs explicit review")
        result = ['"']
        key = []
        literal = []
        argument = 0
        i = start + 1
        while i < len(source):
            if source.startswith("\\(", i):
                key.append(decode_literal("".join(literal))); literal = []
                key.append("{" + str(argument) + "}"); argument += 1
                expression, end = self.expression(i + 2)
                result.extend(["\\(", expression, ")"]); i = end
            elif source[i] == "\\":
                end = source.index("}", i + 3) + 1 if source.startswith("\\u{", i) else i + 2
                piece = source[i:end]; result.append(piece); literal.append(piece); i = end
            elif source[i] == '"':
                key.append(decode_literal("".join(literal))); result.append('"'); i += 1
                message = "".join(key)
                rendered = "".join(result)
                if JAPANESE.search(message):
                    self.keys.add(message)
                    self.occurrences.append((start, i, message))
                    if self.wrap and self.allowed(start):
                        rendered = "L10n.text(" + rendered + ")"
                return rendered, i
            else:
                result.append(source[i]); literal.append(source[i]); i += 1
        raise ValueError("Unclosed Swift string")

    def run(self):
        source = self.source
        result = []
        i = 0
        while i < len(source):
            if source.startswith("//", i) or source.startswith("/*", i):
                end = self.comment_end(i); result.append(source[i:end]); i = end
            elif source[i] == '"':
                value, i = self.string(i); result.append(value)
            else:
                result.append(source[i]); i += 1
        return "".join(result)


def model_display_ranges(source):
    """Coreの保存データを変えず、既存の表示プロパティだけを選ぶ。"""
    scanner = SwiftStrings(source)
    scanner.run()
    strings = {start: end for start, end, _ in scanner.occurrences}
    # 日本語を含まない文字列にも波括弧があり得るため、走査時にstring()で飛ばす。
    ranges = []
    for match in re.finditer(r"public (?:var title: String|static func describe\([^\n]+)\s*\{", source):
        start = match.start(); i = match.end(); depth = 1
        while depth and i < len(source):
            if source.startswith("//", i) or source.startswith("/*", i): i = scanner.comment_end(i)
            elif source[i] == '"': _, i = scanner.string(i)
            elif source[i] == "{": depth += 1; i += 1
            elif source[i] == "}": depth -= 1; i += 1
            else: i += 1
        if depth: raise ValueError("Unclosed Core display property")
        ranges.append((start, i))
    return ranges


def main():
    """対象を明示した一回の変換、または全翻訳キーの抽出を行う。"""
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["extract", "wrap"])
    parser.add_argument("paths", nargs="+")
    parser.add_argument("--keys-output")
    args = parser.parse_args()
    keys = set()
    for name in args.paths:
        path = Path(name); source = path.read_text()
        ranges = model_display_ranges(source) if path.name == "Models.swift" else None

        def allowed(pos):
            if ranges is not None: return any(start <= pos < end for start, end in ranges)
            # schemaの既定名は保存値なので表示への変換から除く。
            start = source.rfind("\n", 0, pos) + 1
            line = source[start:source.find("\n", pos) if "\n" in source[pos:] else len(source)]
            return "Profile(name:" not in line

        scan = SwiftStrings(source, wrap=args.mode == "wrap", allowed=allowed)
        result = scan.run(); keys.update(scan.keys)
        if args.mode == "wrap": path.write_text(result)
    output = json.dumps({key: key for key in sorted(keys)}, ensure_ascii=False, indent=2)
    if args.keys_output: Path(args.keys_output).write_text(output)
    else: print(output)


if __name__ == "__main__":
    main()
