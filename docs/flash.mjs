import { FEL_USB, F101Nor, NOR_SIZE } from "./fel.mjs";

const byId = (id) => document.getElementById(id);
const connect = byId("connect-board");
const write = byId("write-board");
const files = byId("flash-files");
const manual = byId("flash-manual");
const releaseStatus = byId("release-status");
const image = byId("flash-image");
const checksums = byId("flash-checksums");
const verify = byId("flash-verify");
const reset = byId("flash-reset");
const confirm = byId("flash-confirm");
const status = byId("flash-status");
const progress = byId("flash-progress");
const supported = window.isSecureContext && navigator.usb && crypto.subtle;
const releaseImage = "YuzukiNeko-F101S3-RV32-USB.img";
const releaseRoot = "https://github.com/lsongdev/yuzukineko-linux/releases/download/";
const releaseAPI = "https://api.github.com/repos/lsongdev/yuzukineko-linux/releases/latest";
const tagPattern = /^v[0-9]+(?:\.[0-9]+){2}(?:[-.][a-z0-9.]+)?$/i;
let hostedRelease;
let board;
let device;
let busy = false;
let writing = false;

function render() {
  connect.disabled = !supported || busy || Boolean(board);
  files.disabled = !board || busy;
  const sourceReady = manual.open ? image.files.length && checksums.files.length : hostedRelease;
  write.disabled = !board || busy || !sourceReady || !confirm.checked;
}

async function showReleaseDownloads() {
  const response = await fetch(releaseAPI, {
    credentials: "omit",
    signal: AbortSignal.timeout(8000),
  });
  if (!response.ok) return;
  const release = await response.json();
  if (!Array.isArray(release.assets) || !tagPattern.test(release.tag_name)) return;
  const prefix = releaseRoot + encodeURIComponent(release.tag_name) + "/";
  const downloads = [[releaseImage, release.tag_name + " image"], ["SHA256SUMS", "SHA256SUMS"]];
  const links = [];
  for (const [name, label] of downloads) {
    const asset = release.assets.find(file => file.name === name);
    if (asset?.browser_download_url !== prefix + name) return;
    const link = document.createElement("a");
    link.href = asset.browser_download_url;
    link.textContent = label;
    links.push(link);
  }
  byId("release-downloads").replaceChildren(links[0], " · ", links[1]);
}

async function loadHostedRelease() {
  const response = await fetch("./firmware/latest.json", { cache: "no-cache", signal: AbortSignal.timeout(8000) });
  if (!response.ok) throw new Error("Release index unavailable.");
  const { tag } = await response.json();
  if (typeof tag !== "string" || !tagPattern.test(tag)) throw new Error("Invalid release index.");
  hostedRelease = tag;
  releaseStatus.textContent = `GitHub Release ${tag} · downloads when you flash`;
  render();
}

async function downloadRelease(tag) {
  const base = "./firmware/" + encodeURIComponent(tag) + "/";
  const signal = AbortSignal.timeout(120000);
  const download = async (name) => {
    const response = await fetch(base + name, { signal });
    if (!response.ok) throw new Error(`Could not download ${name}. Retry or choose local files.`);
    return new File([await response.blob()], name);
  };
  return Promise.all([download(releaseImage), download("SHA256SUMS")]);
}

async function releaseBytes(file, manifest) {
  if (file.name !== releaseImage || file.size !== NOR_SIZE) {
    throw new Error(`Choose the 16 MiB release file named ${releaseImage}.`);
  }
  if (manifest.size > 64 * 1024) throw new Error("The checksum manifest is too large.");
  const matches = (await manifest.text()).split(/\r?\n/)
    .map(line => /^([0-9a-f]{64})[ \t]+\*?(.+)$/i.exec(line))
    .filter(entry => entry?.[2] === file.name);
  if (matches.length !== 1) throw new Error("SHA256SUMS must contain exactly one entry for this image.");
  const bytes = new Uint8Array(await file.arrayBuffer());
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
  const hash = Array.from(digest, byte => byte.toString(16).padStart(2, "0")).join("");
  if (hash !== matches[0][1].toLowerCase()) throw new Error("The image SHA-256 does not match SHA256SUMS.");
  return bytes;
}

