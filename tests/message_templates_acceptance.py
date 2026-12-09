#!/usr/bin/env python3
"""Exercise the native picker with private state, fake focus and a focus-guard mutation."""
import hashlib
import json
import platform
import plistlib
from pathlib import Path
import select
import shutil
import subprocess
import tempfile
import uuid

ROOT = Path(__file__).resolve().parents[1]
SOURCES = (
    "MessageTemplates.swift",
    "MessageTemplateSystem.swift",
    "MessageTemplateWindows.swift",
    "MessageTemplateController.swift",
    "MessageTemplateTests.swift",
)
ENTRY = """import AppKit
@main enum TemplateFixture {
    static func main() throws {
        let argument = CommandLine.arguments[1]
        if argument.hasPrefix("--") { try messageTemplateHotKeyProbe(argument) }
        else { try messageTemplateTests(root: URL(fileURLWithPath: argument, isDirectory: true)) }
    }
}
"""


def check_native_hotkey(binary):
    with subprocess.Popen([str(binary), "--hold"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as holder:
        try:
            ready, _, _ = select.select([holder.stdout], [], [], 10)
            assert ready and holder.stdout.readline().strip() == "REGISTERED", "native fixture could not claim its test chord"
            contender = subprocess.run([str(binary), "--collide"], capture_output=True, text=True, timeout=10)
            assert contender.returncode == 0, contender.stdout + contender.stderr
        finally:
            if holder.poll() is None:
                try:
                    holder.communicate("\n", timeout=5)
                except subprocess.TimeoutExpired:
                    holder.kill()
                    holder.communicate()
        assert holder.returncode == 0, "native fixture failed to release its chord"
    dispatch = subprocess.run([str(binary), "--dispatch"], capture_output=True, text=True, timeout=10)
    assert dispatch.returncode == 0, dispatch.stdout + dispatch.stderr
    modifier = subprocess.run([str(binary), "--modifiers"], capture_output=True, text=True, timeout=10)
    assert modifier.returncode == 0, modifier.stdout + modifier.stderr


def run_fixture(root, mutation=None):
    root.mkdir()
    bundle_id = f"local.NoSleep.MessageTemplateFixture.{uuid.uuid4().hex}"
    sources = root / "sources"
    sources.mkdir()
    for path in SOURCES:
        shutil.copyfile(ROOT / "Sources" / path, sources / path)
    if mutation == "focus":
        model = sources / SOURCES[0]
        original = model.read_text()
        anchor = "guard let original, currentTarget() == original else"
        assert original.count(anchor) == 1, "focus mutation needs one exact guard"
        model.write_text(original.replace(anchor, "guard let original else"))
    if mutation == "send":
        system = sources / "MessageTemplateSystem.swift"
        original = system.read_text()
        anchor = "CGKeyCode(kVK_ANSI_V)"
        assert original.count(anchor) == 2, "send mutation needs the exact down/up pair"
        system.write_text(original.replace(anchor, "CGKeyCode(kVK_Return)"))
    entry = sources / "Entry.swift"
    entry.write_text(ENTRY)
    bundle = root / "NoSleep UI Fixture.app"
    binary = bundle / "Contents" / "MacOS" / "Fixture"
    binary.parent.mkdir(parents=True)
    resources = bundle / "Contents" / "Resources"
    resources.mkdir()
    shutil.copyfile(ROOT / "Resources" / "NoSleep.icns", resources / "NoSleep.icns")
    (bundle / "Contents" / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleIdentifier": bundle_id,
        "CFBundleExecutable": "Fixture",
        "CFBundleIconFile": "NoSleep.icns",
        "CFBundlePackageType": "APPL",
        "LSUIElement": True,
    }))
    module_cache = ROOT / "build" / "message-templates-test-cache"
    build = subprocess.run(
        ["swiftc", "-module-cache-path", str(module_cache), *map(str, sorted(sources.glob("*.swift"))), "-o", str(binary)],
        capture_output=True, text=True, timeout=100,
    )
    assert build.returncode == 0, build.stderr
    subprocess.run(["codesign", "--force", "--sign", "-", str(bundle)], check=True, capture_output=True)
    if not mutation:
        check_native_hotkey(binary)
    state = root / "state"
    state.mkdir()
    result = subprocess.run([str(binary), str(state)], capture_output=True, text=True, timeout=30)
    return result, state


def main():
    if platform.system() != "Darwin":
        print("DEFERRED: native message templates require macOS")
        return
    with tempfile.TemporaryDirectory(prefix="nosleep-message-templates-") as directory:
        root = Path(directory)
        clean, state = run_fixture(root / "clean")
        assert clean.returncode == 0, clean.stdout + clean.stderr
        faulty, _ = run_fixture(root / "wrong-field", mutation="focus")
        assert faulty.returncode != 0 and "FAIL: changed field received a paste" in faulty.stderr, faulty.stdout + faulty.stderr
        faulty, _ = run_fixture(root / "send-key", mutation="send")
        assert faulty.returncode != 0 and "FAIL: paste keystroke was not exactly Command-V down/up" in faulty.stderr, faulty.stdout + faulty.stderr
        out = ROOT / "build" / "message-templates-acceptance"
        out.mkdir(parents=True, exist_ok=True)
        for name in ("picker-light.png", "picker-dark.png", "settings-light.png", "settings-dark.png", "permission.png"):
            shutil.copyfile(state / name, out / name)
        (out / "receipt.json").write_text(json.dumps({
            "result": "passed",
            "sources": {name: hashlib.sha256((ROOT / "Sources" / name).read_bytes()).hexdigest() for name in SOURCES},
            "focusGuardMutationCaught": True,
            "sendKeyMutationCaught": True,
            "nativeExclusiveHotkey": True,
            "nativeHotkeyDispatcher": True,
            "usesGeneralClipboard": False,
            "usesRealPower": False,
            "changesAccessibilityPermissions": False,
        }, indent=2) + "\n")
        print(clean.stdout, end="")
        print("PASS: baseline fixture and wrong-field and send-key mutations")


if __name__ == "__main__":
    main()
