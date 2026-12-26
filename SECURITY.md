# Security

Found a security problem in one of these apps or in the build and update tools? Please report it
privately, not in a public issue or on the website:

**https://github.com/Graft-and-Craft/apps/security/advisories/new**

Only the maintainer sees the report. You'll get a reply within a few days, and credit in the
release notes when the fix ships, unless you'd rather not.

## What counts

- anything that lets an app run code, read data or change settings it shouldn't
- the update path: the feed, the download, or the EdDSA signature check (Sparkle)
- secrets or private keys committed to this repo

## Supported versions

The latest release of each app. Updates arrive through the app's own updater, so fixes ship as a new
version rather than as patches to old ones.
