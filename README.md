# YuzukiNeko Linux USB Console

Rebuild the official RV32 Buildroot SPI NOR image for the YuzukiNeko F101S3 (16 MiB RAM, 16 MiB NOR) with an experimental USB-C serial login. This repo contains the build method, not a firmware binary.

## Build

On Linux, install `curl`, Python 3, GNU coreutils, and SquashFS tools (tested with 4.7.5), then run:

```sh
sh build.sh
cd dist && sha256sum -c *.img.sha256
```

The script checks the exact upstream image hash, adds the CDC ACM initialization and a BusyBox getty on `ttyGS0`, rebuilds only SquashFS, and verifies the generated 16 MiB image. The bootloader, device tree, OpenSBI, kernel, JFFS2 region, and original UART1 login configuration are unchanged. No network gadget, SSH server, or ADB is added.

## Flash and diagnose

Use a data cable and hold FEL while reconnecting. Follow the [board author's SPI NOR flashing and full readback procedure](https://yuzukihd.github.io/YuzukiNeko/dev/linux/linux-prebuilt/). Use the generated image, not an SD-card writer. Back up any firmware or data you need first; full-image flashing replaces the entire NOR, including the overlay.

The image was flashed and read back successfully on one board. **USB CDC ACM did not enumerate after reset, and Linux boot and USB login have not yet been confirmed on hardware.** Use the physical UART1 console to diagnose boot first. With USB-C up and the component side facing you, use the right-side header: hole 2 is GND, 10 is PB0/TX, and 11 is PB1/RX. Use 3.3 V TTL with crossed TX/RX, no VCC connection, and 115200 baud, 8N1, no flow control.

If the board boots through UART1, check the MUSB role, the ConfigFS gadget and whether `/dev/ttyGS0` appeared. The intended USB console inherits the upstream empty root password; use this image only on a trusted development setup.

[Upstream USB gadget reference](https://yuzukihd.github.io/YuzukiNeko/dev/linux/apps/linux-commands/#usb-gadget-recipe)
