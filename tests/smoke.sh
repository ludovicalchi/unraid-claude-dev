#!/bin/bash
# Vérifie l'image avant publication : les outils répondent et un programme RP2040 compile jusqu'au .uf2.
# Usage : docker run --rm -v "$PWD/tests:/tests:ro" --entrypoint bash <image> -l /tests/smoke.sh
set -euo pipefail

pio --version
esphome version
esptool version
arduino-cli version
arm-none-eabi-gcc --version | head -1
gdb-multiarch --version | head -1
gh --version | head -1

work=$(mktemp -d)
cd "$work"
cp "$PICO_SDK_PATH/external/pico_sdk_import.cmake" .
cat > CMakeLists.txt <<'EOF'
cmake_minimum_required(VERSION 3.13)
include(pico_sdk_import.cmake)
project(blink C CXX ASM)
pico_sdk_init()
add_executable(blink blink.c)
target_link_libraries(blink pico_stdlib)
pico_add_extra_outputs(blink)
EOF
cat > blink.c <<'EOF'
#include "pico/stdlib.h"
int main(void) { stdio_init_all(); while (1) { sleep_ms(500); } }
EOF
cmake -B build -G Ninja -DPICO_BOARD=pico > cmake.log 2>&1 || { tail -30 cmake.log; exit 1; }
ninja -C build > ninja.log 2>&1 || { tail -30 ninja.log; exit 1; }
test -s build/blink.uf2
echo "OK : image valide"
