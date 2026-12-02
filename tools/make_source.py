#!/usr/bin/env python3
"""Gera o apps.json (fonte do SideStore/AltStore) para uma versão do app.

Uso: make_source.py IPA VERSAO BUILD REPO TAG NOTAS.txt SAIDA.json
Ex.:  make_source.py caminho-plain.ipa 1.0.57 57 Daviif/caminho-financas v1.0.57 notas.txt apps.json
"""
import hashlib
import json
import os
import sys
from datetime import datetime, timezone

BUNDLE_ID = "br.app.caminho"
MIN_IOS = "15.0"


def main(argv):
    if len(argv) != 8:
        sys.exit(__doc__)
    ipa, version, build, repo, tag, notes_path, out = argv[1:]
    with open(ipa, "rb") as f:
        data = f.read()
    with open(notes_path, encoding="utf-8") as f:
        notes = f.read().strip()
    owner = repo.split("/")[0]
    base = f"https://github.com/{repo}"
    raw = f"https://raw.githubusercontent.com/{repo}/main"
    now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    url = f"{base}/releases/download/{tag}/{os.path.basename(ipa)}"
    size = len(data)
    sha = hashlib.sha256(data).hexdigest()
    desc = "Controle de gastos pessoal, com os dados só no seu aparelho."
    app = {
        "name": "Caminho",
        "bundleIdentifier": BUNDLE_ID,
        "developerName": owner,
        "subtitle": "Finanças pessoais",
        "localizedDescription": desc,
        "iconURL": f"{raw}/ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png",
        "tintColor": "F2B84B",
        # campos da versão mais nova, no formato antigo (apps que não leem "versions")
        "version": version,
        "versionDate": now,
        "versionDescription": notes,
        "downloadURL": url,
        "size": size,
        "versions": [
            {
                "version": version,
                "buildVersion": build,
                "date": now,
                "localizedDescription": notes,
                "downloadURL": url,
                "size": size,
                "sha256": sha,
                "minOSVersion": MIN_IOS,
            }
        ],
    }
    source = {
        "name": "Caminho Finanças",
        "identifier": f"{BUNDLE_ID}.source",
        "subtitle": "Atualizações do app Caminho",
        "description": desc,
        "iconURL": app["iconURL"],
        "tintColor": "F2B84B",
        "website": base,
        "apps": [app],
        "news": [],
    }
    with open(out, "w", encoding="utf-8") as f:
        json.dump(source, f, ensure_ascii=False, indent=2)
        f.write("\n")


if __name__ == "__main__":
    main(sys.argv)
