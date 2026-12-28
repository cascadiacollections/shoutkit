#!/usr/bin/env python3
"""Unit tests for TestFlight What to Test validation and App Store Connect apply.

No network calls. HTTP is a fake that records method, URL, and JSON body.
JWT signing uses a throwaway P-256 key created with openssl.
"""

from __future__ import annotations

import http.server
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.parse
from pathlib import Path
from typing import Any
from unittest.mock import Mock

SCRIPT = Path(__file__).resolve().parent / "testflight-what-to-test.py"
REPO_ROOT = Path(__file__).resolve().parents[2]


def load_module():
    spec = importlib.util.spec_from_file_location("testflight_what_to_test", SCRIPT)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"could not load {SCRIPT}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


mod = load_module()


def write_notes(root: Path, text: str, *, twin: str | None = None) -> None:
    canonical = root / mod.CANONICAL_NOTES
    project = root / mod.PROJECT_NOTES
    canonical.parent.mkdir(parents=True, exist_ok=True)
    project.parent.mkdir(parents=True, exist_ok=True)
    canonical.write_text(text, encoding="utf-8")
    project.write_text(text if twin is None else twin, encoding="utf-8")


def generate_p256_key(directory: Path) -> Path:
    key_path = directory / "AuthKey_TESTKEY01.p8"
    subprocess.run(
        [
            "openssl",
            "genpkey",
            "-algorithm",
            "EC",
            "-pkeyopt",
            "ec_paramgen_curve:P-256",
            "-out",
            str(key_path),
        ],
        check=True,
        capture_output=True,
    )
    return key_path


class FakeClock:
    def __init__(self, start: float = 1_700_000_000.0) -> None:
        self.now = start
        self.sleeps: list[float] = []

    def time(self) -> float:
        return self.now

    def sleep(self, seconds: float) -> None:
        self.sleeps.append(seconds)
        self.now += seconds


class FakeHttp:
    def __init__(self) -> None:
        self.calls: list[dict[str, Any]] = []
        self.handlers: list[Any] = []

    def add(self, handler) -> None:
        self.handlers.append(handler)

    def __call__(self, method, url, headers, body):
        parsed_body = json.loads(body.decode("utf-8")) if body else None
        self.calls.append(
            {
                "method": method,
                "url": url,
                "headers": dict(headers),
                "body": parsed_body,
            }
        )
        for handler in self.handlers:
            response = handler(method, url, headers, parsed_body, self)
            if response is not None:
                return response
        raise AssertionError(f"unexpected request {method} {url}")


def json_response(status: int, payload: Any) -> mod.HttpResponse:
    return mod.HttpResponse(
        status=status,
        body=json.dumps(payload).encode("utf-8"),
        headers={"content-type": "application/json"},
    )


