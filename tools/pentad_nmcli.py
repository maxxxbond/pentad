"""Shared parsing for NetworkManager helpers. Never contacts the daemon."""


def split_terse(line: str) -> list[str]:
    """Split one `nmcli -t -e yes` tabular line on ':' while honouring `\\:` and `\\\\`."""
    fields, current, escaped = [], [], False
    for char in line:
        if escaped:
            current.append(char)
            escaped = False
        elif char == '\\':
            escaped = True
        elif char == ':':
            fields.append(''.join(current))
            current = []
        else:
            current.append(char)
    fields.append(''.join(current))
    return fields
