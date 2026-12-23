# .po files (PocketOS packages)

A `.po` file is JSON. PocketBreak's Installer (Depot) installs it.

App:
{"po":1,"type":"app","id":"com.you.app","name":"My App","version":"1.0","author":"You","description":"...","glyph":"M","color":"#3b82f6","html":"<!doctype html>...single self-contained page..."}

Tweak:
{"po":1,"type":"tweak","id":"com.you.tweak","name":"My Tweak","css":"#dock{border-radius:40px!important}"}

Apps run in a sandbox with no network access. Inside an app, `PO.get(key)` and `PO.set(key, value)` save data that is kept between launches.