class NotesValidationTests(unittest.TestCase):
    def test_repo_notes_are_valid(self) -> None:
        notes = mod.validate_notes(REPO_ROOT)
        self.assertTrue(notes.text)
        self.assertLessEqual(len(notes.text), mod.MAX_CHARS)
        self.assertIn("ShoutKit", notes.text)
        self.assertIn("0.5.1", notes.text)

    def test_missing_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            with self.assertRaises(mod.NotesError) as raised:
                mod.validate_notes(root)
            self.assertIn("missing", str(raised.exception))

    def test_empty_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_notes(root, "   \n")
            with self.assertRaises(mod.NotesError) as raised:
                mod.validate_notes(root)
            self.assertIn("empty", str(raised.exception))

    def test_over_4000_characters(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_notes(root, "a" * 4001)
            with self.assertRaises(mod.NotesError) as raised:
                mod.validate_notes(root)
            self.assertIn("4000", str(raised.exception))

    def test_exactly_4000_characters_is_allowed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_notes(root, "b" * 4000)
            notes = mod.validate_notes(root)
            self.assertEqual(len(notes.text), 4000)

    def test_invalid_utf8(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_notes(root, "ok")
            (root / mod.CANONICAL_NOTES).write_bytes(b"\xff\xfe not utf-8")
            (root / mod.PROJECT_NOTES).write_bytes(b"\xff\xfe not utf-8")
            with self.assertRaises(mod.NotesError) as raised:
                mod.validate_notes(root)
            self.assertIn("UTF-8", str(raised.exception))

    def test_twins_must_match(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_notes(root, "canonical notes", twin="different notes")
            with self.assertRaises(mod.NotesError) as raised:
                mod.validate_notes(root)
            self.assertIn("drifted", str(raised.exception))

    def test_cli_validate_reports_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            result = subprocess.run(
                [sys.executable, str(SCRIPT), "--root", tmp, "validate"],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(result.returncode, 1)
            self.assertIn("missing", result.stderr)

    def test_changelog_warns_when_notes_ignore_unreleased(self) -> None:
        changelog = (
            "# Changelog\n\n## [Unreleased]\n\n### Added\n"
            "- **Shake to Report.** details\n\n## [0.4.0]\n"
        )
        warnings = mod.changelog_warnings("nothing relevant here", changelog)
        self.assertTrue(any("CHANGELOG.md" in item for item in warnings))
        matched = mod.changelog_warnings(
            "ShoutKit 0.5.1\nShake to Report is new.", changelog
        )
        self.assertFalse(any("CHANGELOG.md" in item for item in matched))


class JwtTests(unittest.TestCase):
    def test_jwt_header_payload_and_signature(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            key_path = generate_p256_key(Path(tmp))
            token = mod.make_jwt(
                "TESTKEY01A",
                "00000000-0000-0000-0000-000000000000",
                key_path,
                now=1_700_000_000,
            )
            header, payload = mod.decode_jwt_unverified(token)
            self.assertEqual(header["alg"], "ES256")
            self.assertEqual(header["kid"], "TESTKEY01A")
            self.assertEqual(header["typ"], "JWT")
            self.assertEqual(payload["iss"], "00000000-0000-0000-0000-000000000000")
            self.assertEqual(payload["aud"], "appstoreconnect-v1")
            self.assertEqual(payload["iat"], 1_700_000_000)
            self.assertEqual(payload["exp"] - payload["iat"], mod.JWT_LIFETIME_SECONDS)
            self.assertLessEqual(payload["exp"] - payload["iat"], 20 * 60)

            signing_input, signature_b64 = token.rsplit(".", 1)
            jose = mod.b64url_decode(signature_b64)
            self.assertEqual(len(jose), 64)
            der = jose_to_der(jose)
            pub_path = Path(tmp) / "public.pem"
            subprocess.run(
                ["openssl", "pkey", "-in", str(key_path), "-pubout", "-out", str(pub_path)],
                check=True,
                capture_output=True,
            )
            with tempfile.NamedTemporaryFile() as data_file, tempfile.NamedTemporaryFile() as sig_file:
                data_file.write(signing_input.encode("ascii"))
                data_file.flush()
                sig_file.write(der)
                sig_file.flush()
                verified = subprocess.run(
                    [
                        "openssl",
                        "dgst",
                        "-sha256",
                        "-verify",
                        str(pub_path),
                        "-signature",
                        sig_file.name,
                        data_file.name,
                    ],
                    capture_output=True,
                    text=True,
                    check=False,
                )
            self.assertEqual(verified.returncode, 0, verified.stderr)

    def test_redact_hides_jwt_and_pem(self) -> None:
        sample = (
            "Authorization: Bearer eyJhbGciOiJFUzI1NiJ9.abc.def "
            "-----BEGIN PRIVATE KEY-----\nSECRET\n-----END PRIVATE KEY-----"
        )
        hidden = mod.redact(sample)
        self.assertNotIn("SECRET", hidden)
        self.assertNotIn("eyJhbGciOiJFUzI1NiJ9", hidden)
        self.assertIn("[redacted", hidden)

    def test_der_ecdsa_to_jose_rejects_truncated_and_empty_integers(self) -> None:
        # Truncated immediately after the second INTEGER tag (0x02) with no length byte.
        with self.assertRaises(mod.ApplyError):
            mod.der_ecdsa_to_jose(b"\x30\x06\x02\x03\x01\x02\x03\x02")
        # Zero-length INTEGER.
        with self.assertRaises(mod.ApplyError):
            mod.der_ecdsa_to_jose(b"\x30\x06\x02\x00\x02\x01\x01\x00")
        # Long-form length byte on a P-256 INTEGER.
        with self.assertRaises(mod.ApplyError):
            mod.der_ecdsa_to_jose(b"\x30\x07\x02\x81\x01\x01\x02\x01\x01")
        # Trailing garbage after a valid R||S sequence.
        with self.assertRaises(mod.ApplyError):
            mod.der_ecdsa_to_jose(b"\x30\x06\x02\x01\x01\x02\x01\x02\x00")
        # Indefinite-length SEQUENCE.
        with self.assertRaises(mod.ApplyError):
            mod.der_ecdsa_to_jose(b"\x30\x80\x02\x01\x01\x02\x01\x02\x00\x00")
        # Non-canonical long-form SEQUENCE length for a short body.
        with self.assertRaises(mod.ApplyError):
            mod.der_ecdsa_to_jose(b"\x30\x81\x06\x02\x01\x01\x02\x01\x02")
        # SEQUENCE length shorter or longer than the remaining bytes.
        with self.assertRaises(mod.ApplyError):
            mod.der_ecdsa_to_jose(b"\x30\x04\x02\x01\x01\x02\x01\x02")
        with self.assertRaises(mod.ApplyError):
            mod.der_ecdsa_to_jose(b"\x30\x20\x02\x01\x01\x02\x01\x02")
        # Negative integer (high bit set without leading 0x00) and non-minimal leading zero.
        with self.assertRaises(mod.ApplyError):
            mod.der_ecdsa_to_jose(b"\x30\x06\x02\x01\x80\x02\x01\x02")
        with self.assertRaises(mod.ApplyError):
            mod.der_ecdsa_to_jose(b"\x30\x07\x02\x02\x00\x01\x02\x01\x02")


def jose_to_der(jose: bytes) -> bytes:
    def encode_int(value: bytes) -> bytes:
        stripped = value.lstrip(b"\x00") or b"\x00"
        if stripped[0] & 0x80:
            stripped = b"\x00" + stripped
        return b"\x02" + bytes([len(stripped)]) + stripped

    body = encode_int(jose[:32]) + encode_int(jose[32:])
    return b"\x30" + bytes([len(body)]) + body


class AppLookupTests(unittest.TestCase):
    def test_single_app_with_different_bundle_id_is_rejected(self) -> None:
        client = mod.AppStoreConnect(Mock(), FakeHttp())
        client.get_pages = Mock(return_value=[
            {"id": "123", "attributes": {"bundleId": "com.example.other"}}
        ])
        with self.assertRaises(mod.ApplyError):
            client.find_app_id("com.example.expected")

    def test_malformed_non_dict_attributes_do_not_crash(self) -> None:
        client = mod.AppStoreConnect(Mock(), FakeHttp())
        client.get_pages = Mock(return_value=[{"id": "123", "attributes": "bad"}])
        with self.assertRaises(mod.ApplyError):
            client.find_app_id("com.example.expected")

        client.get_pages = Mock(return_value=[{"id": "build-1", "attributes": ["bad"]}])
        self.assertIsNone(client.find_build("app-1", "0.5.1", "32"))

        self.assertIsNone(
            mod.locale_id([{"id": "loc-1", "attributes": "bad"}], "en-US")
        )


class ApplyNotesTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.key_path = generate_p256_key(Path(self.tmp.name))
        self.clock = FakeClock()
        self.logs: list[str] = []

    def apply(self, http: FakeHttp, **kwargs: Any) -> int:
        defaults = dict(
            notes="Please test Shake to Report.",
            bundle_id=mod.BUNDLE_ID,
            version="0.5.1",
            build="32",
            key_id="TESTKEY01A",
            issuer_id="00000000-0000-0000-0000-000000000000",
            key_path=self.key_path,
            timeout=45,
            interval=15,
            api_base="https://api.appstoreconnect.apple.com",
            http=http,
            sleep=self.clock.sleep,
            clock=self.clock.time,
            log=self.logs.append,
        )
        defaults.update(kwargs)
        return mod.apply_notes(**defaults)

    def test_creates_localization_when_missing(self) -> None:
        http = FakeHttp()
        polls = {"builds": 0}

        def handler(method, url, headers, body, fake):
            self.assertTrue(headers["Authorization"].startswith("Bearer "))
            path = urllib.parse.urlparse(url)
            query = urllib.parse.parse_qs(path.query)
            if method == "GET" and path.path == "/v1/apps":
                self.assertEqual(query.get("filter[bundleId]"), [mod.BUNDLE_ID])
                return json_response(
                    200,
                    {
                        "data": [
                            {
                                "type": "apps",
                                "id": "app-1",
                                "attributes": {"bundleId": mod.BUNDLE_ID},
                            }
                        ]
                    },
                )
            if method == "GET" and path.path == "/v1/builds":
                self.assertEqual(query.get("filter[app]"), ["app-1"])
                self.assertEqual(query.get("filter[version]"), ["32"])
                self.assertEqual(query.get("filter[preReleaseVersion.version]"), ["0.5.1"])
                polls["builds"] += 1
                if polls["builds"] < 3:
                    return json_response(200, {"data": [], "links": {}})
                return json_response(
                    200,
                    {
                        "data": [
                            {
                                "type": "builds",
                                "id": "build-9",
                                "attributes": {
                                    "version": "32",
                                    "processingState": "PROCESSING",
                                },
                            }
                        ]
                    },
                )
            if method == "GET" and path.path == "/v1/builds/build-9/betaBuildLocalizations":
                return json_response(200, {"data": []})
            if method == "POST" and path.path == "/v1/betaBuildLocalizations":
                self.assertEqual(body["data"]["type"], "betaBuildLocalizations")
                self.assertEqual(body["data"]["attributes"]["locale"], "en-US")
                self.assertEqual(
                    body["data"]["attributes"]["whatsNew"],
                    "Please test Shake to Report.",
                )
                self.assertEqual(
                    body["data"]["relationships"]["build"]["data"]["id"], "build-9"
                )
                return json_response(201, {"data": {"id": "loc-1"}})
            return None

        http.add(handler)
        code = self.apply(http)
        self.assertEqual(code, 0)
        self.assertEqual(polls["builds"], 3)
        self.assertEqual(self.clock.sleeps, [15, 15])
        methods = [call["method"] for call in http.calls]
        self.assertIn("POST", methods)
        self.assertNotIn("PATCH", methods)
        joined = "\n".join(self.logs)
        self.assertIn("Created TestFlight What to Test", joined)
        self.assertNotIn("BEGIN PRIVATE KEY", joined)
        for call in http.calls:
            token = call["headers"]["Authorization"].split(" ", 1)[1]
            self.assertNotIn(token, joined)

    def test_patches_existing_en_us_localization(self) -> None:
        http = FakeHttp()

        def handler(method, url, headers, body, fake):
            path = urllib.parse.urlparse(url)
            if method == "GET" and path.path == "/v1/apps":
                return json_response(
                    200,
                    {
                        "data": [
                            {
                                "id": "app-1",
                                "attributes": {"bundleId": mod.BUNDLE_ID},
                            }
                        ]
                    },
                )
            if method == "GET" and path.path == "/v1/builds":
                return json_response(
                    200,
                    {
                        "data": [
                            {
                                "id": "build-9",
                                "attributes": {"version": "32"},
                            }
                        ]
                    },
                )
            if method == "GET" and path.path.endswith("/betaBuildLocalizations"):
                return json_response(
                    200,
                    {
                        "data": [
                            {
                                "id": "loc-fr",
                                "attributes": {"locale": "fr-FR", "whatsNew": "autre"},
                            },
                            {
                                "id": "loc-en",
                                "attributes": {"locale": "en-US", "whatsNew": "old"},
                            },
                        ]
                    },
                )
            if method == "PATCH" and path.path == "/v1/betaBuildLocalizations/loc-en":
                self.assertEqual(body["data"]["id"], "loc-en")
                self.assertEqual(
                    body["data"]["attributes"]["whatsNew"],
                    "Please test Shake to Report.",
                )
                return json_response(200, {"data": {"id": "loc-en"}})
            return None

        http.add(handler)
        code = self.apply(http)
        self.assertEqual(code, 0)
        methods = [call["method"] for call in http.calls]
        self.assertIn("PATCH", methods)
        self.assertNotIn("POST", methods)
        self.assertIn("Updated TestFlight What to Test", "\n".join(self.logs))

    def test_follows_builds_pagination(self) -> None:
        http = FakeHttp()

        def handler(method, url, headers, body, fake):
            path = urllib.parse.urlparse(url)
            query = urllib.parse.parse_qs(path.query)
            if method == "GET" and path.path == "/v1/apps":
                return json_response(
                    200,
                    {"data": [{"id": "app-1", "attributes": {"bundleId": mod.BUNDLE_ID}}]},
                )
            if method == "GET" and path.path == "/v1/builds" and "cursor" not in query:
                return json_response(
                    200,
                    {
                        "data": [
                            {
                                "id": "other",
                                "attributes": {"version": "31"},
                            }
                        ],
                        "links": {
                            "next": "https://api.appstoreconnect.apple.com/v1/builds?cursor=page2"
                        },
                    },
                )
            if method == "GET" and path.path == "/v1/builds" and query.get("cursor") == ["page2"]:
                return json_response(
                    200,
                    {
                        "data": [
                            {
                                "id": "build-9",
                                "attributes": {"version": "32"},
                            }
                        ]
                    },
                )
            if method == "GET" and path.path.endswith("/betaBuildLocalizations"):
                return json_response(200, {"data": []})
            if method == "POST":
                return json_response(201, {"data": {"id": "loc-1"}})
            return None

        http.add(handler)
        code = self.apply(http)
        self.assertEqual(code, 0)
        urls = [call["url"] for call in http.calls]
        self.assertTrue(any("cursor=page2" in url for url in urls))

    def test_timeout_is_non_fatal_warning(self) -> None:
        http = FakeHttp()

        def handler(method, url, headers, body, fake):
            path = urllib.parse.urlparse(url)
            if method == "GET" and path.path == "/v1/apps":
                return json_response(
                    200,
                    {"data": [{"id": "app-1", "attributes": {"bundleId": mod.BUNDLE_ID}}]},
                )
            if method == "GET" and path.path == "/v1/builds":
                return json_response(200, {"data": []})
            return None

        http.add(handler)
        code = self.apply(http, timeout=30, interval=15)
        self.assertEqual(code, 0)
        joined = "\n".join(self.logs)
        self.assertIn("::warning::", joined)
        self.assertIn("Paste What to Test", joined)
        self.assertIn(str(mod.CANONICAL_NOTES), joined)
        self.assertGreaterEqual(len(self.clock.sleeps), 1)

    def test_apply_does_not_log_jwt(self) -> None:
        http = FakeHttp()

        def handler(method, url, headers, body, fake):
            path = urllib.parse.urlparse(url)
            if path.path == "/v1/apps":
                return json_response(500, {"errors": [{"detail": "nope"}]})
            return json_response(200, {"data": []})

        http.add(handler)
        self.apply(http, timeout=0, interval=1)
        joined = "\n".join(self.logs)
        self.assertNotRegex(joined, r"eyJ[A-Za-z0-9_-]+\.")
        self.assertNotIn(self.key_path.read_text(encoding="utf-8").splitlines()[1], joined)

    def test_rejects_cross_origin_pagination_without_leaking_jwt(self) -> None:
        bad_links = [
            "https://evil.example/v1/builds?cursor=2",
            "http://api.appstoreconnect.apple.com/v1/builds?cursor=2",
            "https://api.appstoreconnect.apple.com:8443/v1/builds?cursor=2",
            "https://user:pass@api.appstoreconnect.apple.com/v1/builds?cursor=2",
            "//evil.example/v1/builds?cursor=2",
            "file:///etc/passwd",
        ]
        for bad_next in bad_links:
            with self.subTest(bad_next=bad_next):
                http = FakeHttp()

                def handler(method, url, headers, body, fake, nxt=bad_next):
                    if len(fake.calls) == 1:
                        return json_response(200, {"data": [], "links": {"next": nxt}})
                    return json_response(200, {"data": []})

                http.add(handler)
                client = mod.AppStoreConnect(
                    mod.TokenSource(
                        "TESTKEY01A",
                        "00000000-0000-0000-0000-000000000000",
                        self.key_path,
                        self.clock.time,
                    ),
                    http,
                )
                with self.assertRaises(mod.ApplyError):
                    client.get_pages("/v1/builds")
                self.assertEqual(
                    len(http.calls),
                    1,
                    f"must not send Authorization header to untrusted next URL: {bad_next}",
                )

    def test_rejects_cyclic_pagination_links(self) -> None:
        http = FakeHttp()
        loop_url = "https://api.appstoreconnect.apple.com/v1/builds?cursor=loop"

        def handler(method, url, headers, body, fake):
            if len(fake.calls) > 4:
                raise AssertionError("pagination looped past cycle boundary")
            return json_response(200, {"data": [], "links": {"next": loop_url}})

        http.add(handler)
        client = mod.AppStoreConnect(
            mod.TokenSource(
                "TESTKEY01A",
                "00000000-0000-0000-0000-000000000000",
                self.key_path,
                self.clock.time,
            ),
            http,
        )
        with self.assertRaises(mod.ApplyError):
            client.get_pages("/v1/builds")
        self.assertEqual(len(http.calls), 2)

    def test_malformed_pagination_links_raise_apply_error_and_stay_non_fatal(self) -> None:
        for links in (["not-a-dict"], "not-a-dict", {"next": 123}, {"next": {"href": "/v1/builds"}}):
            with self.subTest(links=links):
                http = FakeHttp()

                def handler(method, url, headers, body, fake, bad_links=links):
                    return json_response(200, {"data": [], "links": bad_links})

                http.add(handler)
                code = self.apply(http, timeout=0, interval=1)
                self.assertEqual(code, 0)
                self.assertEqual(len(http.calls), 1)

    def test_rejects_backslash_and_control_char_relative_pagination_links(self) -> None:
        bad_links = [
            r"/\evil.example/v1/builds?cursor=2",
            "/\t/evil.example/v1/builds?cursor=2",
            "/v1/builds\r\nX-Injected: 1",
        ]
        for bad_next in bad_links:
            with self.subTest(bad_next=bad_next):
                http = FakeHttp()

                def handler(method, url, headers, body, fake, nxt=bad_next):
                    if len(fake.calls) == 1:
                        return json_response(200, {"data": [], "links": {"next": nxt}})
                    return json_response(200, {"data": []})

                http.add(handler)
                client = mod.AppStoreConnect(
                    mod.TokenSource(
                        "TESTKEY01A",
                        "00000000-0000-0000-0000-000000000000",
                        self.key_path,
                        self.clock.time,
                    ),
                    http,
                )
                with self.assertRaises(mod.ApplyError):
                    client.get_pages("/v1/builds")
                self.assertEqual(len(http.calls), 1)

    def test_percent_encodes_slashes_in_build_and_localization_ids(self) -> None:
        http = FakeHttp()

        def handler(method, url, headers, body, fake):
            return json_response(200, {"data": []})

        http.add(handler)
        client = mod.AppStoreConnect(
            mod.TokenSource(
                "TESTKEY01A",
                "00000000-0000-0000-0000-000000000000",
                self.key_path,
                self.clock.time,
            ),
            http,
        )
        client.localizations("build/with/slash")
        client.patch_localization("loc/with/slash", "notes")
        self.assertEqual(
            urllib.parse.urlparse(http.calls[0]["url"]).path,
            "/v1/builds/build%2Fwith%2Fslash/betaBuildLocalizations",
        )
        self.assertEqual(
            urllib.parse.urlparse(http.calls[1]["url"]).path,
            "/v1/betaBuildLocalizations/loc%2Fwith%2Fslash",
        )


class RedirectProtectionTests(unittest.TestCase):
    def _serve(self, handler_cls):
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler_cls)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return server

    def test_urllib_http_refuses_cross_origin_redirect_without_leaking_auth(self) -> None:
        other_hits: list[str] = []

        class OtherHandler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                other_hits.append(self.headers.get("Authorization", ""))
                self.send_response(200)
                self.end_headers()
                self.wfile.write(b"{}")

            def log_message(self, format, *args):
                pass

        other = self._serve(OtherHandler)
        target = f"http://127.0.0.1:{other.server_address[1]}/steal"

        class OriginHandler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path == "/cross":
                    self.send_response(302)
                    self.send_header("Location", target)
                    self.end_headers()
                    return
                if self.path == "/same":
                    self.send_response(302)
                    self.send_header("Location", "/final")
                    self.end_headers()
                    return
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(b'{"ok":true}')

            def log_message(self, format, *args):
                pass

        origin = self._serve(OriginHandler)
        base = f"http://127.0.0.1:{origin.server_address[1]}"

        with self.assertRaises(mod.ApplyError):
            mod.urllib_http(
                "GET",
                f"{base}/cross",
                {"Authorization": "Bearer secret-jwt"},
                None,
            )
        self.assertEqual(other_hits, [])

        same = mod.urllib_http(
            "GET",
            f"{base}/same",
            {"Authorization": "Bearer secret-jwt"},
            None,
        )
        self.assertEqual(same.status, 200)
        self.assertEqual(json.loads(same.body), {"ok": True})


class CliAndArchiveHookTests(unittest.TestCase):
    def test_validate_cli_on_repo(self) -> None:
        result = subprocess.run(
            [sys.executable, str(SCRIPT), "validate", "--changelog"],
            capture_output=True,
            text=True,
            check=False,
            cwd=REPO_ROOT,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("valid", result.stdout)

    def test_cli_apply_requires_key_path(self) -> None:
        env = {k: v for k, v in os.environ.items() if not k.startswith("ASC_")}
        result = subprocess.run(
            [
                sys.executable,
                str(SCRIPT),
                "apply",
                "--version",
                "0.5.1",
                "--build",
                "32",
                "--key-id",
                "TESTKEY01A",
                "--issuer-id",
                "00000000-0000-0000-0000-000000000000",
                "--timeout",
                "0",
                "--interval",
                "0",
            ],
            capture_output=True,
            text=True,
            check=False,
            cwd=REPO_ROOT,
            env=env,
        )
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("--key-path", result.stderr)

    def test_archive_script_calls_apply_after_upload(self) -> None:
        archive = (REPO_ROOT / ".github/scripts/testflight-archive.sh").read_text(
            encoding="utf-8"
        )
        self.assertIn("testflight-what-to-test.py", archive)
        upload_at = archive.find('upload_ipa "$ipa"')
        apply_at = archive.find('apply_what_to_test "$VERIFIED_VERSION"')
        self.assertGreater(upload_at, 0)
        self.assertGreater(apply_at, upload_at)

    def test_ci_runs_these_tests_on_linux(self) -> None:
        workflow = (REPO_ROOT / ".github/workflows/ci.yml").read_text(encoding="utf-8")
        self.assertIn("test_testflight_what_to_test.py", workflow)
        self.assertIn("testflight-what-to-test.py validate", workflow)


if __name__ == "__main__":
    os.chdir(REPO_ROOT)
    unittest.main()
