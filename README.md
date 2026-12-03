# YuzukiNeko Linux USB console

Linux images for the **YuzukiNeko F101S3 with 16 MiB PSRAM and 16 MiB SPI NOR**. Both images run RV32 Linux and provide a USB serial console. The ECM image also adds a direct USB Ethernet link. USB serial and Ethernet were tested together on a physical board connected to a Mac.

## 1. Download and verify

Open a successful [Build image workflow run](https://github.com/lsongdev/yuzukineko-linux/actions/workflows/build.yml) and download one artifact. The repository is private, so you must be signed in and have access.

| Artifact | Image inside | Choose it for |
| --- | --- | --- |
| `yuzukineko-f101s3-rv32-usb-serial` | `YuzukiNeko-F101S3-Linux-RV32-USB-Console.img` | USB serial login only |
| `yuzukineko-f101s3-rv32-usb-ecm` | `YuzukiNeko-F101S3-Linux-RV32-USB-Console-ECM.img` | USB serial and direct USB networking |

Unzip the artifact and verify the image from that directory before flashing:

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
image=YuzukiNeko-F101S3-Linux-RV32-USB-Console-ECM.img
# For serial only, use YuzukiNeko-F101S3-Linux-RV32-USB-Console.img instead.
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

## 4. Use USB Ethernet (ECM image only)

On macOS, allow the new USB Ethernet interface to self-assign an IPv4 link-local address. The board uses **`169.254.194.200`**. Test the link from the Mac:

```sh
ping -c 3 169.254.194.200
```

If the Mac does not self-assign an address, set only the new USB Ethernet interface to an unused address such as `169.254.194.201` with subnet mask `255.255.0.0`, leaving its router blank. USB serial works at the same time. If ECM setup fails, the firmware falls back to serial only. The fixed USB MAC addresses and board IP are intended for a single-board direct connection.

**SSH, Dropbear, and HTTP are not included in either image.** A successful ping only confirms the USB network link. Install and configure any services separately. The image does not set a gateway, run DHCP, or enable Internet Sharing. The ECM build omits media, MMC/SD, and dynamic debug support to fit the 6 MiB kernel slot.

## Build from source

On x86-64 Linux, install Python 3, curl, git, GNU make, GCC, binutils, bison, flex, bc, Perl and **squashfs-tools 4.7.5**. The script fetches and verifies the upstream NOR image and the Xuantie toolchain, then builds Linux at a pinned revision. Set `CROSS_COMPILE` to a previously installed Xuantie toolchain prefix to skip that download. Set `JOBS` to limit build concurrency.

```sh
sh build.sh
(cd dist && sha256sum -c SHA256SUMS)

# Optional, USB serial plus Ethernet:
sh build.sh dist-ecm ecm
(cd dist-ecm && sha256sum -c SHA256SUMS)
```

The build preserves the upstream bootloader and OpenSBI, takes the upstream DTB and adds only USB nodes, and leaves the stock SPI NOR transfer mode unchanged. It compiles the MUSB device controller, ConfigFS and ACM into Linux. The RV32 Svpbmt option is disabled because the tested board stalled at PLIC MMIO initialization with it enabled. The root filesystem adds an ACM getty without replacing the existing UART getty. Both profiles skip the redundant overlay mount when the root is already an overlay. If JFFS2 cannot be mounted, boot continues without automatically erasing that partition.
