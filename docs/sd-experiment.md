# Experimental microSD support

The default NOR image does not enable MMC. The files in this experiment
are not included in the release. Do not load the experimental module into
a release kernel: it needs matching kernel configuration and module symbols.

On a YuzukiNeko V1.4 with an F101S3, the experimental descriptor-cache fix
allowed an SDHC card to enumerate, both partitions to be read and a FAT16
partition to be mounted read-only. Read/write mounting was observed, but
file persistence was not verified. A card present at boot coincided with
intermittent login stalls; a no-card boot restored both consoles. Neither
the cause of the login stalls nor SD writes are considered resolved.

## Build the driver

1. Use YuzukiHD's Linux commit `19af183557d96c176fa37cbb3788a089c1129dfd`
   and the Xuantie RV32 toolchain. Start with this project's kernel config
   and merge `kernel/usb.fragment`, `kernel/ecm.fragment`, then
   `kernel/sd.fragment` in that order. Run `olddefconfig`, then build that
   kernel and its modules so that its output contains `Module.symvers`.
2. Build the patched replacement module from a clean copy of the pinned
   upstream driver:

   ```sh
   CROSS_COMPILE=/path/to/bin/riscv64-unknown-linux-gnu- \
     make sd-experiment KERNEL_SRC=/path/to/linux KERNEL_OUT=/path/to/output
   ```

   The result is `dist/sd-experiment/sunxi-mmc.ko`, not a flash image.
   Use it only with the kernel and MMC modules it was built against.
3. For a board DT compiled from the upstream DTS source, apply the SD
   node settings in `kernel/sd.dtsi` after the board DTS. The same settings
   must be merged separately if deriving a DTB from the stock NOR image.
   Keep the F101S3 16 MiB memory range and the existing USB and SPI NOR
   nodes of the proven bootable DTB.

The patch uses explicit DMA ownership transitions for the descriptor page
on F101 RV32 kernels without Svpbmt. It retains the normal coherent path
on other platforms. The repo version drops the temporary RAM trace used in
the device investigation. Begin board testing with raw reads and a read-only
mount; no script here auto-mounts or writes an SD card.
