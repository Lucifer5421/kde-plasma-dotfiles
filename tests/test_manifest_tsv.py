#!/usr/bin/env python3
"""Round-trip test for manifest TSV escaping/decoding.

This validates the escaping scheme used by install.sh (manifest_escape / esc):
- backslash -> \\
- tab       -> \t
- newline   -> \n
- carriage return -> \r

No restore logic is implemented here.
"""
import sys

def manifest_escape(v):
    if v is None:
        return ''
    return str(v).replace('\\', '\\\\').replace('\t', '\\t').replace('\n', '\\n').replace('\r', '\\r')

def manifest_unescape(v):
    # Reverse the escape scheme. Process backslash escapes left-to-right.
    out = []
    i = 0
    while i < len(v):
        c = v[i]
        if c == '\\' and i + 1 < len(v):
            n = v[i + 1]
            if n == 't':
                out.append('\t'); i += 2; continue
            if n == 'n':
                out.append('\n'); i += 2; continue
            if n == 'r':
                out.append('\r'); i += 2; continue
            if n == '\\':
                out.append('\\'); i += 2; continue
            # Unknown escape: keep literally
            out.append(c); out.append(n); i += 2; continue
        out.append(c)
        i += 1
    return ''.join(out)


def roundtrip(value):
    encoded = manifest_escape(value)
    decoded = manifest_unescape(encoded)
    return encoded, decoded


def main():
    cases = [
        "simple",
        "",
        "with space and/slash:path",
        "tab\there",
        "new\nline",
        "carriage\rreturn",
        "backslash\\here",
        "combo\t\n\r\\end",
        "a\\t literal-backslash-t",
        "path with spaces/and'quotes\"",
        "unicode: café ñ",
        "Ctrl+Meta,,bash -lc '$HOME/.local/bin/select_wallpaper.sh'",
        "line1\nline2\tcol2\r\nwindows",
        "\\n already escaped looking",
        "\\\\t double backslash then t",
    ]
    ok = 0
    for original in cases:
        encoded, decoded = roundtrip(original)
        # TSV safety: encoded must not contain raw tab/newline/CR
        assert '\t' not in encoded, ('raw tab in encoded', original, encoded)
        assert '\n' not in encoded, ('raw newline in encoded', original, encoded)
        assert '\r' not in encoded, ('raw CR in encoded', original, encoded)
        assert decoded == original, ('roundtrip mismatch', original, encoded, decoded)
        ok += 1
        print(f"OK  {original!r} -> {encoded!r}")

    # Full TSV row round-trip
    fields = ["2026-01-01T00:00:00-04:00", "set-shortcut", "plasma", "/tmp/a\tb", "yes", "", "old\nvalue", "new\rvalue\\x", "note with\\backslash"]
    row = '\t'.join(manifest_escape(f) for f in fields)
    recovered = [manifest_unescape(x) for x in row.split('\t')]
    assert recovered == fields, ('row mismatch', fields, recovered)
    print(f"OK  TSV row round-trip ({len(fields)} fields)")

    print(f"\nPASS: {ok} cases + 1 row round-trip")
    return 0

if __name__ == '__main__':
    sys.exit(main())
