"""Build the ARM64 plugin runtime inside the HAP staging directory."""
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile

work = Path(sys.argv[1]).resolve()
ndk = Path(os.environ["OHOS_NDK_HOME"])
llvm = ndk / "llvm/bin"
cache = Path(os.environ.get("OHOS_RUNTIME_CACHE", Path.home() / ".cache/magpie/ohos"))
cache.mkdir(parents=True, exist_ok=True)


def fetch(url, expected):
    path = cache / url.rsplit("/", 1)[1]
    with tempfile.TemporaryDirectory(dir=cache) as tmp:
        archive = path
        if not path.exists():
            archive = Path(tmp) / path.name
            subprocess.run(["curl", "-fsSL", "--proto", "=https", "--retry", "2",
                            "--connect-timeout", "20", "--max-time", "300",
                            "-o", archive, url], check=True)
        if hashlib.sha256(archive.read_bytes()).hexdigest() != expected:
            sys.exit(f"SHA-256 mismatch for {path}")
        if archive != path:
            archive.replace(path)
    return path


# Use the plugin host's version and release digest for the HAP too.
source = Path("internal/plugin/bun.go").read_text()
version = re.search(r'const BunVersion = "([\d.]+)"', source)[1]
digest = re.search(r'"bun-linux-aarch64-musl\.zip":\s*"([a-f0-9]{64})"', source)[1]
release = re.search(r'var bunRelease = "([^"]+)"', source)[1]
archive = fetch(f"{release}/bun-v{version}/bun-linux-aarch64-musl.zip", digest)
with zipfile.ZipFile(archive) as z:
    (work / "bun").write_bytes(z.read("bun-linux-aarch64-musl/bun"))

# Build a private loader. Only the plugin host uses this libc.
musl = fetch("https://distfiles.alpinelinux.org/distfiles/v3.22/musl-1.2.5.tar.gz",
             "a9a118bbe84d8764da0ea0d28b3ab3fae8477fc7e4085d90102b8596fc7c75e4")
subprocess.run(["tar", "-xzf", musl, "-C", work], check=True)
src = work / "musl-1.2.5"
patch = Path(__file__).with_name("musl-close-range.patch").resolve()
subprocess.run(["patch", "-p1", "-i", patch], cwd=src, check=True)
clang = llvm / "clang"
builtins = subprocess.check_output(
    [clang, "--target=aarch64-linux-ohos", "--print-libgcc-file-name"], text=True).strip()
subprocess.run(["./configure", "--target=aarch64-linux-musl", "--disable-static",
                "--disable-wrapper"], cwd=src, check=True,
               env=dict(os.environ, CC=f"{clang} --target=aarch64-linux-musl -fuse-ld=lld -Wno-unused-command-line-argument",
                        CFLAGS="-O2 -mno-outline-atomics", LIBCC=builtins))
subprocess.run(["make", "-s", "-j8", "lib/libc.so"], cwd=src, check=True)

# musl maps the first load segment over the whole library initially. Keep
# code in a separate segment so that first mapping only needs read access.
alpine = "https://dl-cdn.alpinelinux.org/alpine/v3.22/main/aarch64"
for pkg, sha in (
    ("libstdc++-dev", "a606b1b4a2cebce71443c3c27876cec4b6d51a5216e362d8674760d6b1586b69"),
    ("gcc", "0224b985a055ef90324dee9a65c5683f28499f0798db23cae90b40ebba620772"),
):
    apk = fetch(f"{alpine}/{pkg}-14.2.0-r6.apk", sha)
    with tarfile.open(apk, "r:gz", ignore_zeros=True) as tg:
        for entry in tg:
            name = Path(entry.name).name
            if entry.isfile() and name in ("libstdc++.a", "libgcc.a", "libgcc_eh.a"):
                (work / name).write_bytes(tg.extractfile(entry).read())
subprocess.run([llvm / "ld.lld", "-z", "separate-code", "-shared", "--eh-frame-hdr",
                "--hash-style=both", "-soname", "libstdc++.so.6", "--whole-archive",
                "libstdc++.a", "--no-whole-archive", "--start-group", "libgcc_eh.a",
                "libgcc.a", "--end-group", "-o", work / "libstdc++.so.6"], cwd=work, check=True)

# The private HNP installs these beside the Go executable. Only the loader
# and Bun need to make network requests for the host and package manager.
bin_dir = work / "magpie/bin"
bin_dir.mkdir(parents=True)
permissions = work / "permissions.json"
permissions.write_text('{"requestPermissions":[{"name":"ohos.permission.INTERNET"}]}')
for name, elf in (("muslbin", src / "lib/libc.so"), ("bun", work / "bun")):
    subprocess.run([llvm / "llvm-objcopy", "--add-section", f".permission={permissions}",
                    elf, bin_dir / name], check=True)
    (bin_dir / name).chmod(0o755)
shutil.move(work / "libstdc++.so.6", bin_dir)

notices = work / "project/entry/src/main/resources/rawfile/licenses"
notices.mkdir(parents=True, exist_ok=True)
shutil.copyfile(src / "COPYRIGHT", notices / "musl.txt")
shutil.copyfile("THIRD_PARTY_NOTICES", notices / "magpie.txt")
