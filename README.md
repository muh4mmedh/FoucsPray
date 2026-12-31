# Silent Pray

A Flutter app for Android and iPhone that quiets the phone at places of worship.
See `docs/design.md` for what it does and `docs/plan.md` for how it is built.

## Run

```
C:\src\flutter\bin\flutter.bat pub get
C:\src\flutter\bin\flutter.bat test
C:\src\flutter\bin\flutter.bat run
```

iPhone builds need macOS.

## Refresh the place data

```
python tool/fetch_places.py LK
python tool/fetch_places.py --check
```

`--from reply.json` reads a saved Overpass reply instead of querying the server.

Map data (c) OpenStreetMap contributors, under the
[Open Database Licence](https://www.openstreetmap.org/copyright).
Map background by [OpenFreeMap](https://openfreemap.org).
