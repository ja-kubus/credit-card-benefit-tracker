#!/usr/bin/env python3
"""
Doctor of Credit benefit-change monitor.

Watches WordPress RSS feeds (listed in watchlist.json) for NEW posts that look
like benefit changes, so you know when to go update catalog-overlay.json by
hand. It does NOT scrape or publish benefit data — it only flags posts to read.

Runs on stdlib only (no pip installs). On each run it:
  1. fetches each feed,
  2. keeps items matching the include keywords and not the exclude keywords,
  3. reports items whose GUID hasn't been seen before,
  4. records every seen GUID in seen.json so they aren't reported again.

First run (empty seen.json) just establishes a baseline and reports nothing.

Usage:
  python3 monitor/watch.py            # preview locally; writes a report if changes
The GitHub Actions workflow runs the same command and opens an issue when
monitor/_pending_issue.md is produced.
"""

import json
import sys
import time
import html
import pathlib
import datetime
import urllib.request
import urllib.error
import xml.etree.ElementTree as ET

HERE = pathlib.Path(__file__).resolve().parent
WATCHLIST = HERE / "watchlist.json"
SEEN = HERE / "seen.json"
PENDING = HERE / "_pending_issue.md"


def load_json(path, default):
    try:
        return json.loads(path.read_text())
    except FileNotFoundError:
        return default


def fetch(url, user_agent, timeout=30):
    req = urllib.request.Request(url, headers={"User-Agent": user_agent})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def parse_items(xml_bytes):
    """Return a list of {title, link, guid, date} from an RSS 2.0 feed."""
    items = []
    root = ET.fromstring(xml_bytes)
    for item in root.iter("item"):
        def text(tag):
            el = item.find(tag)
            return (el.text or "").strip() if el is not None else ""
        title = html.unescape(text("title"))
        link = text("link")
        guid = text("guid") or link or title
        desc = html.unescape(text("description"))
        date = text("pubDate")
        items.append({"title": title, "link": link, "guid": guid, "date": date, "desc": desc})
    return items


def matches(item, includes, excludes):
    hay = (item["title"] + " " + item["desc"]).lower()
    if any(x.lower() in hay for x in excludes):
        return False
    if not includes:
        return True
    return any(k.lower() in hay for k in includes)


def main():
    cfg = load_json(WATCHLIST, {})
    feeds = cfg.get("feeds", [])
    includes = cfg.get("include_keywords", [])
    excludes = cfg.get("exclude_keywords", [])
    delay = float(cfg.get("delay_seconds", 30))
    ua = cfg.get("user_agent", "benefit-tracker-watch/1.0")

    seen = load_json(SEEN, {})
    baseline = len(seen) == 0
    today = datetime.date.today().isoformat()

    new_hits = []   # matching items not seen before
    errors = []

    for i, feed in enumerate(feeds):
        if i > 0 and delay > 0:
            time.sleep(delay)   # be polite between requests
        try:
            items = parse_items(fetch(feed, ua))
        except (urllib.error.URLError, ET.ParseError, ValueError) as e:
            errors.append(f"{feed} → {e}")
            continue
        for it in items:
            guid = it["guid"]
            is_new = guid not in seen
            if is_new:
                seen[guid] = today
                if not baseline and matches(it, includes, excludes):
                    it["feed"] = feed
                    new_hits.append(it)

    SEEN.write_text(json.dumps(seen, indent=2, sort_keys=True) + "\n")

    if errors:
        sys.stderr.write("Feed errors:\n  " + "\n  ".join(errors) + "\n")

    if baseline:
        print(f"Baseline established: recorded {len(seen)} existing posts, reporting none.")
        PENDING.unlink(missing_ok=True)
        return

    if not new_hits:
        print("No new benefit-change posts found.")
        PENDING.unlink(missing_ok=True)
        return

    # Build the issue body.
    lines = [
        f"{len(new_hits)} new Doctor of Credit post(s) may indicate a benefit change. "
        "Review each; if a benefit changed, update `catalog-overlay.json` (and bump its `version`).",
        "",
    ]
    for it in new_hits:
        lines.append(f"- **[{it['title']}]({it['link']})**")
        meta = []
        if it.get("date"):
            meta.append(it["date"])
        if meta:
            lines.append(f"  _{' · '.join(meta)}_")
    lines += [
        "",
        "---",
        "_Flagged by `monitor/watch.py`. This is a heads-up to review, not a confirmed change. "
        "Tune feeds/keywords in `monitor/watchlist.json`._",
    ]
    PENDING.write_text("\n".join(lines) + "\n")
    print(f"{len(new_hits)} new post(s) flagged → {PENDING}")


if __name__ == "__main__":
    main()
