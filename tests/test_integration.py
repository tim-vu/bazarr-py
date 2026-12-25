"""The generated client against a real Bazarr.

Run through scripts/with-bazarr.sh, which starts the Bazarr image pinned in
versions.env and exports BAZARR_URL and BAZARR_API_KEY:

    scripts/with-bazarr.sh pytest -m integration

Each test sets the state it asserts on (enabling languages replaces the whole
set; posting profiles replaces the whole list), so order does not matter.
"""

import json
import os
from typing import Any

import pytest

import bazarr
from bazarr import (
    HiPreference,
    LanguageProfile,
    LanguageProfileItem,
    PythonBoolean,
    SystemLanguagesApi,
    SystemLanguagesProfilesApi,
    SystemSettingsApi,
)

pytestmark = pytest.mark.integration


def profile_item(item_id: int, language: str, hi: HiPreference = HiPreference.FALSE) -> LanguageProfileItem:
    return LanguageProfileItem(
        id=item_id,
        language=language,
        hi=hi,
        forced=PythonBoolean.FALSE,
        audio_exclude=PythonBoolean.FALSE,
        audio_only_include=PythonBoolean.FALSE,
    )


def profiles_form(profiles: list[LanguageProfile]) -> str:
    return json.dumps([profile.to_dict() for profile in profiles])


def enabled_codes(api_client: bazarr.ApiClient) -> set[str]:
    return {language.code2 for language in SystemLanguagesApi(api_client).get_languages() if language.enabled}


def test_languages_profile_and_defaults_round_trip(api_client: bazarr.ApiClient) -> None:
    settings_api = SystemSettingsApi(api_client)
    profiles_api = SystemLanguagesProfilesApi(api_client)
    created = LanguageProfile(
        profileId=1,
        name="English and Dutch",
        cutoff=None,
        items=[profile_item(1, "en"), profile_item(2, "nl", hi=HiPreference.EXCLUDED)],
        mustContain=[],
        mustNotContain=[],
        originalFormat=0,
        tag=None,
    )

    settings_api.post_system_settings(
        languages_enabled=["en", "nl"],
        languages_profiles=profiles_form([created]),
        settings_general_serie_default_enabled=True,
        settings_general_serie_default_profile=1,
        settings_general_movie_default_enabled=True,
        settings_general_movie_default_profile=1,
    )

    assert enabled_codes(api_client) == {"en", "nl"}
    assert profiles_api.get_languages_profiles() == [created]
    general = settings_api.get_system_settings().general
    assert (general.serie_default_enabled, general.serie_default_profile) == (True, 1)
    assert (general.movie_default_enabled, general.movie_default_profile) == (True, 1)

    updated = created.model_copy(update={
        "name": "Dutch first",
        "cutoff": 1,
        "items": [profile_item(1, "nl"), profile_item(2, "en", hi=HiPreference.TRUE)],
        "must_contain": ["web"],
        "original_format": 1,
        "tag": "dutch",
    })
    settings_api.post_system_settings(languages_profiles=profiles_form([updated]))

    assert profiles_api.get_languages_profiles() == [updated]

    settings_api.post_system_settings(
        languages_profiles=profiles_form([]),
        settings_general_serie_default_enabled=False,
        settings_general_movie_default_enabled=False,
    )

    assert profiles_api.get_languages_profiles() == []
    general = settings_api.get_system_settings().general
    assert (general.serie_default_enabled, general.movie_default_enabled) == (False, False)


def test_languages_enabled_reaches_bazarr_as_repeated_keys(
    api_client: bazarr.ApiClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    pool_manager = api_client.rest_client.pool_manager
    sent_bodies: list[Any] = []
    urlopen = pool_manager.urlopen

    def recording_urlopen(method: str, url: str, *args: Any, **kwargs: Any) -> Any:
        if method == "POST":
            sent_bodies.append(kwargs.get("body"))
        return urlopen(method, url, *args, **kwargs)

    monkeypatch.setattr(pool_manager, "urlopen", recording_urlopen)

    SystemSettingsApi(api_client).post_system_settings(languages_enabled=["de", "fr"])

    assert sent_bodies == ["languages-enabled=de&languages-enabled=fr"]
    # request.form.getlist saw both values: a comma-joined "de,fr" matches no
    # language and would leave none enabled.
    assert enabled_codes(api_client) == {"de", "fr"}


@pytest.mark.parametrize("call", ["get_languages", "post_system_settings"])
def test_wrong_api_key_returns_401(bazarr_host: str, call: str) -> None:
    configuration = bazarr.Configuration(host=bazarr_host, api_key={"apikey": "not-" + os.environ["BAZARR_API_KEY"]})

    with bazarr.ApiClient(configuration) as client, pytest.raises(bazarr.UnauthorizedException) as raised:
        if call == "get_languages":
            SystemLanguagesApi(client).get_languages()
        else:
            SystemSettingsApi(client).post_system_settings(languages_enabled=["en"])

    assert raised.value.status == 401
