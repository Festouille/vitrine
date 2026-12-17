# Bulk Unlike harnesses

Two harnesses verify `Shared/BulkUnlike` without a phone:

1. **Mac unit harness** (`./build.sh && ./build/bulk-unlike`): compiles `BulkUnlikeModel.m` directly and checks track ID validation, Spotify `/v1/me/tracks` JSON parsing, multi-artist grouping, diacritic-insensitive search filtering, 50-ID batch chunking, DELETE URL generation, and Web API header filtering.
2. **iOS Simulator UI & hook harness** (`THEOS=$HOME/theos ./build-sim.sh`): compiles `BulkUnlikeModel.m`, `BulkUnlikePage.m`, `BulkUnlikeSettings.m`, and `BulkUnlikeHook.x` (through Logos) with a mock Liked Songs `FTPViewController` and mock backend. Run with `test` (default) for automated assertions, or `artists`, `songs`, `liked`, `settings` to inspect each screen.
