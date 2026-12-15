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
node --version
kicad-cli version
python3 -c 'import pcbnew; print("pcbnew", pcbnew.Version())'
test -f /etc/skel/.config/kicad/"$(kicad-cli version | cut -d. -f1,2)"/sym-lib-table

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
# KiCad : carte générée par pcbnew (empreinte de la bibliothèque officielle), DRC puis Gerber avec kicad-cli
python3 - <<'EOF'
import pcbnew
b = pcbnew.BOARD()
fp = pcbnew.FootprintLoad("/usr/share/kicad/footprints/Resistor_THT.pretty",
                          "R_Axial_DIN0207_L6.3mm_D2.5mm_P7.62mm_Horizontal")
assert fp is not None, "empreinte introuvable"
fp.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(20), pcbnew.FromMM(20)))
b.Add(fp)
r = pcbnew.PCB_SHAPE(b)
r.SetShape(pcbnew.SHAPE_T_RECT); r.SetLayer(pcbnew.Edge_Cuts); r.SetWidth(pcbnew.FromMM(0.1))
r.SetStart(pcbnew.VECTOR2I(pcbnew.FromMM(10), pcbnew.FromMM(10)))
r.SetEnd(pcbnew.VECTOR2I(pcbnew.FromMM(40), pcbnew.FromMM(30)))
b.Add(r)
b.Save("test.kicad_pcb")
EOF
kicad-cli pcb drc --format json -o drc.json test.kicad_pcb > drc.log 2>&1 || { cat drc.log; exit 1; }
test -s drc.json
kicad-cli pcb export gerbers -o gerber/ test.kicad_pcb > gerber.log 2>&1 || { cat gerber.log; exit 1; }
ls gerber/*Edge_Cuts* > /dev/null

echo "OK : image valide"
