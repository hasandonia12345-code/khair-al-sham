#!/usr/bin/env python3
"""Configure AndroidManifest.xml, ProGuard keep rules, and launcher icons after `flutter create --platforms=android`."""

import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP_DIR = ROOT / "android" / "app"
MANIFEST_PATH = APP_DIR / "src" / "main" / "AndroidManifest.xml"
RES_DIR = APP_DIR / "src" / "main" / "res"
PROGUARD_PATH = APP_DIR / "proguard-rules.pro"
SOURCE_ICON = ROOT.parent / "icons" / "icon-512.png"

PERMISSIONS = [
    "android.permission.CAMERA",
    "android.permission.RECORD_AUDIO",
    "android.permission.VIBRATE",
]

SPEECH_QUERY_BLOCK = """    <queries>
        <intent>
            <action android:name="android.intent.action.RECOGNIZE_SPEECH" />
        </intent>
    </queries>"""

PROGUARD_RULES = """# Keep ML Kit, CameraX, and mobile_scanner classes in release APK builds
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_barcode.** { *; }
-keep class androidx.camera.** { *; }
-keep class dev.steenbakker.mobile_scanner.** { *; }
"""


def configure_manifest() -> None:
    if not MANIFEST_PATH.exists():
        print(f"ERROR: {MANIFEST_PATH} not found", file=sys.stderr)
        sys.exit(1)

    xml = MANIFEST_PATH.read_text(encoding="utf-8")

    xml = re.sub(
        r'android:label="[^"]*"',
        'android:label="خير الشام"',
        xml,
        count=1,
    )

    perm_lines = []
    for perm in PERMISSIONS:
        if perm not in xml:
            perm_lines.append(f'    <uses-permission android:name="{perm}" />')
    if perm_lines:
        xml = xml.replace(
            "<application",
            "\n".join(perm_lines) + "\n    <application",
            1,
        )

    if "android.intent.action.RECOGNIZE_SPEECH" not in xml:
        if "<queries>" in xml:
            xml = xml.replace(
                "<queries>",
                '<queries>\n        <intent>\n            <action android:name="android.intent.action.RECOGNIZE_SPEECH" />\n        </intent>',
                1,
            )
        else:
            xml = xml.replace("</manifest>", SPEECH_QUERY_BLOCK + "\n</manifest>", 1)

    MANIFEST_PATH.write_text(xml, encoding="utf-8")
    print("Configured AndroidManifest.xml successfully.")


def configure_proguard_and_gradle() -> None:
    PROGUARD_PATH.write_text(PROGUARD_RULES, encoding="utf-8")
    for gradle_name in ("build.gradle.kts", "build.gradle"):
        gradle_path = APP_DIR / gradle_name
        if not gradle_path.exists():
            continue
        text = gradle_path.read_text(encoding="utf-8")
        if "proguard-rules.pro" not in text and "buildTypes" in text:
            if gradle_name.endswith(".kts"):
                text = text.replace(
                    "release {",
                    'release {\n            isMinifyEnabled = false\n            isShrinkResources = false\n            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")',
                    1,
                )
            else:
                text = text.replace(
                    "release {",
                    "release {\n            minifyEnabled false\n            shrinkResources false\n            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'",
                    1,
                )
            gradle_path.write_text(text, encoding="utf-8")
            print(f"Configured {gradle_name} release keep rules successfully.")


def configure_icons() -> None:
    if not SOURCE_ICON.exists():
        print(f"WARN: source icon {SOURCE_ICON} not found; keeping default Flutter icon.")
        return

    sizes = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    has_convert = shutil.which("convert") is not None

    for folder, px in sizes.items():
        target_dir = RES_DIR / folder
        target_dir.mkdir(parents=True, exist_ok=True)
        target_file = target_dir / "ic_launcher.png"
        if has_convert:
            subprocess.run(
                ["convert", str(SOURCE_ICON), "-resize", f"{px}x{px}", str(target_file)],
                check=True,
            )
        else:
            shutil.copy2(SOURCE_ICON, target_file)

    print("Configured Android launcher icons successfully.")


if __name__ == "__main__":
    configure_manifest()
    configure_proguard_and_gradle()
    configure_icons()
