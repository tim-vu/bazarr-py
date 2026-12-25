"""The settings form must reach Bazarr in the shape request.form expects.

Runs without Bazarr: a local HTTP server records the bytes the generated
client sends.
"""

import threading
from collections.abc import Iterator
from http.server import BaseHTTPRequestHandler, HTTPServer
from typing import Any
from urllib.parse import parse_qsl

import pytest

import bazarr


class RecordingHandler(BaseHTTPRequestHandler):
    bodies: list[bytes] = []
    headers_seen: list[dict[str, str]] = []

    def do_POST(self) -> None:
        length = int(self.headers["Content-Length"])
        RecordingHandler.bodies.append(self.rfile.read(length))
        RecordingHandler.headers_seen.append(dict(self.headers))
        self.send_response(204)
        self.end_headers()

    def log_message(self, format: str, *args: object) -> None:
        pass


@pytest.fixture
def recording_server() -> Iterator[str]:
    RecordingHandler.bodies = []
    RecordingHandler.headers_seen = []
    server = HTTPServer(("127.0.0.1", 0), RecordingHandler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()

    yield f"http://127.0.0.1:{server.server_port}/api"

    server.shutdown()
    thread.join()
    server.server_close()


def post_settings(host: str, **form: Any) -> tuple[list[tuple[str, str]], dict[str, str]]:
    configuration = bazarr.Configuration(host=host, api_key={"apikey": "secret"})
    with bazarr.ApiClient(configuration) as client:
        bazarr.SystemSettingsApi(client).post_system_settings(**form)

    [body] = RecordingHandler.bodies
    [headers] = RecordingHandler.headers_seen
    return parse_qsl(body.decode(), keep_blank_values=True), headers


def test_languages_enabled_is_sent_as_repeated_keys(recording_server: str) -> None:
    fields, headers = post_settings(recording_server, languages_enabled=["en", "nl"])

    assert fields == [("languages-enabled", "en"), ("languages-enabled", "nl")]
    assert headers["Content-Type"] == "application/x-www-form-urlencoded"


def test_booleans_are_sent_lowercase(recording_server: str) -> None:
    # save_settings converts only "true"/"false"; "True" fails validation.
    fields, _ = post_settings(
        recording_server,
        settings_general_serie_default_enabled=True,
        settings_general_movie_default_enabled=False,
        settings_general_serie_default_profile=7,
    )

    assert fields == [
        ("settings-general-serie_default_enabled", "true"),
        ("settings-general-serie_default_profile", "7"),
        ("settings-general-movie_default_enabled", "false"),
    ]


def test_api_key_is_sent_in_header(recording_server: str) -> None:
    _, headers = post_settings(recording_server, languages_enabled=["en"])

    assert headers["X-API-KEY"] == "secret"


def test_profile_to_dict_keeps_null_cutoff_and_original_format() -> None:
    # Bazarr reads item['cutoff'] and item['originalFormat'] unconditionally.
    profile = bazarr.LanguageProfile(
        profileId=1,
        name="Default",
        cutoff=None,
        items=[],
        mustContain=[],
        mustNotContain=[],
        originalFormat=None,
    )

    assert profile.to_dict() == {
        "profileId": 1,
        "name": "Default",
        "cutoff": None,
        "items": [],
        "mustContain": [],
        "mustNotContain": [],
        "originalFormat": None,
    }
