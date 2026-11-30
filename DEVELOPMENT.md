# ShePaw Development Guide

Conventions for contributing to the Flutter app. Product overview lives in `README.md` / `README_CN.md`; state management, DI (`get_it`), and agent rules live in `CLAUDE.md` and `AGENTS.md`.

## Commands

```bash
flutter pub get
flutter analyze
flutter test --exclude-tags=needs-plugins
flutter test test/eval
dart format .
```

Integration tests that need `path_provider` / platform channels are tagged `@Tags(['needs-plugins'])` and are excluded from CI.

Offline local-agent capability contracts live under `test/eval/` (see `test/eval/README.md`).

Golden / visual tests live under `test/widgets/` and use `matchesGoldenFile`. Update baselines with:

```bash
flutter test test/widgets/ --update-goldens
```

## Layout of important packages

```
lib/
  controllers/     # Chat / conversation coordinators (thin UI + composition)
  services/        # Domain services; SQLite DAOs under services/database/
  storage/         # Pouch v4 client, mirror DB, blob cache & recall
  peer/            # Device pairing & P2P (/peer/ws + Noise)
  group/           # Group orchestration
  providers/       # Light prefs only
```

Prefer extracting pure helpers / coordinators over growing screen files.

## Related docs

- [CLAUDE.md](CLAUDE.md) — architecture boundaries, state management & DI conventions
- [BUILD_GUIDE.md](BUILD_GUIDE.md) — release builds & Android signing
- [docs/UPDATE_RELEASE.md](docs/UPDATE_RELEASE.md) & [docs/release/MANIFEST_V2.md](docs/release/MANIFEST_V2.md) — update manifest v2 contract
- [docs/STORE_RELEASE_CHECKLIST.md](docs/STORE_RELEASE_CHECKLIST.md) — store / PrivacyInfo checklist
- [docs/diagnostics/APP.md](docs/diagnostics/APP.md) & [docs/diagnostics/CONTRACT.md](docs/diagnostics/CONTRACT.md) — diagnostics contract
