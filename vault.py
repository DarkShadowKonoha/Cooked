"""A per-user, non-roaming Windows generic credential. No file fallback."""
import ctypes as ct
from ctypes import wintypes as win
import re
import sys

TARGET = "Cooked/Gemini"
GENERIC = 1
LOCAL_MACHINE = 2  # Same Windows user, on this PC only.
NOT_FOUND = 1168


class Credential(ct.Structure):
    _fields_ = [
        ("Flags", win.DWORD), ("Type", win.DWORD), ("TargetName", win.LPWSTR),
        ("Comment", win.LPWSTR), ("LastWritten", win.FILETIME),
        ("CredentialBlobSize", win.DWORD), ("CredentialBlob", ct.c_void_p),
        ("Persist", win.DWORD), ("AttributeCount", win.DWORD),
        ("Attributes", ct.c_void_p), ("TargetAlias", win.LPWSTR), ("UserName", win.LPWSTR),
    ]


class VaultError(Exception):
    """Fixed messages only. Credential values must never appear in diagnostics."""


class WindowsVault:
    def __init__(self, target=TARGET):
        if sys.platform != "win32":
            raise VaultError("Windows Credential Manager is required.")
        self.target = target
        self.api = ct.WinDLL("Advapi32.dll", use_last_error=True)
        pointer = ct.POINTER(Credential)
        self.api.CredReadW.argtypes = [win.LPCWSTR, win.DWORD, win.DWORD, ct.POINTER(pointer)]
        self.api.CredWriteW.argtypes = [pointer, win.DWORD]
        self.api.CredDeleteW.argtypes = [win.LPCWSTR, win.DWORD, win.DWORD]
        self.api.CredFree.argtypes = [ct.c_void_p]
        self.api.CredFree.restype = None

    def read(self, *, check_only=False):
        cred = ct.POINTER(Credential)()
        if not self.api.CredReadW(self.target, GENERIC, 0, ct.byref(cred)):
            if ct.get_last_error() == NOT_FOUND:
                return None
            raise VaultError("Windows could not access the saved key.")
        try:
            size = cred.contents.CredentialBlobSize
            if check_only:
                return bool(size)
            return ct.string_at(cred.contents.CredentialBlob, size)
        finally:
            self.api.CredFree(cred)

    def save(self, text):
        key = text.strip()
        if not re.fullmatch(r"[A-Za-z0-9._-]{24,512}", key):
            raise VaultError("Enter just your Gemini API key, without quotes or extra text.")
        buf = ct.create_string_buffer(key.encode("ascii"))
        try:
            cred = Credential(Type=GENERIC, TargetName=self.target, UserName="Cooked",
                              Persist=LOCAL_MACHINE, CredentialBlobSize=len(key),
                              CredentialBlob=ct.addressof(buf))
            if not self.api.CredWriteW(ct.byref(cred), 0):
                raise VaultError("Windows could not store the key. Check Credential Manager.")
        finally:
            ct.memset(buf, 0, ct.sizeof(buf))

    def forget(self):
        if not self.api.CredDeleteW(self.target, GENERIC, 0) and ct.get_last_error() != NOT_FOUND:
            raise VaultError("Windows could not remove the key. Check Credential Manager.")
