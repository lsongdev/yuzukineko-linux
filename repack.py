from pathlib import Path
import hashlib, re, struct
stock = Path('stock.img').read_bytes()
expected = Path('official-SHA256SUMS').read_text().split()[0]
assert len(stock) == 0x1000000 and hashlib.sha256(stock).hexdigest() == expected
base, end = 0x6d0000, 0xf00000
if not Path('new.squashfs').exists():
    p = Path('stock.pf').read_bytes()
    marker = b'#\n# START OF DATA - DO NOT MODIFY\n#\n'
    hdr, data = p.split(marker, 1)
    m = re.search(rb'^etc/inittab R (\d+ 644 0 0) (\d+) (\d+) 0$', hdr, re.M)
    assert m
    size, start = int(m[2]), int(m[3])
    itab = data[start:start+size]
    assert b'getty -L  ttyS1 115200 vt100' in itab and b'usb-acm' not in itab
    itab += b'\n# YuzukiNeko development USB CDC ACM console\n::respawn:/usr/sbin/usb-acm-console\n'
    script = Path('usb-acm-console').read_bytes()
    assert not re.search(rb'^usr/sbin/usb-acm-console ', hdr, re.M)
    new_itab = b'etc/inittab R %s %d %d 0' % (m[1], len(itab), len(data))
    plus = b'usr/sbin/usb-acm-console R 1788632355 755 0 0 %d %d 0\n' % (len(script), len(data)+len(itab))
    Path('new.pf').write_bytes(hdr[:m.start()] + new_itab + hdr[m.end():] + plus + marker + data + itab + script)
else:
    root = Path('new.squashfs').read_bytes()
    assert root[:4] == b'hsqs' and 0 < struct.unpack_from('<Q', root, 40)[0] <= len(root) <= end-base
    changed = stock[:base] + root + bytes([255])*(end-base-len(root)) + stock[end:]
    assert len(changed) == len(stock) and changed[:base] == stock[:base] and changed[end:] == stock[end:]
    out = Path('YuzukiNeko-F101S3-Linux-RV32-USB-Console.img')
    out.write_bytes(changed)
    print(hashlib.sha256(changed).hexdigest(), out)
