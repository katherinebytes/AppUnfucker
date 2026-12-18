#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p build
export CLANG_MODULE_CACHE_PATH="$PWD/build/modules"
xcrun swiftc Sources/{Level,Executable,Repair,BundleRepairs,Diagnostics,CrashHistory,Window,ReportView}.swift Tests/WindowPreview.swift -o build/preview
build/preview
