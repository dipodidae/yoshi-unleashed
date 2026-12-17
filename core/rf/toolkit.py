"""./rf tools <pack>: install a pack's pinned community tools into .tools/<pack>/. Idempotent.

For each pack.toml [[tool]]: download <url> to .tools/<pack>/dl/<archive> unless present, check <sha256>,
unzip into .tools/<pack>/<dir>/ unless that folder exists. Then the pack's [native.*] builds (smw: libasar.so
and UberASMTool, recipes in packs/smw/notes/toolchain.md). Downloads are only the pinned URLs in pack.toml.
"""
from __future__ import annotations

import hashlib
import shutil
import subprocess
import urllib.request
import zipfile
from pathlib import Path

from .errors import RfError
from .pack import Pack
from .paths import ROOT, TOOLS_DIR


def sha256(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def fetch(t: dict, dl: Path) -> Path:
    arc = dl / t["archive"]
    if not arc.exists():
        dl.mkdir(parents=True, exist_ok=True)
        tmp = arc.with_suffix(arc.suffix + ".part")
        print(f"  downloading {t['name']} {t['version']} ...", flush=True)
        req = urllib.request.Request(t["url"], headers={"User-Agent": "romforge-setup"})
        with urllib.request.urlopen(req, timeout=120) as r, tmp.open("wb") as f:
            shutil.copyfileobj(r, f)
        tmp.rename(arc)
    got = sha256(arc)
    if got != t["sha256"]:
        raise RfError(f"{arc}: sha256 {got} does not match pack.toml ({t['sha256']}). Delete it and retry, "
                      f"or update the pin after checking the new release.")
    return arc


def extract(arc: Path, dst: Path) -> None:
    tmp = dst.with_name(dst.name + ".part")
    shutil.rmtree(tmp, ignore_errors=True)
    with zipfile.ZipFile(arc) as z:
        for m in z.namelist():                     # refuse absolute paths and ../ (zip slip)
            if m.startswith("/") or ".." in Path(m).parts:
                raise RfError(f"{arc.name}: unsafe path in archive: {m}")
        z.extractall(tmp)
    tmp.rename(dst)


def build_libasar(pack: Pack, spec: dict) -> None:
    out = TOOLS_DIR / pack.name / spec["dir"] / "libasar.so"
    if out.exists():
        return
    src = ROOT / spec["source"] / "src" / "asar"
    cml = (src / "CMakeLists.txt")
    if not cml.exists():
        raise RfError(f"{src} missing: run `make setup` first (it clones asar)")
    # ASAR_SHARED_SOURCE_FILES (asar src/asar/CMakeLists.txt:142-158) + the Linux helper + the library interface
    shared = ["addr2line", "arch-65816", "arch-spc700", "arch-superfx", "assembleblock", "crc32", "libcon",
              "libsmw", "libstr", "macro", "main", "asar_math", "virtualfile", "warnings", "errors", "platform/file-helpers"]
    files = [src / f"{s}.cpp" for s in shared] + [src / "platform/linux/file-helpers-linux.cpp",
                                                  src / "interface-lib.cpp"]
    missing = [str(f) for f in files if not f.exists()]
    if missing:
        raise RfError("libasar sources not found (asar version changed?): " + ", ".join(missing))
    out.parent.mkdir(parents=True, exist_ok=True)
    print("  building libasar.so (g++) ...", flush=True)
    subprocess.run(["g++", "-std=c++14", "-O2", "-w", "-fPIC", "-shared", "-Dlinux", "-Dstricmp=strcasecmp",
                    "-DASAR_SHARED", f"-I{src}", *map(str, files), "-o", str(out)], check=True)


def build_uberasm(pack: Pack, spec: dict, libasar: Path) -> None:
    out = TOOLS_DIR / pack.name / spec["dir"]
    if (out / "UberASMTool").exists() and (out / "libasar.so").exists():
        return
    if not shutil.which("dotnet"):
        raise RfError("dotnet not found: `sudo apt-get install -y dotnet-sdk-10.0` (UberASMTool builds natively)")
    src = TOOLS_DIR / pack.name / "src" / "UberASMTool"
    if not src.exists():
        src.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(["git", "clone", "-q", "--depth", "1", "--branch", spec["tag"], spec["url"], str(src)], check=True)
    head = subprocess.run(["git", "-C", str(src), "rev-parse", "HEAD"], capture_output=True, text=True, check=True).stdout.strip()
    if head != spec["commit"]:
        raise RfError(f"{src} is at {head}, pack.toml pins {spec['commit']}")
    proj = src / "UberASMTool" / "UberASMTool.csproj"
    t = proj.read_text(encoding="utf-8-sig")       # retarget: net8.0 -> net10.0, x86 -> x64 (SMW-012)
    t = t.replace("<TargetFramework>net8.0</TargetFramework>", "<TargetFramework>net10.0</TargetFramework>")
    t = t.replace("'$(Platform)' == '' \">x86<", "'$(Platform)' == '' \">x64<").replace(
        "<PlatformTarget>x86</PlatformTarget>", "<PlatformTarget>x64</PlatformTarget>")
    proj.write_text(t, encoding="utf-8-sig")
    print("  building UberASMTool (dotnet) ...", flush=True)
    subprocess.run(["dotnet", "build", "-c", "Release", "-nologo", "-v", "q", "-o", str(out), str(proj)], check=True)
    shutil.copyfile(libasar, out / "libasar.so")


def install(pack: Pack) -> None:
    base = TOOLS_DIR / pack.name
    tools = pack.raw.get("tool", [])
    if not tools:
        print(f"pack {pack.name} has no [[tool]] entries")
        return
    for t in tools:
        dst = base / t["dir"]
        arc = fetch(t, base / "dl")
        if not dst.is_dir():
            extract(arc, dst)
        print(f"{t['name']:12} {t['version']:8} .tools/{pack.name}/{t['dir']}/{t['exe']}")
    native = pack.raw.get("native", {})
    if "libasar" in native:
        build_libasar(pack, native["libasar"])
        print(f"{'libasar':12} {'':8} .tools/{pack.name}/{native['libasar']['dir']}/libasar.so")
    if "uberasm" in native:
        build_uberasm(pack, native["uberasm"], base / native["libasar"]["dir"] / "libasar.so")
        print(f"{'uberasm-net':12} {native['uberasm']['tag']:8} .tools/{pack.name}/{native['uberasm']['dir']}/UberASMTool")
    for need in ("wine", "script"):
        if not shutil.which(need):
            print(f"warning: `{need}` not found; the {pack.name} build needs it (sudo apt-get install -y "
                  f"{'wine' if need == 'wine' else 'bsdutils'})")
