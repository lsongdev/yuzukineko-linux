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
    hdr = hdr[:m.start()] + new_itab + hdr[m.end():] + plus
    data += itab + script
    if Path('preserve-overlay').exists():
        # These upstream boot paths both erased the entire overlay on any mount error.
        for name, old, new in [
            (b'sbin/init',
             b'\tmsg "initializing JFFS2 on /dev/mtd$mtd"\n\tflash_erase /dev/mtd$mtd 0 0 >/dev/null || true\n\tmount -t jffs2 mtd:overlay /mnt/overlay',
             b'\tmsg "cannot mount JFFS2 on /dev/mtd$mtd (left unchanged)"\n\tfallback'),
            (b'etc/init.d/S60overlay',
             b'[ -x /sbin/mount-overlayfs.sh ] || exit 0\n/sbin/mount-overlayfs.sh',
             b'grep -q "^[^ ]* / overlay " /proc/mounts && exit 0\n[ -x /sbin/mount-overlayfs.sh ] || exit 0\n/sbin/mount-overlayfs.sh'),
            (b'sbin/mount-overlayfs.sh',
             b'\techo "mount-overlayfs: formatting JFFS2 on $mtdchr ($PART, erased flash)"\n\tflash_erase "$mtdchr" 0 0 >/dev/null\n\tmount -t jffs2 "$mtdsrc" "$mountpoint"',
             b'\techo "mount-overlayfs: cannot mount $mtdchr ($PART); left unchanged" >&2\n\texit 1'),
        ]:
            pattern = rb'^' + re.escape(name) + rb' R (\d+ [0-7]+ 0 0) (\d+) (\d+) 0$'
            match = re.search(pattern, hdr, re.M)
            assert match, name
            old_size, old_start = int(match[2]), int(match[3])
            contents = data[old_start:old_start+old_size]
            assert contents.count(old) == 1, name
            contents = contents.replace(old, new)
            entry = b'%s R %s %d %d 0' % (name, match[1], len(contents), len(data))
            hdr = hdr[:match.start()] + entry + hdr[match.end():]
            data += contents
    # Add init wiring and service files; no SSH keys or passwords are included.
    for name in ('usr/libexec', 'usr/libexec/neko', 'usr/share/neko-www', 'usr/share/neko-licenses'):
        if not re.search(rb'^' + re.escape(name.encode()) + rb' ', hdr, re.M):
            hdr += f'{name} D 1788632355 755 0 0\n'.encode()
    for name, local, mode in [
        ('etc/init.d/S95neko-services', 'S95neko-services', '755'),
        ('usr/sbin/neko-services', 'neko-services', '755'),
        ('usr/libexec/neko/neko-dhcp', 'neko-dhcp', '755'),
        ('usr/libexec/neko/dhcp-hook', 'dhcp-hook', '755'),
        ('usr/bin/dropbearmulti', 'services/dropbearmulti', '755'),
        ('usr/libexec/neko/httpd', 'services/httpd', '755'),
        ('usr/share/neko-www/index.html', 'index.html', '644'),
        ('usr/share/neko-licenses/dropbear.LICENSE', 'services/dropbear.LICENSE', '644'),
        ('usr/share/neko-licenses/busybox.LICENSE', 'services/busybox.LICENSE', '644'),
        ('usr/share/neko-licenses/busybox-httpd.config', 'services/busybox-httpd.config', '644'),
    ]:
        assert not re.search(rb'^' + re.escape(name.encode()) + rb' ', hdr, re.M), name
        contents = Path(local).read_bytes()
        hdr += f'{name} R 1788632355 {mode} 0 0 {len(contents)} {len(data)} 0\n'.encode()
        data += contents
    for name, target in [
        ('usr/sbin/dropbear', '../bin/dropbearmulti'),
        ('usr/bin/dropbearkey', 'dropbearmulti'),
    ]:
        assert not re.search(rb'^' + re.escape(name.encode()) + rb' ', hdr, re.M), name
        hdr += f'{name} S 1788632355 777 0 0 {target}\n'.encode()
    Path('new.pf').write_bytes(hdr + marker + data)
else:
    root = Path('new.squashfs').read_bytes()
    assert root[:4] == b'hsqs' and 0 < struct.unpack_from('<Q', root, 40)[0] <= len(root) <= end-base
    changed = stock[:base] + root + bytes([255])*(end-base-len(root)) + stock[end:]
    assert len(changed) == len(stock) and changed[:base] == stock[:base] and changed[end:] == stock[end:]
    out = Path('YuzukiNeko-F101S3-Linux-RV32-USB-Console.img')
    out.write_bytes(changed)
    print(hashlib.sha256(changed).hexdigest(), out)
