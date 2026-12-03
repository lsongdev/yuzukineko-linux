"""Add only the USB nodes to the verified upstream 16 MiB board tree."""
from pathlib import Path
import re
import struct
import subprocess
import sys

dtc, image_path, work_path, nodes_path = sys.argv[1:]
work = Path(work_path)
image = Path(image_path).read_bytes()
slot = image[0x10000:0x50000]
assert slot[:4] == bytes.fromhex("d00dfeed")
size = struct.unpack_from(">I", slot, 4)[0]
assert 0 < size <= len(slot)
stock = work / "stock.dtb"
stock.write_bytes(slot[:size])

def dts(path):
    return subprocess.check_output([dtc, "-q", "-q", "-I", "dtb", "-O", "dts", path], text=True)

source = dts(stock)
mark = "\t\tspi@4025000 {"
assert source.count(mark) == 1
nodes = Path(nodes_path).read_text()
edited = work / "board-source.dts"
edited.write_text(source.replace(mark, nodes + "\n" + mark))
target = work / "board.dtb"
subprocess.run([dtc, "-q", "-q", "-I", "dts", "-O", "dtb", "-o", target, edited], check=True)
compiled = dts(target)
(work / "board.dts").write_text(compiled)
for name in ("syscon@3000000", "usb@4100000", "phy@4100400", "sram-section-usb"):
    pattern = r"^\t\t" + re.escape(name) + r" \{\n(?:(?!^\t\t\};).)*^\t\t\};\n"
    compiled, count = re.subn(pattern, "", compiled, flags=re.M | re.S)
    assert count == 1, name
def without_blanks(s):
    return "\n".join(line for line in s.splitlines() if line.strip())
assert without_blanks(compiled) == without_blanks(source), "Non-USB device tree properties changed"
