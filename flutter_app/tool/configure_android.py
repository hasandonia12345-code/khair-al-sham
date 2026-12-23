#!/usr/bin/env python3
"""Configure AndroidManifest.xml, ProGuard keep rules, optional release signing, and launcher icons after `flutter create --platforms=android`."""

import base64
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ANDROID_DIR = ROOT / "android"
APP_DIR = ANDROID_DIR / "app"
MANIFEST_PATH = APP_DIR / "src" / "main" / "AndroidManifest.xml"
RES_DIR = APP_DIR / "src" / "main" / "res"
PROGUARD_PATH = APP_DIR / "proguard-rules.pro"
KEYSTORE_PATH = APP_DIR / "upload-keystore.jks"
KEY_PROPS_PATH = ANDROID_DIR / "key.properties"
SOURCE_ICON = ROOT.parent / "icons" / "icon-512.png"

PERMISSIONS = [
    "android.permission.INTERNET",
    "android.permission.CAMERA",
    "android.permission.RECORD_AUDIO",
    "android.permission.VIBRATE",
    "android.permission.REQUEST_INSTALL_PACKAGES",
]

SPEECH_QUERY_BLOCK = """    <queries>
        <intent>
            <action android:name="android.intent.action.RECOGNIZE_SPEECH" />
        </intent>
        <intent>
            <action android:name="android.speech.RecognitionService" />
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
                '<queries>\n        <intent>\n            <action android:name="android.intent.action.RECOGNIZE_SPEECH" />\n        </intent>\n        <intent>\n            <action android:name="android.speech.RecognitionService" />\n        </intent>',
                1,
            )
        else:
            xml = xml.replace("</manifest>", SPEECH_QUERY_BLOCK + "\n</manifest>", 1)

    MANIFEST_PATH.write_text(xml, encoding="utf-8")
    print("Configured AndroidManifest.xml successfully.")


def _setup_optional_release_signing() -> bool:
    b64 = os.environ.get("ANDROID_KEYSTORE_BASE64", "").strip()
    store_pwd = os.environ.get("ANDROID_KEYSTORE_PASSWORD", "").strip()
    key_alias = os.environ.get("ANDROID_KEY_ALIAS", "").strip()
    key_pwd = os.environ.get("ANDROID_KEY_PASSWORD", "").strip()

    if not (b64 and store_pwd and key_alias and key_pwd):
        print("No release keystore secrets configured; using Flutter default debug signing.")
        return False

    KEYSTORE_PATH.write_bytes(base64.b64decode(b64))
    KEY_PROPS_PATH.write_text(
        f"storePassword={store_pwd}\n"
        f"keyPassword={key_pwd}\n"
        f"keyAlias={key_alias}\n"
        f"storeFile=upload-keystore.jks\n",
        encoding="utf-8",
    )
    print("Wrote upload-keystore.jks and key.properties from GitHub Secrets.")
    return True


def configure_proguard_and_gradle() -> None:
    PROGUARD_PATH.write_text(PROGUARD_RULES, encoding="utf-8")
    has_release_signing = _setup_optional_release_signing()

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

        if has_release_signing and "key.properties" not in text:
            if gradle_name.endswith(".kts"):
                header = (
                    "import java.util.Properties\n"
                    "import java.io.FileInputStream\n\n"
                    "val keystoreProperties = Properties()\n"
                    'val keystorePropertiesFile = rootProject.file("key.properties")\n'
                    "if (keystorePropertiesFile.exists()) {\n"
                    "    keystoreProperties.load(FileInputStream(keystorePropertiesFile))\n"
                    "}\n\n"
                )
                text = header + text
                signing_block = (
                    "    signingConfigs {\n"
                    '        create("release") {\n'
                    '            keyAlias = keystoreProperties.getProperty("keyAlias")\n'
                    '            keyPassword = keystoreProperties.getProperty("keyPassword")\n'
                    '            storeFile = file(keystoreProperties.getProperty("storeFile"))\n'
                    '            storePassword = keystoreProperties.getProperty("storePassword")\n'
                    "        }\n"
                    "    }\n\n"
                    "    buildTypes {"
                )
                text = text.replace("    buildTypes {", signing_block, 1)
                text = text.replace(
                    'signingConfig = signingConfigs.getByName("debug")',
                    'signingConfig = signingConfigs.getByName("release")',
                    1,
                )
            else:
                header = (
                    "def keystoreProperties = new Properties()\n"
                    "def keystorePropertiesFile = rootProject.file('key.properties')\n"
                    "if (keystorePropertiesFile.exists()) {\n"
                    "    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))\n"
                    "}\n\n"
                )
                text = header + text
                signing_block = (
                    "    signingConfigs {\n"
                    "        release {\n"
                    "            keyAlias keystoreProperties['keyAlias']\n"
                    "            keyPassword keystoreProperties['keyPassword']\n"
                    "            storeFile file(keystoreProperties['storeFile'])\n"
                    "            storePassword keystoreProperties['storePassword']\n"
                    "        }\n"
                    "    }\n\n"
                    "    buildTypes {"
                )
                text = text.replace("    buildTypes {", signing_block, 1)
                text = text.replace(
                    "signingConfig signingConfigs.debug",
                    "signingConfig signingConfigs.release",
                    1,
                )
            print(f"Configured permanent release keystore signing in {gradle_name}.")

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
