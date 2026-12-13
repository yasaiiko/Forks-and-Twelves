"""Exports every text table in every language to one JSON file (localization).

Usage: python tools/strings.py <gamedata/data> <out.json>
"""
import os
import re
import json
import sys

def read_table(path):
    """Read a .bin file and return a list of raw decoded strings."""
    with open(path, 'rb') as f:
        data = f.read()
    return data.decode('latin-1').split('\0')

def clean(text):
    """DS text markup -> plain text: '-' inside words = hyphenation point (removed); '--' between letters = hyphen,
    elsewhere = em dash; 0x7F = em dash; 0x81-0x84 = the four puzzle runes; '|' = line break."""
    text = text.replace("\x7f", "\u2014")
    for code, rune in zip("\x81\x82\x83\x84", "\u16a0\u16a2\u16a6\u16a8"):
        text = text.replace(code, rune)
    text = re.sub(r"(?<=\w)--(?=\w)", "\x01", text)
    text = re.sub(r" ?--", " \u2014 ", text)
    text = re.sub(r"(?<=\w)-(?=\w)", "", text)
    text = text.replace("\x01", "-").replace("|", "\n")
    return re.sub(r" {2,}", " ", text)


def export(data_root, out_path):
    """Export all text tables to a JSON file."""
    languages = sorted(d for d in os.listdir(os.path.join(data_root, 'strings'))
                       if os.path.isdir(os.path.join(data_root, 'strings', d)))
    tables = {}

    for language in languages:
        lang_path = os.path.join(data_root, 'strings', language)
        if not os.path.isdir(lang_path):
            continue

        for table_file in os.listdir(lang_path):
            if not table_file.endswith('.bin'):
                continue

            table_name = os.path.splitext(table_file)[0]
            table_path = os.path.join(lang_path, table_file)
            raw_strings = read_table(table_path)
            cleaned_strings = [clean(s) for s in raw_strings]

            if table_name not in tables:
                tables[table_name] = {}
            tables[table_name][language] = cleaned_strings

    result = {
        "languages": languages,
        "tables": tables
    }

    with open(out_path, 'w', encoding='utf-8') as f:
        json.dump(result, f, ensure_ascii=False, indent=0)

    return result

def main():
    """Main function to handle command-line arguments and execute the export."""
    if len(sys.argv) != 3:
        print("Usage: python tools/strings.py <gamedata/data> <out.json>")
        sys.exit(1)

    data_root = sys.argv[1]
    out_path = sys.argv[2]

    result = export(data_root, out_path)
    n_tables = len(result['tables'])
    n_languages = len(result['languages'])

    print(f"{n_tables} tables x {n_languages} languages -> {out_path}")

if __name__ == "__main__":
    main()
