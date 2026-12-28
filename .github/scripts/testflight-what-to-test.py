#!/usr/bin/env python3
"""Validate TestFlight What to Test notes and apply them after a manual upload.

Xcode Cloud reads WhatToTest.<locale>.txt from a TestFlight folder beside the
workspace or the xcodeproj. This repository keeps both copies, the same way
ci_scripts/ is duplicated, because the workflow in App Store Connect may point
at either. GitHub Actions uploads do not go through Xcode Cloud, so after
altool or iTMSTransporter succeeds this script polls App Store Connect and
sets betaBuildLocalizations.whatsNew.

    python3 .github/scripts/testflight-what-to-test.py validate
    python3 .github/scripts/testflight-what-to-test.py apply \\
      --version 0.5.1 --build 32 \\
      --key-id "$ASC_KEY_ID" --issuer-id "$ASC_ISSUER_ID" --key-path "$ASC_KEY_PATH"

`apply` never prints the API key or the JWT. A timeout after a successful
upload is a warning and exit 0: Apple's processing queue must not fail a
signed upload. Validation failures exit 1.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable, Mapping

REPO_ROOT = Path(__file__).resolve().parents[2]
NOTES_NAME = "WhatToTest.en-US.txt"
CANONICAL_NOTES = Path("TestFlight") / NOTES_NAME
PROJECT_NOTES = Path("HolmdelApp") / "TestFlight" / NOTES_NAME
CHANGELOG = Path("CHANGELOG.md")
MAX_CHARS = 4000
LOCALE = "en-US"
BUNDLE_ID = "com.cascadiacollections.holmdel"
API_BASE = "https://api.appstoreconnect.apple.com"
JWT_LIFETIME_SECONDS = 15 * 60
JWT_AUDIENCE = "appstoreconnect-v1"
DEFAULT_TIMEOUT_SECONDS = 12 * 60
DEFAULT_INTERVAL_SECONDS = 15
MAX_PAGES = 100
USER_AGENT = "shoutkit-testflight-what-to-test"

HttpFn = Callable[[str, str, Mapping[str, str], bytes | None], "HttpResponse"]
SleepFn = Callable[[float], None]
ClockFn = Callable[[], float]


@dataclass(frozen=True)
class HttpResponse:
    status: int
    body: bytes
    headers: Mapping[str, str]


@dataclass(frozen=True)
class NotesFile:
    path: Path
    text: str


class NotesError(Exception):
    """The What to Test file cannot be used."""


class ApplyError(Exception):
    """App Store Connect rejected a request or the credentials are unusable."""


def repo_root_from(start: Path | None = None) -> Path:
    return (start or REPO_ROOT).resolve()


def notes_paths(root: Path) -> tuple[Path, Path]:
    return root / CANONICAL_NOTES, root / PROJECT_NOTES


def decode_utf8(raw: bytes, path: Path) -> str:
    if raw.startswith(b"\xef\xbb\xbf"):
        raise NotesError(f"{path} starts with a UTF-8 BOM. Save it as plain UTF-8.")
    try:
        return raw.decode("utf-8")
    except UnicodeDecodeError as exc:
        raise NotesError(f"{path} is not valid UTF-8 ({exc.reason}).") from exc


def validate_notes_text(text: str, path: Path) -> str:
    if "\x00" in text:
        raise NotesError(f"{path} contains a NUL byte.")
    stripped = text.strip()
    if not stripped:
        raise NotesError(f"{path} is empty.")
    if len(stripped) > MAX_CHARS:
        raise NotesError(
            f"{path} is {len(stripped)} characters; TestFlight What to Test "
            f"allows at most {MAX_CHARS}."
        )
    return stripped


def read_notes_file(path: Path) -> NotesFile:
    if not path.is_file():
        raise NotesError(f"{path} is missing.")
    text = decode_utf8(path.read_bytes(), path)
    return NotesFile(path=path, text=validate_notes_text(text, path))


def validate_notes(root: Path) -> NotesFile:
    canonical, project = notes_paths(root)
    left = read_notes_file(canonical)
    right = read_notes_file(project)
    if left.text != right.text:
        raise NotesError(
            f"{canonical} and {project} have drifted. Xcode Cloud may read "
            "either copy; keep them identical."
        )
    return left


def changelog_added_titles(changelog_text: str) -> list[str]:
    """Bold titles of Added bullets in the [Unreleased] section."""
    match = re.search(
        r"^## \[Unreleased\]\s*(.*?)(?=^## \[|\Z)",
        changelog_text,
        flags=re.M | re.S,
    )
    if not match:
        return []
    section = match.group(1)
    added = re.search(r"^### Added\s*(.*?)(?=^### |\Z)", section, flags=re.M | re.S)
    if not added:
        return []
    titles: list[str] = []
    for line in added.group(1).splitlines():
        found = re.match(r"^- \*\*(.+?)\*\*", line)
        if found:
            titles.append(found.group(1).rstrip("."))
    return titles


def changelog_warnings(notes: str, changelog_text: str) -> list[str]:
    warnings: list[str] = []
    if "0.5.1" not in notes:
        warnings.append("notes do not mention marketing version 0.5.1")
    if "ShoutKit" not in notes:
        warnings.append("notes do not mention ShoutKit")
    # Concise notes cannot list every changelog bullet. Warn only when none of
    # the Unreleased Added titles appear, which means the notes drifted off
    # the current tree entirely.
    titles = changelog_added_titles(changelog_text)
    if titles and not any(title in notes or title.split(".")[0] in notes for title in titles):
        warnings.append(
            "notes do not mention any [Unreleased] Added title from CHANGELOG.md"
        )
    return warnings


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def b64url_decode(text: str) -> bytes:
    padding = "=" * ((4 - len(text) % 4) % 4)
    return base64.urlsafe_b64decode(text + padding)


def der_ecdsa_to_jose(der: bytes) -> bytes:
    """Convert an OpenSSL DER ECDSA signature to the JWT R||S form (P-256)."""
    if len(der) < 8 or der[0] != 0x30:
        raise ApplyError("OpenSSL returned a signature that is not DER ECDSA.")
    length_byte = der[1]
    if length_byte & 0x80:
        num_len_bytes = length_byte & 0x7F
        if num_len_bytes == 0 or 2 + num_len_bytes > len(der):
            raise ApplyError("OpenSSL returned a malformed ECDSA signature.")
        seq_length = int.from_bytes(der[2 : 2 + num_len_bytes], "big")
        if seq_length < 0x80 or der[2] == 0:
            raise ApplyError("OpenSSL returned a non-canonical ECDSA signature.")
        index = 2 + num_len_bytes
    else:
        seq_length = length_byte
        index = 2
    seq_end = index + seq_length
    if seq_end != len(der):
        raise ApplyError("OpenSSL returned a malformed ECDSA signature.")

    def read_int(offset: int) -> tuple[bytes, int]:
        if offset + 1 >= seq_end or der[offset] != 0x02:
            raise ApplyError("OpenSSL returned a malformed ECDSA signature.")
        length = der[offset + 1]
        if length == 0 or length & 0x80:
            raise ApplyError("OpenSSL returned a malformed ECDSA signature.")
        start = offset + 2
        end = start + length
        if end > seq_end:
            raise ApplyError("OpenSSL returned a truncated ECDSA signature.")
        raw = der[start:end]
        if raw[0] & 0x80:
            raise ApplyError("OpenSSL returned a malformed ECDSA signature.")
        if len(raw) > 1 and raw[0] == 0x00 and (raw[1] & 0x80) == 0:
            raise ApplyError("OpenSSL returned a non-canonical ECDSA signature.")
        value = raw.lstrip(b"\x00") or b"\x00"
        if len(value) > 32:
            raise ApplyError("ECDSA signature integer is longer than P-256.")
        return value.rjust(32, b"\x00"), end

    r_bytes, index = read_int(index)
    s_bytes, index = read_int(index)
    if index != seq_end:
        raise ApplyError("OpenSSL returned trailing bytes in the ECDSA signature.")
    return r_bytes + s_bytes


def sign_es256(signing_input: bytes, key_path: Path) -> bytes:
    if not key_path.is_file():
        raise ApplyError("App Store Connect API key file is missing.")
    try:
        completed = subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", str(key_path)],
            input=signing_input,
            capture_output=True,
            check=False,
        )
    except FileNotFoundError as exc:
        raise ApplyError("openssl is required to sign the App Store Connect JWT.") from exc
    if completed.returncode != 0:
        raise ApplyError("Could not sign the App Store Connect JWT with the API key.")
    return der_ecdsa_to_jose(completed.stdout)


def jwt_header(key_id: str) -> dict[str, str]:
    return {"alg": "ES256", "kid": key_id, "typ": "JWT"}


def jwt_payload(issuer_id: str, now: int, lifetime: int = JWT_LIFETIME_SECONDS) -> dict[str, Any]:
    if lifetime <= 0 or lifetime > 20 * 60:
        raise ApplyError("JWT lifetime must be between 1 second and 20 minutes.")
    return {
        "iss": issuer_id,
        "iat": now,
        "exp": now + lifetime,
        "aud": JWT_AUDIENCE,
    }


def make_jwt(
    key_id: str,
    issuer_id: str,
    key_path: Path,
    now: int | None = None,
    lifetime: int = JWT_LIFETIME_SECONDS,
) -> str:
    issued = int(time.time() if now is None else now)
    header = b64url(json.dumps(jwt_header(key_id), separators=(",", ":")).encode("ascii"))
    payload = b64url(
        json.dumps(jwt_payload(issuer_id, issued, lifetime), separators=(",", ":")).encode(
            "ascii"
        )
    )
    signing_input = f"{header}.{payload}".encode("ascii")
    signature = b64url(sign_es256(signing_input, key_path))
    return f"{header}.{payload}.{signature}"


def decode_jwt_unverified(token: str) -> tuple[dict[str, Any], dict[str, Any]]:
    parts = token.split(".")
    if len(parts) != 3:
        raise ApplyError("JWT is not three base64url segments.")
    header = json.loads(b64url_decode(parts[0]))
    payload = json.loads(b64url_decode(parts[1]))
    return header, payload


def redact(text: str) -> str:
    redacted = re.sub(r"(?i)(bearer\s+)\S+", r"\1[redacted]", text)
    redacted = re.sub(
        r"-----BEGIN [^-]+-----.*?-----END [^-]+-----",
        "[redacted key]",
        redacted,
        flags=re.S,
    )
    redacted = re.sub(
        r"eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+",
        "[redacted jwt]",
        redacted,
    )
    return redacted


class _SameOriginRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        target = urllib.parse.urljoin(req.full_url, newurl)
        if any(ord(ch) < 0x20 or ord(ch) == 0x7F or ch == "\\" for ch in target):
            if fp is not None:
                fp.close()
            raise ApplyError("Refusing malformed redirect from App Store Connect.")
        source_origin = AppStoreConnect._origin(req.full_url)
        target_origin = AppStoreConnect._origin(target)
        if source_origin is None or target_origin != source_origin:
            if fp is not None:
                fp.close()
            raise ApplyError("Refusing cross-origin redirect from App Store Connect.")
        return super().redirect_request(req, fp, code, msg, headers, target)


def urllib_http(
    method: str, url: str, headers: Mapping[str, str], body: bytes | None
) -> HttpResponse:
    request = urllib.request.Request(url, data=body, method=method)
    for key, value in headers.items():
        request.add_header(key, value)
    opener = urllib.request.build_opener(_SameOriginRedirectHandler())
    try:
        with opener.open(request, timeout=60) as response:
            return HttpResponse(
                status=getattr(response, "status", 200),
                body=response.read(),
                headers={k.lower(): v for k, v in response.headers.items()},
            )
    except urllib.error.HTTPError as exc:
        return HttpResponse(
            status=exc.code,
            body=exc.read() if exc.fp is not None else b"",
            headers={k.lower(): v for k, v in exc.headers.items()} if exc.headers else {},
        )
    except urllib.error.URLError as exc:
        raise ApplyError(f"App Store Connect request failed: {exc.reason}") from exc


class TokenSource:
    def __init__(
        self,
        key_id: str,
        issuer_id: str,
        key_path: Path,
        clock: ClockFn,
    ) -> None:
        self.key_id = key_id
        self.issuer_id = issuer_id
        self.key_path = key_path
        self.clock = clock
        self._token = ""
        self._expires_at = 0.0

    def token(self) -> str:
        now = self.clock()
        if not self._token or now >= self._expires_at - 60:
            self._token = make_jwt(
                self.key_id, self.issuer_id, self.key_path, now=int(now)
            )
            self._expires_at = now + JWT_LIFETIME_SECONDS
        return self._token


class AppStoreConnect:
    def __init__(
        self,
        tokens: TokenSource,
        http: HttpFn,
        api_base: str = API_BASE,
    ) -> None:
        self.tokens = tokens
        self.http = http
        self.api_base = api_base.rstrip("/")

    def request(
        self,
        method: str,
        path: str,
        query: Mapping[str, str] | None = None,
        payload: Mapping[str, Any] | None = None,
    ) -> tuple[int, Any]:
        url = path if path.startswith("http") else f"{self.api_base}{path}"
        if query:
            url = f"{url}?{urllib.parse.urlencode(query)}"
        headers = {
            "Authorization": f"Bearer {self.tokens.token()}",
            "Accept": "application/json",
            "User-Agent": USER_AGENT,
        }
        body = None
        if payload is not None:
            body = json.dumps(payload).encode("utf-8")
            headers["Content-Type"] = "application/json"
        response = self.http(method, url, headers, body)
        parsed: Any = None
        if response.body:
            try:
                parsed = json.loads(response.body.decode("utf-8"))
            except (UnicodeDecodeError, json.JSONDecodeError):
                parsed = None
        return response.status, parsed

    @staticmethod
    def _origin(url: str) -> tuple[str, str, int | None] | None:
        parsed = urllib.parse.urlsplit(url)
        if parsed.username is not None or parsed.password is not None:
            return None
        scheme = parsed.scheme.lower()
        hostname = (parsed.hostname or "").lower()
        if scheme not in ("http", "https") or not hostname:
            return None
        try:
            port = parsed.port
        except ValueError:
            return None
        if port is None:
            port = 443 if scheme == "https" else 80
        return (scheme, hostname, port)

    def _validated_next_url(self, links: Any) -> str | None:
        if links is None:
            return None
        if not isinstance(links, dict):
            raise ApplyError("App Store Connect returned malformed pagination links.")
        nxt = links.get("next")
        if nxt is None or nxt == "":
            return None
        if not isinstance(nxt, str):
            raise ApplyError("App Store Connect returned a non-string pagination link.")
        if any(ord(ch) < 0x20 or ord(ch) == 0x7F or ch == "\\" for ch in nxt):
            raise ApplyError("App Store Connect returned a malformed pagination link.")
        base_origin = self._origin(self.api_base)
        if nxt.startswith("/"):
            if nxt.startswith("//"):
                raise ApplyError(
                    "Refusing cross-origin pagination link from App Store Connect."
                )
            candidate = f"{self.api_base}{nxt}"
            if base_origin is None or self._origin(candidate) != base_origin:
                raise ApplyError(
                    "Refusing cross-origin pagination link from App Store Connect."
                )
            return candidate
        next_origin = self._origin(nxt)
        if base_origin is None or next_origin != base_origin:
            raise ApplyError(
                "Refusing cross-origin pagination link from App Store Connect."
            )
        return nxt

    def get_pages(self, path: str, query: Mapping[str, str] | None = None) -> list[Any]:
        items: list[Any] = []
        first_url = path if path.startswith("http") else f"{self.api_base}{path}"
        if query:
            first_url = f"{first_url}?{urllib.parse.urlencode(query)}"
        seen: set[str] = {first_url}
        pages = 1
        status, payload = self.request("GET", path, query=query)
        while True:
            if status != 200 or not isinstance(payload, dict):
                raise ApplyError(
                    f"App Store Connect GET {path} returned HTTP {status}."
                )
            data = payload.get("data")
            if isinstance(data, list):
                items.extend(data)
            elif data is not None:
                items.append(data)
            nxt = self._validated_next_url(payload.get("links"))
            if not nxt:
                return items
            if nxt in seen:
                raise ApplyError("App Store Connect pagination loop detected.")
            pages += 1
            if pages > MAX_PAGES:
                raise ApplyError(
                    f"App Store Connect pagination exceeded {MAX_PAGES} pages."
                )
            seen.add(nxt)
            status, payload = self.request("GET", nxt)

    def find_app_id(self, bundle_id: str) -> str:
        apps = self.get_pages(
            "/v1/apps",
            {"filter[bundleId]": bundle_id, "fields[apps]": "bundleId", "limit": "50"},
        )
        matches = [
            app
            for app in apps
            if isinstance(app, dict)
            and isinstance(app.get("attributes"), dict)
            and app["attributes"].get("bundleId") == bundle_id
            and app.get("id")
        ]
        if not matches:
            # filter[bundleId] is exact; some responses omit attributes when
            # fields[apps] is honored, so accept a single filtered row.
            filtered = [app for app in apps if isinstance(app, dict) and app.get("id")]
            if len(filtered) == 1:
                attrs = filtered[0].get("attributes")
                if attrs is None or (isinstance(attrs, dict) and "bundleId" not in attrs):
                    return str(filtered[0]["id"])
            raise ApplyError(f"No App Store Connect app has bundle id {bundle_id}.")
        return str(matches[0]["id"])

    def find_build(
        self, app_id: str, version: str, build: str
    ) -> dict[str, Any] | None:
        builds = self.get_pages(
            "/v1/builds",
            {
                "filter[app]": app_id,
                "filter[version]": build,
                "filter[preReleaseVersion.version]": version,
                "fields[builds]": "version,processingState",
                "limit": "50",
            },
        )
        for item in builds:
            if not isinstance(item, dict):
                continue
            attributes = item.get("attributes")
            if not isinstance(attributes, dict):
                continue
            if str(attributes.get("version", "")) == str(build) and item.get("id"):
                return item
        return None

    def localizations(self, build_id: str) -> list[Any]:
        return self.get_pages(
            f"/v1/builds/{urllib.parse.quote(build_id, safe='')}/betaBuildLocalizations",
            {"fields[betaBuildLocalizations]": "locale,whatsNew", "limit": "50"},
        )

    def patch_localization(self, loc_id: str, whats_new: str) -> None:
        status, _ = self.request(
            "PATCH",
            f"/v1/betaBuildLocalizations/{urllib.parse.quote(loc_id, safe='')}",
            payload={
                "data": {
                    "type": "betaBuildLocalizations",
                    "id": loc_id,
                    "attributes": {"whatsNew": whats_new},
                }
            },
        )
        if status not in (200, 201):
            raise ApplyError(
                f"PATCH betaBuildLocalizations/{loc_id} returned HTTP {status}."
            )

    def create_localization(self, build_id: str, locale: str, whats_new: str) -> None:
        status, _ = self.request(
            "POST",
            "/v1/betaBuildLocalizations",
            payload={
                "data": {
                    "type": "betaBuildLocalizations",
                    "attributes": {"locale": locale, "whatsNew": whats_new},
                    "relationships": {
                        "build": {"data": {"type": "builds", "id": build_id}}
                    },
                }
            },
        )
        if status not in (200, 201):
            raise ApplyError(
                f"POST betaBuildLocalizations returned HTTP {status}."
            )


def locale_id(localizations: list[Any], locale: str) -> str | None:
    for item in localizations:
        if not isinstance(item, dict):
            continue
        attributes = item.get("attributes")
        if not isinstance(attributes, dict):
            continue
        if attributes.get("locale") == locale and item.get("id"):
            return str(item["id"])
    return None


def apply_notes(
    *,
    notes: str,
    bundle_id: str,
    version: str,
    build: str,
    key_id: str,
    issuer_id: str,
    key_path: Path,
    timeout: float = DEFAULT_TIMEOUT_SECONDS,
    interval: float = DEFAULT_INTERVAL_SECONDS,
    api_base: str = API_BASE,
    http: HttpFn | None = None,
    sleep: SleepFn | None = None,
    clock: ClockFn | None = None,
    log: Callable[[str], None] | None = None,
) -> int:
    """Set What to Test. Returns 0 on success or timeout, 1 on hard failure."""
    emit = log or (lambda message: print(message, file=sys.stderr))
    sleeper = sleep or time.sleep
    now = clock or time.time
    client = AppStoreConnect(
        TokenSource(key_id, issuer_id, key_path, now),
        http or urllib_http,
        api_base=api_base,
    )
    deadline = now() + timeout
    emit(
        f"Waiting up to {int(timeout)}s for App Store Connect to show "
        f"{bundle_id} {version} ({build})."
    )
    app_id = ""
    build_id = ""
    while True:
        try:
            if not app_id:
                app_id = client.find_app_id(bundle_id)
            found = client.find_build(app_id, version, build)
            if found is not None:
                attributes = found.get("attributes")
                state = (
                    str(attributes.get("processingState") or "")
                    if isinstance(attributes, dict)
                    else ""
                )
                if state in {"FAILED", "INVALID"}:
                    emit(
                        f"::warning::Build {version} ({build}) is {state} in App Store "
                        f"Connect. Paste What to Test from {CANONICAL_NOTES} after a "
                        "successful upload."
                    )
                    return 0
                build_id = str(found["id"])
                break
        except ApplyError as exc:
            emit(f"App Store Connect poll: {redact(str(exc))}")
        if now() >= deadline:
            emit(
                "::warning::The IPA uploaded, but App Store Connect has not listed "
                f"{bundle_id} {version} ({build}) yet. Paste What to Test from "
                f"{CANONICAL_NOTES} once the build appears. A slow processing queue "
                "does not undo the upload."
            )
            return 0
        sleeper(interval)

    try:
        existing = locale_id(client.localizations(build_id), LOCALE)
        if existing:
            client.patch_localization(existing, notes)
            emit(f"Updated TestFlight What to Test ({LOCALE}) on build {build_id}.")
        else:
            client.create_localization(build_id, LOCALE, notes)
            emit(f"Created TestFlight What to Test ({LOCALE}) on build {build_id}.")
    except ApplyError as exc:
        emit(
            f"::warning::The IPA uploaded, but What to Test could not be set "
            f"({redact(str(exc))}). Paste the notes from {CANONICAL_NOTES}."
        )
        return 0
    return 0


def cmd_validate(root: Path, check_changelog: bool) -> int:
    try:
        notes = validate_notes(root)
    except NotesError as exc:
        print(f"::error::{exc}", file=sys.stderr)
        return 1
    print(
        f"{notes.path.relative_to(root)} is valid "
        f"({len(notes.text)} characters, UTF-8, twin copies match)."
    )
    if check_changelog:
        changelog_path = root / CHANGELOG
        if not changelog_path.is_file():
            print(f"::error::{CHANGELOG} is missing.", file=sys.stderr)
            return 1
        warnings = changelog_warnings(
            notes.text, changelog_path.read_text(encoding="utf-8")
        )
        for warning in warnings:
            print(f"::warning::{warning}", file=sys.stderr)
    return 0


def cmd_apply(args: argparse.Namespace, root: Path) -> int:
    try:
        notes = validate_notes(root)
    except NotesError as exc:
        print(f"::error::{exc}", file=sys.stderr)
        return 1
    key_id = args.key_id or os.environ.get("ASC_KEY_ID", "")
    issuer_id = args.issuer_id or os.environ.get("ASC_ISSUER_ID", "")
    raw_key_path = args.key_path or os.environ.get("ASC_KEY_PATH", "")
    if not key_id or not issuer_id or not raw_key_path:
        print(
            "::error::apply requires --key-id, --issuer-id, and --key-path "
            "(or ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH).",
            file=sys.stderr,
        )
        return 1
    key_path = Path(raw_key_path)
    timeout = float(
        args.timeout
        if args.timeout is not None
        else os.environ.get("WHAT_TO_TEST_TIMEOUT", DEFAULT_TIMEOUT_SECONDS)
    )
    interval = float(
        args.interval
        if args.interval is not None
        else os.environ.get("WHAT_TO_TEST_INTERVAL", DEFAULT_INTERVAL_SECONDS)
    )
    try:
        return apply_notes(
            notes=notes.text,
            bundle_id=args.bundle_id,
            version=args.version,
            build=args.build,
            key_id=key_id,
            issuer_id=issuer_id,
            key_path=key_path,
            timeout=timeout,
            interval=interval,
            api_base=args.api_base,
        )
    except ApplyError as exc:
        print(
            f"::warning::The IPA uploaded, but What to Test could not be set "
            f"({redact(str(exc))}). Paste the notes from {CANONICAL_NOTES}.",
            file=sys.stderr,
        )
        return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=REPO_ROOT)
    sub = parser.add_subparsers(dest="command", required=True)

    validate = sub.add_parser("validate", help="Check WhatToTest.en-US.txt")
    validate.add_argument(
        "--changelog",
        action="store_true",
        help="Warn when the notes drift from CHANGELOG.md.",
    )

    apply_cmd = sub.add_parser("apply", help="Set What to Test on an uploaded build")
    apply_cmd.add_argument("--bundle-id", default=BUNDLE_ID)
    apply_cmd.add_argument("--version", required=True)
    apply_cmd.add_argument("--build", required=True)
    apply_cmd.add_argument("--key-id")
    apply_cmd.add_argument("--issuer-id")
    apply_cmd.add_argument("--key-path")
    apply_cmd.add_argument("--timeout", type=float)
    apply_cmd.add_argument("--interval", type=float)
    apply_cmd.add_argument("--api-base", default=API_BASE)
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    root = repo_root_from(args.root)
    if args.command == "validate":
        return cmd_validate(root, check_changelog=args.changelog)
    if args.command == "apply":
        return cmd_apply(args, root)
    parser.error(f"unknown command {args.command}")
    return 2


if __name__ == "__main__":
    sys.exit(main())
