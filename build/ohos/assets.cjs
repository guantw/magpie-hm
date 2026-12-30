// Stage the HAP's embedded UI without changing the shared core scripts.
const fs = require("node:fs");
const path = require("node:path");
const work = path.resolve(process.argv[2]);
const assets = path.resolve("internal/gui/assets");

function patch(file, edits) {
  let js = fs.readFileSync(path.join(assets, file), "utf8");
  for (const [before, after] of edits) {
    const parts = js.split(before);
    if (parts.length !== 2) throw new Error(`Expected one match in ${file}: ${before}`);
    js = parts.join(after);
  }
  return js;
}

const js = patch("app.js", [
  ["if (whatsNewAsked ||", "if (window.bootPrefs?.bundleManager || whatsNewAsked ||"],
  ['$("#traySegs").parentElement.hidden = $("#loginSegs").parentElement.hidden = web;',
    `$("#loginSegs").parentElement.hidden = web;
  if (window.bootPrefs?.nativeWindow) {
    $("#traySegs").parentElement.classList.remove("app-only");
    $("#gatewayPauseRow").classList.remove("app-only");
  }
  $("#traySegs").parentElement.hidden = web && !window.bootPrefs?.nativeWindow;`],
]);

// The HNP supplies Bun. A failed version probe cannot trigger a download.
const plugins = patch("plugins.js", [
  ['if (op === "move") b.classList.add("move");',
    `if (op === "move") b.classList.add("move");
      const download = !mine?.bun && mine?.bunVersion !== "";`],
  ['mine?.bun ? t("Installing…") : t("Getting Bun…")', 'download ? t("Getting Bun…") : t("Installing…")'],
  ["if (!mine?.bun) b.title", "if (download) b.title"],
]);

// Installed replaces the list on each draw, including the empty state.
const installed = patch("plugininstalled.js", [
  ["if (!es.length) {",
    `if (!mine.bun && mine.bunVersion === "") out.push(el("p", "pm-empty", "Bun · " + t("Unavailable")));
  if (!es.length) {`],
]);

// Wrap only the desktop update controls, keeping upstream rows intact.
const first = [...js.matchAll(/^  (?:const \w+ = )?renderUpdate\(row\(t\("Version"\), "", s\.version\)\);$/gm)];
const last = [...js.matchAll(/^  modDraw\("renderUpdateMirror", .*\);$/gm)];
if (first.length !== 1 || last.length !== 1 || last[0].index <= first[0].index) {
  throw new Error("Check the boundaries of the desktop update controls in app.js");
}
const start = first[0].index;
const end = last[0].index + last[0][0].length;
const controls = js.slice(start, end).replace(/^/gm, "  ");
// Only the staged manifest is versioned. The gateway, the HNP path and
// the launcher read that same manifest later in build.sh.
let details = "";
if (process.env.OHOS_BUILD) {
  const { version, code, channel, date, upstream } = JSON.parse(process.env.OHOS_BUILD);
  if (!/^0\.1\.\d+\.\d+$/.test(version) || !Number.isInteger(code) || code < 1 || code > 2147483647 ||
      !["Nightly", "Weekly", "Release"].includes(channel) || !/^\d{4}-\d{2}-\d{2}$/.test(date) ||
      !/^[0-9a-f]{40}$/.test(upstream)) throw new Error("Invalid HarmonyOS build metadata");
  const manifest = path.join(work, "project/AppScope/app.json5");
  const data = JSON.parse(fs.readFileSync(manifest, "utf8"));
  Object.assign(data.app, { versionName: version, versionCode: code });
  fs.writeFileSync(manifest, JSON.stringify(data, null, 2) + "\n");
  details = `
    const labels = {
      zh: ["构建日期", "构建编号"], "zh-TW": ["建置日期", "建置編號"],
      ja: ["ビルド日", "ビルド番号"], de: ["Build-Datum", "Build-Nummer"],
      ko: ["빌드 날짜", "빌드 번호"]
    }[locale];
    if (labels) Object.assign(I18N[locale], { "Build date": labels[0], "Build number": labels[1] });
    row(t("Update channel"), "", "${channel}");
    row(t("Build date"), "", "${date}");
    row(t("Upstream"), "", "${upstream.slice(0, 12)}");
    row(t("Build number"), "", "${code}");`;
}
const app = js.slice(0, start) + `  const manager = window.bootPrefs?.bundleManager;
  if (manager) {
    row(t("Version"), updateStuck({ packaged: { manager } }), s.version);${details}
  } else {
${controls}
  }` + js.slice(end);
const replacements = {};
for (const [file, code] of Object.entries({ "app.js": app, "plugins.js": plugins, "plugininstalled.js": installed })) {
  const output = path.join(work, file);
  fs.writeFileSync(output, code);
  replacements[path.join(assets, file)] = output;
}
fs.writeFileSync(path.join(work, "overlay.json"), JSON.stringify({ Replace: replacements }));
