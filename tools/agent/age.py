"""Pure helpers for the board's "In column" label (stdlib only)."""
import calendar
import time

_STEPS = ((365 * 86400, "Y"), (30 * 86400, "M"), (7 * 86400, "w"), (86400, "d"), (3600, "h"), (60, "m"))


def age_label(seconds):
    """Single-unit floor label: 24s, 2m, 4h, 1d, 3w, 2M (30-day months), 6Y. Never negative."""
    s = max(0, int(seconds))
    for size, unit in _STEPS:
        if s >= size:
            return "%d%s" % (s // size, unit)
    return "%ds" % s


def parse_iso(ts):
    """GitHub '2026-11-29T21:49:09Z' -> epoch seconds, or None if absent/malformed."""
    if not isinstance(ts, str):
        return None
    try:
        return calendar.timegm(time.strptime(ts, "%Y-%m-%dT%H:%M:%SZ"))
    except ValueError:
        return None
