// F101 FEL and SPI command protocol based on xboot/xfel (MIT, see xfel-LICENSE.txt).
import spiHelper from "./f101-spi.mjs";

export const FEL_USB = { vendorId: 0x1f3a, productId: 0xefe8 };
export const NOR_SIZE = 16 * 1024 * 1024;
const SPI = 0x28000, COMMAND = 0x29000, BUFFER = 0x2a000, CHUNK = 8192;
const END = 0, INIT = 1, SELECT = 2, DESELECT = 3, FAST = 4, TX = 5, RX = 6, WAIT = 7;
// xfel F101 payload_write32 with the watchdog register and reset value appended.
const RESET = Uint8Array.of(
  0x37, 0x03, 0x40, 0x00, 0x73, 0x20, 0x03, 0x7c, 0x0f, 0x10, 0x00, 0x00,
  0x09, 0xa0, 0x97, 0x02, 0x00, 0x00, 0x93, 0x82, 0xe2, 0x01, 0x83, 0xa2,
  0x02, 0x00, 0x17, 0x03, 0x00, 0x00, 0x13, 0x03, 0x63, 0x01, 0x03, 0x23,
  0x03, 0x00, 0x23, 0xa0, 0x62, 0x00, 0x82, 0x80,
  0xa8, 0x00, 0x05, 0x02, 0x01, 0x00, 0xaa, 0x16,
);
const ascii = (bytes) => String.fromCharCode(...bytes);
const le = (word) => [word & 255, (word >>> 8) & 255, (word >>> 16) & 255, word >>> 24];
const spiAddress = (op, address) => [op, (address >>> 16) & 255, (address >>> 8) & 255, address & 255];
const transfer = (...bytes) => [SELECT, FAST, bytes.length, ...bytes, DESELECT];
const writeEnable = transfer(0x06);
const waitReady = [SELECT, WAIT, DESELECT];

async function deadline(operation) {
  let timer;
  try {
    return await Promise.race([operation, new Promise((_, reject) => {
      timer = setTimeout(() => reject(new Error("USB transfer timed out. Reconnect in FEL mode.")), 15000);
    })]);
  } finally {
    clearTimeout(timer);
  }
}

export class F101Nor {
  #device;
  #in;
  #out;
  #geometry;
  #scratchpad;

  constructor(device) {
    this.#device = device;
  }

  async close() {
    if (this.#device.opened) await deadline(this.#device.close());
  }

  async connect() {
    const device = this.#device;
    if (device.vendorId !== FEL_USB.vendorId || device.productId !== FEL_USB.productId) {
      throw new Error("Select an Allwinner FEL device.");
    }
    await deadline(device.open());
    if (!device.configuration) await deadline(device.selectConfiguration(1));
    const iface = device.configuration.interfaces.find(item => item.interfaceNumber === 0);
    const endpoints = iface?.alternate.endpoints ?? [];
    this.#in = endpoints.find(ep => ep.direction === "in" && ep.type === "bulk")?.endpointNumber;
    this.#out = endpoints.find(ep => ep.direction === "out" && ep.type === "bulk")?.endpointNumber;
    if (!this.#in || !this.#out) throw new Error("FEL bulk endpoints are missing.");
    await deadline(device.claimInterface(0));

    await this.#request(1);
    const version = await this.#receive(32);
    await this.#receive(8); // FEL status frame, consumed by xfel after each request.
    if (ascii(version.subarray(0, 8)) !== "AWUSBFEX") throw new Error("Unrecognized FEL response.");
    const id = new DataView(version.buffer).getUint32(8, true);
    if (id !== 0x00193700) throw new Error(`Unsupported chip ID 0x${id.toString(16)}.`);

    this.#scratchpad = new DataView(version.buffer).getUint32(20, true);
    await this.#writeRam(SPI, spiHelper);
    await this.#run([INIT, END]);
    const [manufacturer, type, density] = await this.#spiRead([0x9f], 3);
    if (manufacturer === 0 || manufacturer === 255) throw new Error("SPI NOR did not respond.");
    this.#geometry = await this.#probeGeometry((manufacturer << 16) | (type << 8) | density);
    // Exercise the read path before offering any destructive action.
    await this.#readNor(0, 256);
    return ((manufacturer << 16) | (type << 8) | density).toString(16).padStart(6, "0");
  }

  async #sendBulk(bytes) {
    const result = await deadline(this.#device.transferOut(this.#out, bytes));
    if (result.status !== "ok" || result.bytesWritten !== bytes.length) throw new Error("Incomplete USB write.");
  }

  async #readBulk(length) {
    const bytes = new Uint8Array(length);
    for (let offset = 0; offset < length;) {
      const { status, data } = await deadline(this.#device.transferIn(this.#in, length - offset));
      if (status !== "ok" || !data?.byteLength) throw new Error("Incomplete USB read.");
      bytes.set(new Uint8Array(data.buffer, data.byteOffset, data.byteLength), offset);
      offset += data.byteLength;
    }
    return bytes;
  }

  async #header(op, length) {
    const packet = new Uint8Array(32);
    packet.set([65, 87, 85, 67]); // AWUC
    const view = new DataView(packet.buffer);
    view.setUint32(8, length, true);
    view.setUint32(12, 0x0c000000, true);
    view.setUint16(16, op, true);
    view.setUint32(18, length, true);
    await this.#sendBulk(packet);
  }

  async #ack() {
    const bytes = await this.#readBulk(13);
    if (ascii(bytes.subarray(0, 5)) !== "AWUS\0") throw new Error("FEL USB acknowledgement is invalid.");
  }

