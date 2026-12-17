class RfError(Exception):
    """A user-facing failure: printed as `ERROR: <msg>` and exit code 1, no traceback."""


class RomError(RfError):
    pass
