# YuzukiNeko Linux

[Project homepage](https://lsong.org/yuzukineko-linux/)

<div align="center">
<img width="380" height="409" alt="yuzukineko pcb" src="docs/yuzukineko-3d-render.webp" />
</div>

Linux for the **YuzukiNeko F101S3 with 16 MiB PSRAM and 16 MiB SPI NOR**. One RV32 image includes USB serial (CDC ACM), USB Ethernet (CDC ECM), Dropbear SSH, and a lightweight HTTP homepage. You only need a USB-C data cable; no TTL adapter is required for normal setup.

## 1. Download and verify

Download `YuzukiNeko-F101S3-RV32-USB.img` and `SHA256SUMS` from [Releases](https://github.com/lsongdev/yuzukineko-linux/releases/latest). Keep both files in the same directory and verify the image before flashing:

```sh
# macOS
shasum -a 256 -c SHA256SUMS

# Linux
sha256sum -c SHA256SUMS
```

## 2. Flash the SPI NOR

**A full image write replaces all 16 MiB of NOR, including the writable overlay and existing files.** Back up the board first if you want to keep them. Do not use these images on a different board or memory variant.

1. Install an [F101-compatible xfel](https://yuzukihd.github.io/YuzukiNeko/boot/fel/#installing-xfel). Hold **FEL**, connect the USB-C data cable, then release **FEL**.
2. Run `xfel version` and `xfel spinor`. Continue only if they identify the F101 (chip ID `0x00193700`) and 16 MiB SPI NOR. For a backup, run `xfel spinor read 0x0 0x1000000 neko-before.img` using a new filename, and keep the file somewhere safe.
3. Write the `.img`, read it back, and reset only if the files match:

```sh
image=YuzukiNeko-F101S3-RV32-USB.img
xfel spinor write 0x0 "$image" &&
xfel spinor read 0x0 0x1000000 neko-readback.img &&
cmp "$image" neko-readback.img &&
xfel reset
```

See the [upstream SPI NOR flashing guide](https://yuzukihd.github.io/YuzukiNeko/dev/linux/linux-prebuilt/) for host-specific details. After flashing, boot normally without holding FEL.

## 3. Log in over USB serial

The same data cable provides the serial console after Linux boots. On macOS, find the new `/dev/cu.usbmodem*` device and open it at **115200 baud, 8N1, no flow control**. For example, substitute the port you see:

```sh
ls /dev/cu.usbmodem*
screen /dev/cu.usbmodem21101 115200
```

On Linux, look for a new `/dev/ttyACM*` port and use the same terminal settings. Press **Enter** for the prompt, log in as `root` with no password on a fresh image, and run `uname -m` to check that it reports `riscv32`. This is a developer image; plug it into trusted hosts only.

If no USB serial port appears, make sure the cable carries data and the board did not boot into FEL. To see the early boot log, use the physical **3.3 V UART1**: adapter RX to board `PB0` (TX), adapter TX to `PB1` (RX), and GND to GND. Leave the adapter's VCC disconnected and check the pins against your board revision's schematic.

## 4. Use USB Ethernet, HTTP, and SSH

On macOS, allow the new USB Ethernet interface to self-assign an IPv4 link-local address. The board uses **`169.254.194.200`**. Test the link from the Mac:

```sh
ping -c 3 169.254.194.200
```

If the Mac does not self-assign an address, set only the new USB Ethernet interface to an unused address such as `169.254.194.201` with subnet mask `255.255.0.0`, leaving its router blank. USB serial works at the same time. If ECM setup fails, the firmware falls back to serial only. The fixed USB MAC addresses and board IP are intended for a single-board direct connection.

Open [http://169.254.194.200/](http://169.254.194.200/) to see the project homepage served by the board. The image installs `website/index.html`, also used by GitHub Pages, at `/var/www/index.html`. BusyBox `httpd` serves it on port 80 as `www-data`. Dropbear starts with USB Ethernet and rejects empty passwords. In the USB serial shell, run `passwd` once to choose your own root password. No reboot or service restart is required. Then connect from the host:

```sh
ssh root@169.254.194.200
```

There is no shared SSH password or host key in the image. The key is generated on the board. Before accepting the first SSH connection, you can inspect the board key from the serial console with `dropbearkey -y -f /etc/dropbear/dropbear_ed25519_host_key`. Upgrading from an older image that used a different key path generates a new host key; verify its fingerprint from the USB console before accepting it. SSH and HTTP listen on all IPv4 addresses (USB Ethernet is the only network interface in this image). Both the fixed USB address and any DHCP lease address work without restarting the services. If the board cannot save its host key or your password, use the USB serial console and check that the writable overlay is mounted. The board does not get internet access from this setup alone; see the optional DHCP steps below. To fit the 6 MiB kernel slot, this build omits media, MMC/SD, and dynamic debug support.

## Optional: get Internet access over USB

On the host, [enable Mac Internet Sharing](https://support.apple.com/en-us/guide/mac-help/mchlp1540/mac) from the upstream connection to **only** the YuzukiNeko USB Ethernet port, or provide DHCP on that link from another host. The board automatically requests a lease and retries if sharing is enabled after boot. Neither a missing DHCP server nor a lease failure blocks USB serial or replaces the board’s fixed `169.254.194.200` address.

From the board’s USB serial console, run `ip -4 addr show dev usb0` to see the assigned address. Then, from the host, open `http://<assigned-ip>/` or run `ssh root@<assigned-ip>` after setting your board’s root password. The host may move the USB interface to a sharing bridge; when that happens, use the leased address if the fixed address is unreachable. If DHCP works but routing is unreliable, use an upstream subnet different from the subnet of the host’s sharing bridge.

On the board, test public IPv4 with `ping -c 3 1.1.1.1` and DNS with `nslookup example.com`. The bundled BusyBox `wget` is HTTP-only. For troubleshooting, use `ifconfig` to inspect addresses, `route -n` to inspect the gateway, and `ps | grep '[u]dhcpc'` to see the BusyBox DHCP client. No custom command is needed to request a lease.

## Repository layout

- `rootfs/` mirrors the paths installed on the board.
- `kernel/` contains the kernel configuration and device-tree fragment.
- `scripts/` contains the image build tools; `tests/` contains smoke tests.
- `website/index.html` is shared by GitHub Pages and the board.

## Build from source

On x86-64 Linux, install Python 3, curl, git, GNU make, GCC, binutils, bison, flex, bc, Perl and **squashfs-tools 4.7.5**. The Makefile calls `build.sh`, which fetches and verifies the upstream NOR image and the Xuantie toolchain, then builds Linux at a pinned revision. Set `CROSS_COMPILE` to a previously installed Xuantie toolchain prefix to skip that download. Set `JOBS` to limit build concurrency or `OUT` to select the output directory.

```sh
make test
make
make verify
```

The build preserves the upstream bootloader and OpenSBI, takes the upstream DTB and adds only USB nodes, and leaves the stock SPI NOR transfer mode unchanged. It compiles the MUSB device controller, ConfigFS and ACM into Linux. The RV32 Svpbmt option is disabled because the tested board stalled at PLIC MMIO initialization with it enabled. The root filesystem adds an ACM getty without replacing the existing UART getty. The image skips the redundant overlay mount when the root is already an overlay. If JFFS2 cannot be mounted, boot continues without automatically erasing that partition.

GitHub Actions builds one image. A push to `main` makes a test artifact; pushing a version tag such as `v0.1.0` publishes the verified image and checksum to Releases. Static RV32 service binaries are built from the pinned [Dropbear](https://matt.ucc.asn.au/dropbear/) and [BusyBox](https://busybox.net/) sources by `scripts/build-services.sh`; that script also records the BusyBox HTTP configuration and includes the license notices in the image.

## Experimental microSD support

[Build and test the experimental SD driver](docs/sd-experiment.md).
MMC remains disabled in the default NOR image.


## Board HTTPS

The image serves the built-in page on `https://169.254.194.200/` with a
per-board certificate generated on first boot. See [HTTPS trust setup](docs/https.md).

## License

MIT
