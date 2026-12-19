"""Build pacing_test.sfc: a 32 KB LoROM that scrolls a checkerboard sideways
at a constant 2 px per frame. Original content, written for the frame-pacing
tester kit. Any judder on screen comes from presentation, not the game.

Layout: BG mode 0, BG1 only. 16x16 px checker of two greys, and a bright
column every 64 px so motion is easy to follow.
"""
import sys

ORG = 0x8000
code = bytearray()
labels = {}
fixups = []  # (offset_in_code, label, kind)  kind: 'abs16'


def emit(*bs):
    code.extend(bs)


def here():
    return ORG + len(code)


def label(name):
    labels[name] = here()


def abs16_ref(opcode, name, idx_x=False):
    emit(opcode)
    fixups.append((len(code), name))
    emit(0, 0)


# ---- reset ----
label("reset")
emit(0x78)              # SEI
emit(0x18)              # CLC
emit(0xFB)              # XCE (native)
emit(0xC2, 0x10)        # REP #$10  X/Y 16-bit
emit(0xE2, 0x20)        # SEP #$20  A 8-bit
emit(0xA2, 0xFF, 0x1F)  # LDX #$1FFF
emit(0x9A)              # TXS
emit(0xA9, 0x8F); emit(0x8D, 0x00, 0x21)   # INIDISP = force blank
emit(0x9C, 0x00, 0x42)                     # NMITIMEN = 0
for reg in (0x2101, 0x2102, 0x2103, 0x2105, 0x2106, 0x2107, 0x2108,
            0x2109, 0x210A, 0x210C, 0x2123, 0x2124, 0x2125, 0x212D,
            0x212E, 0x212F, 0x2130, 0x2131, 0x2133):
    emit(0x9C, reg & 0xFF, reg >> 8)       # STZ reg
for reg in (0x210D, 0x210E, 0x210F, 0x2110):
    emit(0x9C, reg & 0xFF, reg >> 8)
    emit(0x9C, reg & 0xFF, reg >> 8)       # scroll regs are write-twice
emit(0xA9, 0x01); emit(0x8D, 0x0B, 0x21)   # BG12NBA: BG1 tiles at word $1000
emit(0xA9, 0x01); emit(0x8D, 0x2C, 0x21)   # TM = BG1
emit(0x64, 0x10)                           # STZ $10  (scroll lo)
emit(0x64, 0x11)                           # STZ $11  (scroll hi)

# palette
emit(0x9C, 0x21, 0x21)                     # CGADD = 0
emit(0xA2, 0x00, 0x00)                     # LDX #0
label("pal_loop")
abs16_ref(0xBD, "pal")                     # LDA pal,X
emit(0x8D, 0x22, 0x21)                     # STA CGDATA
emit(0xE8)                                 # INX
emit(0xE0, 0x08, 0x00)                     # CPX #8
emit(0xD0, (labels["pal_loop"] - (here() + 2)) & 0xFF)

emit(0xA9, 0x80); emit(0x8D, 0x15, 0x21)   # VMAIN: +1 word after high byte


def vram_copy(dest_word, table, nbytes, loopname):
    emit(0xA2, dest_word & 0xFF, dest_word >> 8)   # LDX #dest
    emit(0x8E, 0x16, 0x21)                         # STX VMADD (16-bit)
    emit(0xA2, 0x00, 0x00)                         # LDX #0
    label(loopname)
    abs16_ref(0xBD, table)                         # LDA table,X
    emit(0x8D, 0x18, 0x21)                         # STA VMDATAL
    emit(0xE8)                                     # INX
    abs16_ref(0xBD, table)                         # LDA table,X
    emit(0x8D, 0x19, 0x21)                         # STA VMDATAH
    emit(0xE8)                                     # INX
    emit(0xE0, nbytes & 0xFF, nbytes >> 8)         # CPX #n
    emit(0xD0, (labels[loopname] - (here() + 2)) & 0xFF)


vram_copy(0x1000, "tiles", 64, "tile_loop")
vram_copy(0x0000, "tmap", 2048, "map_loop")

