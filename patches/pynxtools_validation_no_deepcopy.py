"""Applies FAIRmat-NFDI/pynxtools#911 to the installed pynxtools (until a release contains it).

pynxtools' validation (``_follow_link``) deep-copied the template once per group level, data arrays included:
a 50 MB array needed 150 MB.  The change replaces the deep copy by a shallow one.  Run with the Python of the
environment; it fails the image build if the code is neither unpatched nor already patched.
"""
import importlib.util
import pathlib
import sys

spec = importlib.util.find_spec("pynxtools")
if spec is None:
    sys.exit("pynxtools not installed")
path = pathlib.Path(spec.origin).parent / "dataconverter" / "validation.py"
src = path.read_text()
old = "        resolved_keys = copy.deepcopy(keys)\n"
new = ("        # FAIRmat-NFDI/pynxtools#911: only the keys of this level change, a shallow copy suffices\n"
       "        resolved_keys = dict(keys)\n")
if new in src or "resolved_keys = dict(keys)" in src:
    print(f"{path}: already contains the fix")
elif src.count(old) == 1:
    path.write_text(src.replace(old, new))
    print(f"{path}: patched (pynxtools#911)")
else:
    sys.exit(f"{path}: code changed, patch not applicable - check whether pynxtools#911 is released")