  async #send(bytes) {
    await this.#header(0x12, bytes.length);
    await this.#sendBulk(bytes);
    await this.#ack();
  }

  async #receive(length) {
    await this.#header(0x11, length);
    const data = await this.#readBulk(length);
    await this.#ack();
    return data;
  }

  #request(op, address = 0, length = 0) {
    return this.#send(Uint8Array.of(...le(op), ...le(address), ...le(length), 0, 0, 0, 0));
  }

  async #writeRam(address, bytes) {
    await this.#request(0x101, address, bytes.length);
    await this.#send(bytes);
    await this.#receive(8);
  }

  async #run(commands) {
    if (commands.length > 4096) throw new Error("SPI command buffer overflow.");
    await this.#writeRam(COMMAND, Uint8Array.from(commands));
    await this.#request(0x102, SPI);
    await this.#receive(8);
  }

  async #spiRead(command, length) {
    await this.#run([SELECT, FAST, command.length, ...command,
      RX, ...le(BUFFER), ...le(length), DESELECT, END]);
    await this.#request(0x103, BUFFER, length);
    const result = await this.#receive(length);
    await this.#receive(8);
    return result;
  }

  #readNor(address, length) {
    return this.#spiRead(spiAddress(0x03, address), length);
  }

  async #probeGeometry(jedec) {
    const sfdp = (address, count) => this.#spiRead([...spiAddress(0x5a, address), 0], count);
    const header = await sfdp(0, 8);
    if (ascii(header.subarray(0, 4)) !== "SFDP") {
      if (jedec === 0xefc018) return { erase: 0xd8, sectorSize: 65536, pageSize: 256 };
      throw new Error("Unrecognized SPI NOR geometry.");
    }
    if (header[5] !== 1 || header[6] >= 32) throw new Error("Unsupported SFDP header.");
    const parameters = await sfdp(8, (header[6] + 1) * 8);
    let table;
    let revision = -1;
    for (let i = 0; i < parameters.length; i += 8) {
      if (parameters[i] === 0 && parameters[i + 7] === 255 &&
          parameters[i + 2] === 1 && parameters[i + 3] >= 9 && parameters[i + 1] > revision) {
        revision = parameters[i + 1];
        const address = parameters[i + 4] | parameters[i + 5] << 8 | parameters[i + 6] << 16;
        table = await sfdp(address, Math.min(11, parameters[i + 3]) * 4);
      }
    }
    if (!table) throw new Error("SFDP basic parameter table is missing.");
    const view = new DataView(table.buffer);
    const density = view.getUint32(4, true);
    const size = density >= 0x80000000 ? 2 ** (density - 0x80000000 - 3) : (density + 1) / 8;
    const addressMode = (view.getUint32(0, true) >>> 17) & 3;
    if (size !== NOR_SIZE || addressMode > 1) throw new Error("Expected 16 MiB NOR with three-byte addressing.");
    const eraseTypes = [28, 30, 32, 34]
      .map(i => ({ sectorSize: 2 ** table[i], erase: table[i + 1] }))
      .filter(mode => [4096, 32768, 65536].includes(mode.sectorSize) && mode.erase > 0 && mode.erase < 255)
      .sort((a, b) => b.sectorSize - a.sectorSize);
    const pageSize = revision >= 5 && table.length >= 44 ? 2 ** ((table[40] >>> 4) & 15) : 64;
    if (!eraseTypes.length || ![64, 128, 256, 512].includes(pageSize)) {
      throw new Error("Unsupported SPI NOR erase or page geometry.");
    }
    return { ...eraseTypes[0], pageSize };
  }

  async reset(usb) {
    if (!this.#geometry || this.#scratchpad !== 0x20000) throw new Error("Unexpected F101 reset address.");
    await this.#writeRam(this.#scratchpad, RESET);
    const listener = new AbortController();
    let disconnected = false;
    usb.addEventListener("disconnect", event => {
      if (event.device === this.#device) disconnected = true;
    }, { signal: listener.signal });
    try {
      // USB can disconnect after the ROM receives EXEC and before it sends status.
      const command = Uint8Array.of(...le(0x102), ...le(this.#scratchpad), ...le(0), ...le(0));
      await this.#header(0x12, command.length);
      await this.#sendBulk(command);
      try {
        await this.#ack();
        await this.#receive(8);
      } catch (error) {
        // Give the USB disconnect event time to arrive independently of the failed transfer.
        if (!disconnected) await new Promise(resolve => setTimeout(resolve, 500));
        if (!disconnected) throw error;
      }
    } finally {
      listener.abort();
    }
  }

  async flash(image, progress, { verify = true } = {}) {
    if (!this.#geometry || image.byteLength !== NOR_SIZE) throw new Error("A verified 16 MiB target and image are required.");
    const { erase, sectorSize, pageSize } = this.#geometry;
    // Do not unlock a protected chip or write nonvolatile status registers.
    const [status] = await this.#spiRead([0x05], 1);
    if (status & 0x1d) throw new Error("The NOR is busy or protected.");
    for (let address = 0; address < NOR_SIZE; address += sectorSize) {
      await this.#run([...writeEnable, ...transfer(...spiAddress(erase, address)), ...waitReady, END]);
      progress("Erasing", address + sectorSize);
    }

    const batch = Math.floor(CHUNK / (pageSize + 4)) * pageSize;
    for (let address = 0; address < NOR_SIZE; address += batch) {
      const data = [];
      const commands = [];
      const end = Math.min(address + batch, NOR_SIZE);
      for (let page = address; page < end; page += pageSize) {
        const bytes = image.subarray(page, page + pageSize);
        if (bytes.every(byte => byte === 255)) continue;
        commands.push(...writeEnable, SELECT, TX, ...le(BUFFER + data.length),
          ...le(pageSize + 4), DESELECT, ...waitReady);
        data.push(...spiAddress(0x02, page), ...bytes);
      }
      if (data.length) {
        await this.#writeRam(BUFFER, Uint8Array.from(data));
        await this.#run([...commands, END]);
      }
      progress("Writing", end);
    }

    if (!verify) return;

    for (let address = 0; address < NOR_SIZE; address += CHUNK) {
      const actual = await this.#readNor(address, CHUNK);
      const mismatch = actual.findIndex((byte, i) => byte !== image[address + i]);
      if (mismatch !== -1) throw new Error(`Readback mismatch at 0x${(address + mismatch).toString(16)}.`);
      progress("Verifying", address + CHUNK);
    }
  }
}
