#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p build
export CLANG_MODULE_CACHE_PATH="$PWD/build/modules"
printf '%s\n' '#include <stdio.h>' 'int main(void) { puts("OK"); }' > build/fixture.c
xcrun clang -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 build/fixture.c -o build/fixture
zsh Scripts/fixtures.sh
xcrun swiftc -g Sources/{Level,Executable,Repair,BundleRepairs,Diagnostics,CrashHistory}.swift Tests/Repairs.swift -o build/checks
build/checks "$PWD/build/fixture" "$@"
