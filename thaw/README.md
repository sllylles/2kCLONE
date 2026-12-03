# THAW: The Frozen World

Portrait, one-handed 3D incremental game for Android (Godot 4.3, Compatibility renderer).
The whole world froze overnight. Break and melt layered snow and ice, collect crystals, sell them at
the Converter, buy better tools and machines, dig up buried discoveries and bring the neighbourhood
back to life. Thaw the Frozen Suburb to 100% to break the ice wall into the Industrial District.

## Build the APK

    tools/build_apk.sh        # -> build/THAW.apk (signed, arm64)

The script generates the sound effects and music (`tools/gen_audio.py`, needs numpy), exports with
Godot headless and signs the APK (APK Signature Scheme v2, `tools/sign_apk.py`, needs `cryptography`).
Keep `tools/thaw-key.pem` / `thaw-cert.der`: updates must be signed with the same key.

## Layout

- `scripts/ice_field.gd` - layered ice grid (powder snow, packed snow, thin ice, thick ice per 0.5 m cell),
  removal modes (scrape, crack into slabs, melt, drill), chunked meshes with distance-based loading, save data.
- `scripts/world.gd` - region layouts (houses, park, pond, store, warehouses), 34 buried discoveries,
  restoration, ice wall, lighting.
- `scripts/player.gd`, `vehicle.gd` (snowplow), `heater.gd` (automated melter with offline production)
- `scripts/game.gd` (economy, upgrades, objectives, autosave), `data.gd` (all tunables)
- `scripts/ui/hud.gd` - HUD, joystick, shop, journal, settings
- `tools/` - screenshot driver, balance bot (`sim.tscn`), save round-trip test, perf probe
