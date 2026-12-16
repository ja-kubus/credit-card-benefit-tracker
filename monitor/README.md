# Benefit-change monitor

A lightweight heads-up system: it watches credit-card RSS feeds (Doctor of
Credit by default) for **new posts that look like benefit changes** and opens a
GitHub issue so you know when to review and update the catalog overlay.

It does **not** scrape or publish benefit data, and it never edits
`catalog-overlay.json`. Curation stays manual and in your hands — this only
tells you *when* to look.

## How it works

- [`.github/workflows/benefit-watch.yml`](../.github/workflows/benefit-watch.yml)
  runs [`watch.py`](watch.py) **daily** (and on-demand via the Actions tab →
  "Benefit watch" → "Run workflow").
- `watch.py` fetches each feed in [`watchlist.json`](watchlist.json), keeps posts
  matching `include_keywords` and not `exclude_keywords`, and reports any whose
  GUID isn't already in [`seen.json`](seen.json).
- New matches → a `benefit-watch` issue listing the posts (you get the email).
- `seen.json` is updated and committed so each post is only reported once.

## Reacting to an issue

1. Open the linked post(s) and check whether a benefit actually changed.
2. If so, edit [`catalog-overlay.json`](../catalog-overlay.json) (look up the
   exact card/benefit names in [`catalog.json`](../catalog.json)) and **bump
   `version`**.
3. Close the issue.

## Tuning

Edit [`watchlist.json`](watchlist.json):

- **`feeds`** — add issuer/card tag feeds, e.g.
  `https://www.doctorofcredit.com/tag/<slug>/feed/`, or any WordPress RSS feed.
- **`include_keywords`** — a post must contain at least one (empty = keep all).
- **`exclude_keywords`** — drops offer/bonus noise.
- **`delay_seconds`** — pause between feed requests (politeness).

Run locally to preview without opening an issue:

```bash
python3 monitor/watch.py
```

To re-baseline (forget history and report nothing until the next new post),
reset the snapshot:

```bash
echo '{}' > monitor/seen.json && python3 monitor/watch.py
```
