"""Replace only the RV32 NOR device tree and kernel slots."""
from pathlib import Path
import re
import struct
import sys

base, kernel_path, dtb_path, dts_path, output = map(Path, sys.argv[1:])
image = bytearray(base.read_bytes())
kernel = kernel_path.read_bytes()
dtb = dtb_path.read_bytes()
dts = dts_path.read_text()
assert len(image) == 0x1000000
assert kernel[0x30:0x38] == b"RISCV\0\0\0"
assert dtb[:4] == bytes.fromhex("d00dfeed")
assert struct.unpack_from(">I", dtb, 4)[0] == len(dtb)
assert re.search(r'memory@40000000\s*\{[^}]+reg = <0x00 0x40000000 0x00 0x1000000>;', dts)
assert 'stdout-path = "serial1:115200n8";' in dts
assert re.search(r'usb@4100000\s*\{[^}]+compatible = "allwinner,sun252i-f101-musb";[^}]+status = "okay";', dts)
for label, reg in [('kernel', '0xd0000 0x600000'), ('rootfs', '0x6d0000 0x830000'), ('overlay', '0xf00000 0x100000')]:
    assert re.search(rf'label = "{label}";\s*reg = <{reg}>;', dts)
for start, length, blob in [(0x10000, 0x40000, dtb), (0xd0000, 0x600000, kernel)]:
    assert 0 < len(blob) <= length, f"{len(blob)} bytes do not fit in {length} at {start:#x}"
    image[start:start+length] = blob.ljust(length, b"\xff")
output.write_bytes(image)
