"""The releases folder the website reads, and the Sparkle appcast inside it.

Folder contract, per app (<releases>/<slug>/):
  appcast.xml                     Sparkle feed, newest build first, EdDSA-signed enclosures
  <version>/<Name>-<version>.zip  the signed app (written by release.py)
  <version>/release.json          {"app","version","build","date","summary","ships":[...],"fixes":[...]}
  <version>/notes.html            release notes shown in Sparkle's update window
  <version>/signature.txt         sign_update output: sparkle:edSignature="…" length="…"
"""
import datetime
import email.utils
import html
import json
import os
import re


def parse_signature(text):
    ed = re.search(r'sparkle:edSignature="([^"]+)"', text)
    length = re.search(r'length="(\d+)"', text)
    if not (ed and length):
        raise ValueError(f"not a sign_update signature: {text!r}")
    return ed.group(1), int(length.group(1))


def notes_html(rel):
    ships = "".join(f'<li>{html.escape(s["title"])} <span class="from">from Request #{int(s["thread"])}</span></li>'
                    for s in rel.get("ships", []))
    fixes = "".join(f"<li>{html.escape(f)}</li>" for f in rel.get("fixes", []))
    return ("<!doctype html><meta charset=utf-8><style>body{font:13px -apple-system,sans-serif;margin:12px;color:#1d1d1f}"
            "@media (prefers-color-scheme:dark){body{color:#ebebf0}}.from{color:#8e8e93}h3{margin:12px 0 4px}</style>"
            f"<p>{html.escape(rel.get('summary', ''))}</p>"
            + (f"<h3>New</h3><ul>{ships}</ul>" if ships else "")
            + (f"<h3>Fixed</h3><ul>{fixes}</ul>" if fixes else ""))


def write_release(out, rel, signature):
    parse_signature(signature)
    d = os.path.join(out, rel["version"])
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "release.json"), "w") as fh:
        json.dump(rel, fh, indent=1)
        fh.write("\n")
    with open(os.path.join(d, "signature.txt"), "w") as fh:
        fh.write(signature.strip() + "\n")
    with open(os.path.join(d, "notes.html"), "w") as fh:
        fh.write(notes_html(rel))


def published(out):
    """Every release in the folder that has both release.json and a signature, newest build first."""
    found = []
    if not os.path.isdir(out):
        return found
    for v in os.listdir(out):
        rp, sp = os.path.join(out, v, "release.json"), os.path.join(out, v, "signature.txt")
        if os.path.isfile(rp) and os.path.isfile(sp):
            with open(rp) as fh:
                rel = json.load(fh)
            with open(sp) as fh:
                rel["_signature"] = parse_signature(fh.read())
            found.append(rel)
    return sorted(found, key=lambda r: -int(r["build"]))


def regenerate(out, site, slug, name, minimum_system):
    site = site.rstrip("/")
    items = []
    for rel in published(out):
        ed, length = rel["_signature"]
        date = datetime.datetime.strptime(rel["date"], "%Y-%m-%d").replace(hour=12, tzinfo=datetime.timezone.utc)
        items.append(f"""    <item>
      <title>Version {html.escape(rel["version"])}</title>
      <pubDate>{email.utils.format_datetime(date)}</pubDate>
      <sparkle:version>{int(rel["build"])}</sparkle:version>
      <sparkle:shortVersionString>{html.escape(rel["version"])}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{html.escape(minimum_system)}</sparkle:minimumSystemVersion>
      <description><![CDATA[{notes_html(rel)}]]></description>
      <link>{site}/apps/{slug}</link>
      <enclosure url="{site}/download/{slug}/{html.escape(rel["version"])}" sparkle:edSignature="{html.escape(ed)}" length="{length}" type="application/octet-stream"/>
    </item>""")
    feed = ('<?xml version="1.0" encoding="utf-8"?>\n'
            '<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">\n'
            f"  <channel>\n    <title>{html.escape(name)}</title>\n"
            f"    <link>{site}/apps/{slug}/appcast.xml</link>\n    <language>en</language>\n"
            + "\n".join(items) + "\n  </channel>\n</rss>\n")
    with open(os.path.join(out, "appcast.xml"), "w") as fh:
        fh.write(feed)
    return len(items)
