// The signed app leaves updates to HarmonyOS. Wrap just the desktop
// update controls in the HAP's embedded UI, keeping upstream rows intact.
const fs = require("node:fs");
const path = require("node:path");
const source = path.resolve("internal/gui/assets/app.js");
const work = path.resolve(process.argv[2]);
const output = path.join(work, "app.js");
const js = fs.readFileSync(source, "utf8");
const first = [...js.matchAll(/^  renderUpdate\(row\(t\("Version"\), "", s\.version\)\);$/gm)];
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
fs.writeFileSync(output, js.slice(0, start) + `  const manager = window.bootPrefs?.bundleManager;
  if (manager) {
    row(t("Version"), updateStuck({ packaged: { manager } }), s.version);${details}
  } else {
${controls}
  }` + js.slice(end));
fs.writeFileSync(path.join(process.argv[2], "overlay.json"), JSON.stringify({ Replace: { [source]: output } }));
