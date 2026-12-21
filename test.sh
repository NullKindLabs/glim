#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc -D STANDALONE Sources/Glim/{LegacyMigration,Profiles,Monitor,Hardware,Capabilities,Assistant}.swift Tests/GlimTests/*.swift -o .build/unit-tests
.build/unit-tests
