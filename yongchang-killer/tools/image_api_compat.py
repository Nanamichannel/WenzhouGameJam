"""User-authorized URL-response adapter around the unmodified imagegen CLI.

Usage: python tools/image_api_compat.py <normal image_gen.py arguments>
OPENAI_API_KEY and OPENAI_BASE_URL are read from the caller's environment.
"""

from __future__ import annotations

import base64
import importlib.util
import json
from pathlib import Path
from urllib.parse import urlparse

import httpx


CLI_PATH = Path.home() / ".codex/skills/.system/imagegen/scripts/image_gen.py"
RESPONSE_LOG = Path("tmp/imagegen/provider-response-summary.json")


def normalize_response(response):
    """Supply the base64 field consumed by the bundled CLI, preserving alpha."""
    summary = []
    for item in response.data or []:
        data = item.model_dump(exclude_none=True)
        summary.append({
            "fields": list(data),
            "has_base64": bool(item.b64_json),
            "has_url": bool(item.url),
        })
    RESPONSE_LOG.parent.mkdir(parents=True, exist_ok=True)
    RESPONSE_LOG.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    if not response.data:
        raise RuntimeError("Provider returned no images; see response summary")
    for item in response.data:
        if item.b64_json:
            continue
        url = item.url
        if not url:
            raise RuntimeError("Provider returned neither image bytes nor an image URL")
        if url.startswith("data:image/"):
            header, encoded = url.split(",", 1)
            if ";base64" not in header:
                raise RuntimeError("Provider returned a non-base64 data URL")
            item.b64_json = encoded
            continue
        if urlparse(url).scheme != "https":
            raise RuntimeError("Expected an HTTPS image URL from provider")
        # Image URLs receive no API credentials, including on redirects.
        download = httpx.get(url, timeout=120, follow_redirects=True)
        download.raise_for_status()
        raw = download.content
        if not raw.startswith((b"\x89PNG\r\n\x1a\n", b"\xff\xd8\xff", b"RIFF")):
            raise RuntimeError("Provider URL did not return a supported image")
        item.b64_json = base64.b64encode(raw).decode("ascii")
    print(f"Provider response normalized: {len(response.data)} image(s)")
    return response


class CompatibleImages:
    def __init__(self, images):
        self._images = images

    def generate(self, **kwargs):
        return normalize_response(self._images.generate(**kwargs, response_format="b64_json"))

    def edit(self, **kwargs):
        return normalize_response(self._images.edit(**kwargs, response_format="b64_json"))


class CompatibleClient:
    def __init__(self, client):
        self.images = CompatibleImages(client.images)


def main():
    spec = importlib.util.spec_from_file_location("bundled_imagegen", CLI_PATH)
    cli = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(cli)
    create_client = cli._create_client
    cli._create_client = lambda: CompatibleClient(create_client())
    return cli.main()


if __name__ == "__main__":
    raise SystemExit(main())
