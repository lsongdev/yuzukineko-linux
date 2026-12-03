# YuzukiNeko Linux USB console

Build a 16 MiB SPI NOR Linux image for the **YuzukiNeko F101S3, RV32, 16 MiB PSRAM**. The same USB-C cable provides power and a CDC ACM serial login after boot. UART1 (3.3 V, 115200 8N1) is still available. This configuration was tested on a physical board from a Mac: login through both UART1 and USB CDC ACM, with Linux reported by `uname`. The ECM profile was also tested after reset: the Mac and board could ping each other while the USB console remained usable.

## Build

On x86-64 Linux, install Python 3, curl, git, GNU make, GCC, binutils, bison, flex, bc, Perl and **squashfs-tools 4.7.5**. The script fetches and verifies the upstream NOR image and the Xuantie toolchain, then builds Linux at a pinned revision. Set `CROSS_COMPILE` to a previously installed Xuantie toolchain prefix to skip that download. Set `JOBS` to limit build concurrency.

```sh
sh build.sh
(cd dist && sha256sum -c SHA256SUMS)

# Optional, USB serial plus Ethernet:
sh build.sh dist-ecm ecm
(cd dist-ecm && sha256sum -c SHA256SUMS)
```

The private [Build image workflow](https://github.com/lsongdev/yuzukineko-linux/actions/workflows/build.yml) runs for pushes to the default branch and on demand. Download the workflow artifact for the image and its checksum. Binaries are not committed.

The build preserves the upstream bootloader and OpenSBI, takes the upstream DTB and adds only USB nodes, and leaves the stock SPI NOR transfer mode unchanged. It compiles the MUSB device controller, ConfigFS and ACM into Linux. The RV32 Svpbmt option is disabled because the tested board stalled at PLIC MMIO initialization with it enabled. The root filesystem adds an ACM getty without replacing the existing UART getty. Both profiles skip the redundant overlay mount when the root is already an overlay. If JFFS2 cannot be mounted, boot continues without automatically erasing that partition.

## Flash and connect

Use the [upstream FEL and SPI NOR instructions](https://yuzukihd.github.io/YuzukiNeko/dev/linux/linux-prebuilt/), substituting the generated image. Check the board variant before flashing. A full image write overwrites the full NOR, including your writable overlay; back up anything you need first. Verify the write, then boot normally without holding FEL.

On macOS, find the new `/dev/cu.usbmodem*` device and open it at 115200 8N1. Press Enter for the login prompt. This developer image inherits the upstream empty root password; use it with a trusted USB host only.

## USB Ethernet profile

The ECM profile starts both USB functions automatically. Connect directly to a Mac and allow its USB Ethernet interface to self-assign an IPv4 link-local address; the board uses `169.254.194.200`. Try `ping 169.254.194.200`. No gateway, DHCP, SSH server or internet sharing is enabled. If ECM setup fails, the board falls back to the USB serial console; physical UART1 remains unchanged.

To fit the 6 MiB kernel slot, this build omits media, MMC/SD and dynamic debug support. Hosts with network policies that disable IPv4 link-local may need an address set manually on the USB interface. The fixed USB MAC addresses and board address are intended for single-board direct connections.
