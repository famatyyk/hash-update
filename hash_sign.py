#!/usr/bin/env python3
"""
Hash.Update - ed25519 signer/verifier for manifests.

Uzywa Python 'cryptography' (jesli zainstalowane). Pozwala:
  genkeys  -> generuje para kluczy (private/public) w katalogu keys/
  sign     -> podpisuje manifest (SHA256 plikow + metadane) kluczem prywatnym
  verify   -> sprawdza podpis manifestu kluczem publicznym

Bezpieczenstwo: klucz prywatny NIE jest w repo w produkcji. Tutaj tylko prototyp.
"""
import sys
import os
import json
import hashlib
import base64
from pathlib import Path

try:
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey
    from cryptography.hazmat.primitives import serialization
except ImportError:
    print("BRAK BIBLIOTEKI cryptography (pip install cryptography)")
    sys.exit(2)

KEYS_DIR = Path(__file__).resolve().parent / "keys"


def _b64(b: bytes) -> str:
    return base64.b64encode(b).decode("ascii")


def _from_b64(s: str) -> bytes:
    return base64.b64decode(s)


def genkeys():
    KEYS_DIR.mkdir(exist_ok=True)
    priv = Ed25519PrivateKey.generate()
    pub = priv.public_key()
    priv_pem = priv.private_bytes(
        encoding=serialization.Encoding.PEM,
        format=serialization.PrivateFormat.PKCS8,
        encryption_algorithm=serialization.NoEncryption(),
    )
    pub_pem = pub.public_bytes(
        encoding=serialization.Encoding.PEM,
        format=serialization.PublicFormat.SubjectPublicKeyInfo,
    )
    (KEYS_DIR / "hash_private.key").write_bytes(priv_pem)
    (KEYS_DIR / "hash_public.key").write_text(pub_pem.decode("ascii"))
    print(f"Klucze wygenerowane w: {KEYS_DIR}")
    print("  hash_private.key  (TAJNE - nie commituj do repo!)")
    print("  hash_public.key   (publiczne - dolacz do manifestu)")


def _canonical_manifest(manifest_path: Path) -> bytes:
    """Kanoniczny json do podpisu (deterministyczny)."""
    data = json.loads(manifest_path.read_text(encoding="utf-8"))
    # Usun stare pola sygnatury, jesli podpisujemy ponownie
    data.pop("Signature", None)
    data.pop("PublicKey", None)
    canonical = json.dumps(data, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
    return canonical.encode("utf-8")


def sign(manifest_path: str, priv_key: str = None):
    manifest_path = Path(manifest_path)
    if priv_key is None:
        priv_key = KEYS_DIR / "hash_private.key"
    priv_pem = Path(priv_key).read_bytes()
    priv = serialization.load_pem_private_key(priv_pem, password=None)
    canonical = _canonical_manifest(manifest_path)
    sig = priv.sign(canonical)
    data = json.loads(manifest_path.read_text(encoding="utf-8"))
    data["Signature"] = _b64(sig)
    pub_pem = (KEYS_DIR / "hash_public.key").read_text(encoding="utf-8")
    data["PublicKey"] = pub_pem
    manifest_path.write_text(json.dumps(data, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"Manifest podpisany: {manifest_path}")
    print(f"  Sygnatura (base64, pierwsze 32 znaki): {_b64(sig)[:32]}...")


def verify(manifest_path: str, pub_key: str = None):
    manifest_path = Path(manifest_path)
    data = json.loads(manifest_path.read_text(encoding="utf-8"))
    if "Signature" not in data:
        print("BRAK POLA Signature w manifeście")
        return False
    sig = _from_b64(data["Signature"])
    canonical = _canonical_manifest(manifest_path)
    if pub_key is None:
        # Uzyj PublicKey z manifestu
        if "PublicKey" not in data:
            print("BRAK PublicKey w manifeście ani w argumencie")
            return False
        pub_pem = data["PublicKey"]
    else:
        pub_pem = Path(pub_key).read_text(encoding="utf-8")
    pub = serialization.load_pem_public_key(pub_pem.encode("ascii") if isinstance(pub_pem, str) else pub_pem)
    try:
        pub.verify(sig, canonical)
        print("PODPIS OK - manifest autentyczny")
        return True
    except Exception as e:
        print(f"PODPIS NIEPLATNY - manifest zmieniony lub sfalszowany: {e}")
        return False


def main():
    if len(sys.argv) < 2:
        print("Uzycie: hash_sign.py <genkeys|sign|verify> [args]")
        sys.exit(1)
    cmd = sys.argv[1]
    if cmd == "genkeys":
        genkeys()
    elif cmd == "sign":
        manifest = sys.argv[2] if len(sys.argv) > 2 else "manifest.json"
        priv = sys.argv[3] if len(sys.argv) > 3 else None
        sign(manifest, priv)
    elif cmd == "verify":
        manifest = sys.argv[2] if len(sys.argv) > 2 else "manifest.json"
        pub = sys.argv[3] if len(sys.argv) > 3 else None
        ok = verify(manifest, pub)
        sys.exit(0 if ok else 1)
    else:
        print(f"Nieznane polecenie: {cmd}")
        sys.exit(1)


if __name__ == "__main__":
    main()
