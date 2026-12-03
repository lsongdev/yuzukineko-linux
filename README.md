# YuzukiNeko Linux USB console

Build a 16 MiB SPI NOR Linux image for the **YuzukiNeko F101S3, RV32, 16 MiB PSRAM**. The same USB-C cable provides power and a CDC ACM serial login after boot. UART1 (3.3 V, 115200 8N1) is still available. This configuration was tested on a physical board from a Mac: login through both UART1 and USB CDC ACM, with Linux reported by `uname`. USB Ethernet is not part of this image.

## Build

On x86-64 Linux, install Python 3, curl, git, GNU make, GCC, binutils, bison, flex, bc, Perl and **squashfs-tools 4.7.5**. The script fetches and verifies the upstream NOR image and the Xuantie toolchain, then builds Linux at a pinned revision. Set `CROSS_COMPILE` to a previously installed Xuantie toolchain prefix to skip that download. Set `JOBS` to limit build concurrency.

```sh
sh build.sh
(cd dist && sha256sum -c SHA256SUMS)
```

The private [Build image workflow](https://github.com/lsongdev/yuzukineko-linux/actions/workflows/build.yml) runs for pushes to the default branch and on demand. Download the workflow artifact for the image and its checksum. Binaries are not committed.

The build preserves the upstream bootloader and OpenSBI, takes the upstream DTB and adds only USB nodes, and leaves the stock SPI NOR transfer mode unchanged. It compiles the MUSB device controller, ConfigFS and ACM into Linux. The RV32 Svpbmt option is disabled because the tested board stalled at PLIC MMIO initialization with it enabled. The root filesystem adds an ACM getty without replacing the existing UART getty.

## Flash and connect

Use the [upstream FEL and SPI NOR instructions](https://yuzukihd.github.io/YuzukiNeko/dev/linux/linux-prebuilt/), substituting the generated image. Check the board variant before flashing. A full image write overwrites the full NOR, including your writable overlay; back up anything you need first. Verify the write, then boot normally without holding FEL.

On macOS, find the new `/dev/cu.usbmodem*` device and open it at 115200 8N1. Press Enter for the login prompt. This developer image inherits the upstream empty root password; use it with a trusted USB host only.
