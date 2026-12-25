"""Shared fixtures. Hand-written; not touched by generate.sh."""

import os
from collections.abc import Iterator

import pytest

import bazarr


def pytest_configure(config: pytest.Config) -> None:
    config.addinivalue_line(
        "markers",
        "integration: needs a running Bazarr; run through scripts/with-bazarr.sh",
    )


def pytest_collection_modifyitems(config: pytest.Config, items: list[pytest.Item]) -> None:
    if os.environ.get("BAZARR_URL") and os.environ.get("BAZARR_API_KEY"):
        return

    skip = pytest.mark.skip(reason="BAZARR_URL/BAZARR_API_KEY not set (see scripts/with-bazarr.sh)")
    for item in items:
        if "integration" in item.keywords:
            item.add_marker(skip)


@pytest.fixture
def bazarr_host() -> str:
    return f"{os.environ['BAZARR_URL']}/api"


@pytest.fixture
def api_client(bazarr_host: str) -> Iterator[bazarr.ApiClient]:
    configuration = bazarr.Configuration(
        host=bazarr_host,
        api_key={"apikey": os.environ["BAZARR_API_KEY"]},
    )
    with bazarr.ApiClient(configuration) as client:
        yield client
