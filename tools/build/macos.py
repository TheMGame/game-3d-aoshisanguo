#!/usr/bin/env python3
"""Export a universal macOS test build with Godot 4.7 and the macOS templates."""

import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import zipfile


ROOT = Path(__file__).resolve().parents[2]
CLIENT = ROOT / "client"
BUILD = ROOT / "build"
APP = "SanFenTianXia.app"
ARCHIVE = "SanFenTianXia-macos-universal.zip"
# On a fresh headless runner the Terrain3D editor panel expects display
# preferences that do not yet exist. The runtime GDExtension loads separately.
BUILD_SETTINGS = """[editor_plugins]
enabled=PackedStringArray()

[rendering]
textures/vram_compression/import_s3tc_bptc=true
textures/vram_compression/import_etc2_astc=true
"""


def stage_project(project):
    # Use the working copies of tracked files. Do not import local caches,
    # ignored development data or machine-specific settings into the package.
    excluded = (".env*", "*.pem", "*.key", "*.p12", "*.pfx", "credentials*", "secrets.*",
                "id_rsa", "id_ed25519", "id_ecdsa", "override.cfg", ".godot/**")
    files = subprocess.check_output(
        ["git", "ls-files", "-z", "--", ".", *[":(exclude,glob,icase)**/" + p for p in excluded]],
        cwd=CLIENT,
    )
    for raw in files.split(b"\0"):
        if not raw:
            continue
        relative = Path(os.fsdecode(raw))
        source = CLIENT / relative
        if (relative.is_absolute() or ".." in relative.parts or source.resolve() != source
                or not source.is_file()):
            raise RuntimeError("Expected a regular tracked file inside client/")
        target = project / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)


def godot_step(stage, label, executable, *args, env=None):
    print(f"Running {label} ...", flush=True)
    log = stage / f"macos-{label}.log"
    result = subprocess.run(
        [executable, "--headless", "--log-file", log, *args],
        cwd=stage, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=1800,
    )
    if (result.returncode or not log.is_file() or b"ERROR:" in result.stdout
            or b"ERROR:" in log.read_bytes()):
        if not log.is_file() or not log.stat().st_size:
            log.write_bytes(result.stdout)
        log.replace(BUILD / log.name)
        raise RuntimeError(f"{label} failed. See build/{log.name}")


def verify_app(stage, app):
    contents = app / "Contents"
    with (contents / "Info.plist").open("rb") as stream:
        name = plistlib.load(stream)["CFBundleExecutable"]
    if not isinstance(name, str) or not name or Path(name).name != name or name in (".", ".."):
        raise RuntimeError("Invalid app executable name")
    executable = contents / "MacOS" / name
    pck = contents / "Resources" / (name + ".pck")
    terrain = contents / "Frameworks/libterrain.macos.release.framework/libterrain.macos.release"
    for path in (executable, pck, terrain):
        if not path.resolve().is_relative_to(app) or not path.is_file() or not path.stat().st_size:
            raise RuntimeError(f"Missing or invalid {path.name} in the extracted app")
    for binary in (executable, terrain):
        archs = subprocess.check_output(["lipo", "-archs", binary], text=True).split()
        if not {"arm64", "x86_64"}.issubset(archs):
            raise RuntimeError(f"Expected a universal binary for {binary.name}")
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    # Keep the smoke test independent of the player's preferences and saves.
    home = stage / "test-home"
    home.mkdir()
    godot_step(stage, "startup", executable, "--quit-after", "5", env={
        "HOME": str(home), "CFFIXED_USER_HOME": str(home), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
    })


def package_app(stage, payload):
    print("Packaging and checking the extracted ZIP ...", flush=True)
    archive = stage / ARCHIVE
    # zipfile marks Chinese filenames as UTF-8 and records Unix executable bits.
    with zipfile.ZipFile(archive, "x", compression=zipfile.ZIP_DEFLATED) as bundle:
        for entry in sorted(payload.rglob("*")):
            if entry.is_symlink() or not entry.resolve().is_relative_to(payload):
                raise RuntimeError("Unexpected link in the macOS export")
            bundle.write(entry, entry.relative_to(payload))
    extracted = stage / "check"
    subprocess.run(["ditto", "-x", "-k", archive, extracted], check=True)
    verify_app(stage, extracted / APP)
    archive.replace(BUILD / ARCHIVE)


def main():
    if sys.platform != "darwin":
        raise RuntimeError("Run on macOS with Xcode Command Line Tools installed.")
    editor = Path(os.environ.get("GODOT_BIN") or "/Applications/Godot.app/Contents/MacOS/Godot")
    if (not editor.is_absolute() or ".." in editor.parts or not editor.is_file()
            or not os.access(editor, os.X_OK) or editor.parts[-3:] != ("Contents", "MacOS", "Godot")):
        raise RuntimeError("Set GODOT_BIN to the absolute path of the Godot.app/Contents/MacOS/Godot executable.")
    if not subprocess.check_output([editor, "--version"], timeout=30).startswith(b"4.7."):
        raise RuntimeError("Expected Godot 4.7 with matching export templates.")
    if CLIENT.is_symlink() or BUILD.is_symlink():
        raise RuntimeError("Expected local client/ and build/ directories.")
    BUILD.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="macos-", dir=BUILD) as temp:
        stage = Path(temp)
        project = stage / "client"
        payload = stage / "payload"
        payload.mkdir()
        stage_project(project)

        # The theme references an imported font. Bootstrap the import without
        # the theme, then export with the real theme and both GPU formats.
        # Editor tools ignore override.cfg, so adjust only the staged settings.
        settings = project / "project.godot"
        with settings.open("a", encoding="utf-8") as config:
            config.write("\n" + BUILD_SETTINGS)
        export_settings = settings.read_bytes()
        with settings.open("a", encoding="utf-8") as config:
            config.write('\n[gui]\ntheme/custom=""\n')
        godot_step(stage, "import", editor, "--path", project, "--import")
        settings.write_bytes(export_settings)
        godot_step(stage, "export", editor, "--path", project, "--export-release", "macOS", payload / APP)

        licenses = payload / "Licenses"
        licenses.mkdir()
        shutil.copyfile(project / "addons/terrain_3d/LICENSE.txt", licenses / "Terrain3D.txt")
        for font in ("LXGWWenKai-OFL.txt", "MaShanZheng-OFL.txt"):
            shutil.copyfile(project / "ui/fonts" / font, licenses / font)
        package_app(stage, payload)
    print(f"build/{ARCHIVE} ({(BUILD / ARCHIVE).stat().st_size / 1024**2:.1f} MiB)")


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(f"{Path(error.cmd[0]).name} failed with exit code {error.returncode}")
    except subprocess.TimeoutExpired:
        sys.exit("Godot timed out.")
    except OSError as error:
        sys.exit(f"macOS build failed: {error.strerror}")
    except RuntimeError as error:
        sys.exit(str(error))
