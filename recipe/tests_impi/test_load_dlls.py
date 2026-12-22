"""Load the MED DLLs using only what the package itself depends on, and check
that the parallel entry points are exported."""

import ctypes
import os

bindir = os.path.join(os.environ["PREFIX"], "Library", "bin")
os.add_dll_directory(bindir)

dlls = {}
for name in ("medC", "medfwrap", "med"):
    dlls[name] = ctypes.WinDLL(os.path.join(bindir, name + ".dll"))
    print("loaded", name + ".dll")


def address(dll, symbol):
    return ctypes.cast(getattr(dlls[dll], symbol), ctypes.c_void_p).value


assert address("medC", "MEDparFileOpen")
# mpfope_ is the name used by code compiled with /names:lowercase /assume:underscore
assert address("medfwrap", "mpfope_") == address("medfwrap", "MPFOPE")
print("MEDparFileOpen, MPFOPE and mpfope_ are exported")