async function closeBoard() {
  const old = board;
  board = undefined;
  device = undefined;
  confirm.checked = false;
  await old?.close().catch(() => {});
}

if (supported) {
  status.textContent = "Connect the board in FEL mode to identify its chip and flash.";
  navigator.usb.addEventListener("disconnect", event => {
    if (event.device !== device) return;
    if (!busy) {
      void closeBoard();
      status.textContent = "Board disconnected. Reconnect in FEL mode to start again.";
      render();
    }
    // An active USB operation reports its own failure.
  });
} else {
  status.textContent = "WebUSB is unavailable here. Open this HTTPS page in desktop Chrome or Edge, or use command-line xfel.";
}

connect.addEventListener("click", async () => {
  busy = true;
  progress.hidden = true;
  render();
  try {
    device = await navigator.usb.requestDevice({ filters: [FEL_USB] });
    board = new F101Nor(device);
    status.textContent = "Checking F101 and SPI NOR…";
    const jedec = await board.connect();
    status.textContent = `F101 detected. 16 MiB SPI NOR (JEDEC ${jedec}) and sample read verified.`;
  } catch (error) {
    await closeBoard();
    status.textContent = error.name === "NotFoundError" ? "No FEL device selected." : error.message;
  } finally {
    busy = false;
    render();
  }
});

files.addEventListener("change", event => {
  if (event.target === image || event.target === checksums) confirm.checked = false;
  render();
});

manual.addEventListener("toggle", () => {
  if (!busy) confirm.checked = false;
  render();
});

function preventExit(event) {
  event.preventDefault();
  event.returnValue = "";
}

write.addEventListener("click", async () => {
  if (write.disabled) return;
  const target = board;
  const source = manual.open ? [image.files[0], checksums.files[0]] : hostedRelease;
  const verifyWrite = verify.checked;
  const resetAfterWrite = reset.checked;
  busy = true;
  progress.hidden = true;
  render();
  try {
    if (typeof source === "string") status.textContent = `Downloading ${source}…`;
    const [firmware, manifest] = typeof source === "string" ? await downloadRelease(source) : source;
    status.textContent = "Checking image SHA-256…";
    const bytes = await releaseBytes(firmware, manifest);
    writing = true;
    window.addEventListener("beforeunload", preventExit);
    progress.value = 0;
    progress.hidden = false;
    const phases = { Erasing: 0, Writing: 1, Verifying: 2 };
    let last = "";
    await target.flash(bytes, (phase, count) => {
      const percent = Math.floor(count * 100 / NOR_SIZE);
      progress.value = (phases[phase] * 100 + percent) / (verifyWrite ? 3 : 2);
      const message = `${phase}… ${percent}%`;
      if (message !== last) status.textContent = last = message;
    }, { verify: verifyWrite });
    const result = verifyWrite ? "Flashed. Full readback matched." : "Flashed. Readback skipped.";
    if (resetAfterWrite) {
      status.textContent = `${result} Sending reset…`;
      try {
        await target.reset(navigator.usb);
        status.textContent = `${result} Reset sent.`;
      } catch (error) {
        status.textContent = `${result} Reset could not be confirmed. Unplug and reconnect without holding FEL. ${error.message}`;
      }
    } else {
      status.textContent = `${result} Unplug and reconnect without holding FEL to boot.`;
    }
    await closeBoard();
  } catch (error) {
    if (writing) {
      await closeBoard();
      status.textContent = `Flash incomplete or unverified. Reconnect in FEL mode before retrying. ${error.message}`;
    } else {
      status.textContent = error.message;
    }
  } finally {
    writing = false;
    busy = false;
    window.removeEventListener("beforeunload", preventExit);
    render();
  }
});

render();
void showReleaseDownloads().catch(() => {});
void loadHostedRelease().catch(() => {
  releaseStatus.textContent = "Online firmware unavailable. Choose local files below.";
});
