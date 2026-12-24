#!/usr/bin/env python3
"""Validate a Release Pagehum.app for Mac. --distribution also checks Developer ID signing."""
import argparse
import plistlib
import subprocess
import sys
from pathlib import Path
from xml.parsers.expat import ExpatError

FORBIDDEN_ENTITLEMENTS = (
    'com.apple.security.cs.disable-library-validation',
    'com.apple.security.get-task-allow',
    'com.apple.security.application-groups',
)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify_bundle(app, version=None):
    contents = app / 'Contents'
    info = plistlib.loads((contents / 'Info.plist').read_bytes())
    require(info['CFBundleSupportedPlatforms'] == ['MacOSX'], 'App must target macOS')
    require(info['CFBundleIdentifier'] == 'com.mieraidihaimu.pagehum', 'Unexpected bundle identifier')
    require(info['LSMinimumSystemVersion'] == '15.6', 'Minimum macOS version must be 15.6')
    if version is not None:
        require(info['CFBundleShortVersionString'] == version,
                f"App version {info['CFBundleShortVersionString']} does not match {version}")
    require((contents / 'MacOS' / info['CFBundleExecutable']).is_file(), 'Main executable is missing')
    for name in ('KokoroSwift', 'MLX', 'Cmlx'):
        require((contents / f'Frameworks/{name}.framework').is_dir(), f'{name}.framework is missing')
    privacy = plistlib.loads((contents / 'Resources/PrivacyInfo.xcprivacy').read_bytes())
    require(privacy.get('NSPrivacyTracking') is False, 'App declares tracking')
    require(not list(app.rglob('*.appex')), 'The iOS share extension must not be in the Mac app')
    for name in ('kokoro-v1_0.safetensors', 'voices.npz'):
        require(not list(app.rglob(name)), f'Release app unexpectedly bundles {name}')


def verify_signature(details, entitlements):
    require('Authority=Developer ID Application:' in details, 'App is not signed with Developer ID')
    require(any(line.startswith('CodeDirectory') and 'runtime' in line for line in details.splitlines()),
            'Hardened runtime is not enabled')
    require('Timestamp=' in details, 'Signature has no secure timestamp')
    require(entitlements.get('com.apple.security.app-sandbox') is True, 'App sandbox is not enabled')
    for key in FORBIDDEN_ENTITLEMENTS:
        require(key not in entitlements, f'Unexpected entitlement {key}')


def codesign(*arguments):
    return subprocess.run(['codesign', *map(str, arguments)], capture_output=True, check=True)


def verify_distribution(app):
    codesign('--verify', '--deep', '--strict', app)
    details = codesign('--display', '--verbose=4', app).stderr.decode()
    entitlements = plistlib.loads(codesign('--display', '--entitlements', '-', '--xml', app).stdout)
    verify_signature(details, entitlements)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('app', type=Path)
    parser.add_argument('--version')
    parser.add_argument('--distribution', action='store_true')
    arguments = parser.parse_args()
    try:
        verify_bundle(arguments.app, arguments.version)
        if arguments.distribution:
            verify_distribution(arguments.app)
    except subprocess.CalledProcessError as error:
        sys.exit(f'Mac app verification failed: {error.stderr.decode().strip()}')
    except (OSError, ValueError, KeyError, ExpatError, plistlib.InvalidFileException) as error:
        sys.exit(f'Mac app verification failed: {error}')
    print(f'Mac app checks passed: {arguments.app}')


if __name__ == '__main__':
    main()
