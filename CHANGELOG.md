# Changelog

## 1.2.1 (unreleased)

- If saved lights cannot be opened, retry or restore a private backup. Lumina keeps the saved record instead of replacing it with an empty home.
- Restore rejects damaged bulb entries and invalid device keys. If saving fails, the current home stays active.
- Restoring the same backup again on this phone keeps the higher message counter so bulbs can still accept new commands.
