#!/usr/bin/env python3
#
# keystore.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# API keys, held only by the operating system: DPAPI on Windows, the login
# Keychain on macOS, and the Secret Service (secret-tool) on Linux. There is
# no plain text fallback. An environment variable always wins.

import os
import sys

import apppaths

SERVICES = ("telnyx", "elevenlabs")
STORE_NAME = "TTS-Studio"


class KeyStoreError(Exception):
    pass


def env_name(service):
    return f"{service.upper()}_API_KEY"


def _check(service):
    if service not in SERVICES:
        raise KeyStoreError(f"Unknown service '{service}'.")


def key_file(service):
    return apppaths.data_dir() / f"{service}.key"


def _dpapi(data, protect):
    """CryptProtectData / CryptUnprotectData for the current user."""
    import ctypes
    from ctypes import wintypes

    class Blob(ctypes.Structure):
        _fields_ = [("size", wintypes.DWORD), ("data", ctypes.POINTER(ctypes.c_char))]

    buffer = ctypes.create_string_buffer(data, len(data))
    source = Blob(len(data), ctypes.cast(buffer, ctypes.POINTER(ctypes.c_char)))
    result = Blob()
    function = (ctypes.windll.crypt32.CryptProtectData if protect
                else ctypes.windll.crypt32.CryptUnprotectData)
    if not function(ctypes.byref(source), None, None, None, None, 0, ctypes.byref(result)):
        raise KeyStoreError("Windows could not read the saved key. Save it again.")
    try:
        return ctypes.string_at(result.data, result.size)
    finally:
        ctypes.windll.kernel32.LocalFree(result.data)


def _secret_tool():
    tool = apppaths.find_tool("secret-tool")
    if not tool:
        raise KeyStoreError("secret-tool was not found. Install libsecret-tools (or libsecret), "
                            "or set the API key environment variable.")
    return tool


def save(service, key):
    _check(service)
    key = key.strip()
    if not key or any(c in key for c in '\r\n"\\'):
        raise KeyStoreError("That does not look like an API key.")
    if os.name == "nt":
        # Same file format as PowerShell's ConvertFrom-SecureString (version 1.x)
        path = key_file(service)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(_dpapi(key.encode("utf-16-le"), True).hex(), encoding="ascii")
    elif sys.platform == "darwin":
        # "security -i" reads the command from stdin, so the key is not in the process list
        command = f'add-generic-password -U -s {STORE_NAME} -a {service} -w "{key}"\n'
        result = apppaths.run(["/usr/bin/security", "-i"], input=command.encode())
        if result.returncode != 0 or result.stderr.strip():
            raise KeyStoreError("The Keychain did not save the key.")
    else:
        result = apppaths.run([_secret_tool(), "store", f"--label={STORE_NAME} {service}",
                               "application", "tts-studio", "service", service],
                              input=key.encode(), timeout=120)
        if result.returncode != 0:
            raise KeyStoreError("The key was not saved: "
                                + result.stderr.decode(errors="replace").strip())


def _stored(service):
    if os.name == "nt":
        path = key_file(service)
        if not path.is_file():
            return ""
        try:
            blob = bytes.fromhex(path.read_text(encoding="utf-8-sig").strip())
        except ValueError:
            raise KeyStoreError("The saved key file is damaged. Save the key again.") from None
        return _dpapi(blob, False).decode("utf-16-le")
    if sys.platform == "darwin":
        command = ["/usr/bin/security", "find-generic-password", "-s", STORE_NAME,
                   "-a", service, "-w"]
    else:
        command = [_secret_tool(), "lookup", "application", "tts-studio", "service", service]
    result = apppaths.run(command, timeout=120)
    return result.stdout.decode("utf-8") if result.returncode == 0 else ""


def get(service):
    _check(service)
    key = os.environ.get(env_name(service), "").strip() or _stored(service).strip()
    if not key:
        raise KeyStoreError(f"No {service} key. Use Set API Key, or set {env_name(service)}.")
    return key
