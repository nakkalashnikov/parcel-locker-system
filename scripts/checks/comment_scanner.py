import re

CHARACTER_LITERAL = re.compile(r"'(\\[^'\n]+|[^\\'\n])'")
RAW_STRING_OPENING = re.compile(r'R"([^\s()\\]{0,16})\(')


def find_comment_lines(text, suffix):
    if suffix == ".sql":
        return _scan(text, "--", _skip_sql_token)
    return _scan(text, "//", _skip_c_family_token)


def _scan(text, line_marker, skip_token):
    comment_lines = []
    position = 0
    while position < len(text):
        if text.startswith(line_marker, position):
            comment_lines.append(_line_of(text, position))
            position = _position_after(text, "\n", position)
        elif text.startswith("/*", position):
            comment_lines.append(_line_of(text, position))
            position = _position_after(text, "*/", position + 2)
        else:
            position = skip_token(text, position)
    return comment_lines


def _line_of(text, position):
    return text.count("\n", 0, position) + 1


def _position_after(text, marker, start):
    found = text.find(marker, start)
    return len(text) if found == -1 else found + len(marker)


def _skip_sql_token(text, position):
    quote = text[position]
    if quote not in ("'", '"'):
        return position + 1
    closing = text.find(quote, position + 1)
    while closing != -1 and text.startswith(quote, closing + 1):
        closing = text.find(quote, closing + 2)
    return len(text) if closing == -1 else closing + 1


def _skip_c_family_token(text, position):
    if text.startswith('"""', position):
        return _position_after(text, '"""', position + 3)
    raw_string = RAW_STRING_OPENING.match(text, position)
    if raw_string:
        return _position_after(text, ")" + raw_string.group(1) + '"', raw_string.end())
    if text[position] == '"':
        return _skip_quoted_string(text, position)
    character = CHARACTER_LITERAL.match(text, position)
    return character.end() if character else position + 1


def _skip_quoted_string(text, position):
    current = position + 1
    while current < len(text) and text[current] not in ('"', "\n"):
        current += 2 if text[current] == "\\" else 1
    return current + 1