emit(0xA9, 0x0F); emit(0x8D, 0x00, 0x21)   # INIDISP = full brightness
emit(0xA9, 0x80); emit(0x8D, 0x00, 0x42)   # NMITIMEN = NMI on
label("main")
emit(0xCB)                                 # WAI
emit(0x80, (labels["main"] - (here() + 2)) & 0xFF)  # BRA main

# ---- NMI: advance scroll by 2 px ----
label("nmi")
emit(0x48)                                 # PHA
emit(0xAD, 0x10, 0x42)                     # LDA RDNMI (ack)
emit(0xC2, 0x20)                           # REP #$20
emit(0xA5, 0x10)                           # LDA $10
emit(0x18)                                 # CLC
emit(0x69, 0x02, 0x00)                     # ADC #2
emit(0x85, 0x10)                           # STA $10
emit(0xE2, 0x20)                           # SEP #$20
emit(0x8D, 0x0D, 0x21)                     # STA BG1HOFS lo
emit(0xA5, 0x11)                           # LDA $11
emit(0x8D, 0x0D, 0x21)                     # STA BG1HOFS hi
emit(0x68)                                 # PLA
label("rti")
emit(0x40)                                 # RTI

# ---- data ----
label("pal")
# BGR555: 0 dark slate, 1 mid grey, 2 light grey, 3 warm white
for c in (0x1084, 0x3DEF, 0x5EF7, 0x2BFF):
    emit(c & 0xFF, c >> 8)

label("tiles")
for color in range(4):
    p0 = 0xFF if color & 1 else 0
    p1 = 0xFF if color & 2 else 0
    for _ in range(8):
        emit(p0, p1)

label("tmap")
for row in range(32):
    for col in range(32):
        if col % 8 == 0:
            t = 3                      # bright column every 64 px
        else:
            t = 1 + (((col // 2) + (row // 2)) & 1)
        emit(t, 0)

for off, name in fixups:
    addr = labels[name]
    code[off] = addr & 0xFF
    code[off + 1] = addr >> 8

rom = bytearray([0xFF]) * 0x8000
assert len(code) < 0x7FB0, len(code)
rom[0:len(code)] = code

hdr = 0x7FC0
title = b"FRAME PACING TEST".ljust(21, b" ")
rom[hdr:hdr + 21] = title
rom[0x7FD5] = 0x20   # LoROM, slow
rom[0x7FD6] = 0x00   # ROM only
rom[0x7FD7] = 0x05   # 32 KB
rom[0x7FD8] = 0x00   # no SRAM
rom[0x7FD9] = 0x01   # North America (NTSC)
rom[0x7FDA] = 0x00
rom[0x7FDB] = 0x00


def vec(at, name):
    a = labels[name]
    rom[at] = a & 0xFF
    rom[at + 1] = a >> 8


for at in (0x7FE4, 0x7FE6, 0x7FE8, 0x7FEE):   # native COP BRK ABORT IRQ
    vec(at, "rti")
vec(0x7FEA, "nmi")
for at in (0x7FF4, 0x7FF8, 0x7FFA, 0x7FFE):   # emulation COP ABORT NMI IRQ
    vec(at, "rti")
vec(0x7FFC, "reset")
rom[0x7FE0:0x7FE4] = b"\x00\x00\x00\x00"
rom[0x7FF0:0x7FF4] = b"\x00\x00\x00\x00"

# checksum: complement at $7FDC, sum at $7FDE
rom[0x7FDC:0x7FE0] = b"\xFF\xFF\x00\x00"
s = sum(rom) & 0xFFFF
rom[0x7FDC] = (s ^ 0xFFFF) & 0xFF
rom[0x7FDD] = (s ^ 0xFFFF) >> 8
rom[0x7FDE] = s & 0xFF
rom[0x7FDF] = s >> 8
assert (sum(rom) & 0xFFFF) == s

out = sys.argv[1] if len(sys.argv) > 1 else "pacing_test.sfc"
with open(out, "wb") as f:
    f.write(rom)
print(f"wrote {out}: code {len(code)} bytes, checksum {s:04X}, labels "
      + ", ".join(f"{k}={v:04X}" for k, v in labels.items() if k in ("reset", "nmi", "rti")))
