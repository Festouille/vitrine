#!/bin/sh
# Builds the Bulk Unlike model unit test harness for the Mac: BulkUnlikeModel.m as the tweak compiles it, and main.m.
set -e
cd "$(dirname "$0")"
mkdir -p build
xcrun clang -fobjc-arc -O2 -Wall -Werror -I ../../tweak/Sources -framework Foundation \
    main.m ../../tweak/Sources/Shared/BulkUnlike/BulkUnlikeModel.m -o build/bulk-unlike
