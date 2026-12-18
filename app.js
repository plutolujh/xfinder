/* xfinder file workspace. Web prototype of the path-first dual pane. */

const $ = (sel) => document.querySelector(sel);
const app = () => document.getElementById("app");

const TOOL_IDS = ["back", "forward", "up", "refresh", "view", "iconSize", "share", "tags", "actions", "search", "copyPath", "copyTo", "moveTo", "newFolder", "newFile", "hidden", "inspector"];
const DEFAULT_TOOLS = ["back", "forward", "up", "refresh", "sep", "view", "iconSize", "flex", "share", "tags", "actions", "search", "copyPath", "copyTo", "moveTo", "newFolder", "newFile", "hidden", "inspector"];

const state = {
  boot: null,
  theme: "system",
  panes: [],
  paneCount: 2,
  active: 0,
  mobilePane: 0,
  lastOther: 1,
  sidebar: true,
  drawer: false,
  pathBar: true,
  statusBar: true,
  toolbarOn: true,
  toolbarMode: "icon",
  toolbarItems: DEFAULT_TOOLS.slice(),
  iconSize: 18,
  textSize: 13,
  pathColumn: false,
  selectionMode: false,
  inspector: false,
  cut: null,
  clip: null,
  menu: null,
  popover: null,
  dialog: null,
  toast: null,
  customize: false,
  note: true,
  narrow: false,
  focus: null,
};

function esc(value) {
  return String(value ?? "").replace(/[&<>"']/g, (ch) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
  }[ch]));
}
function enc(value) { return encodeURIComponent(value ?? ""); }
function dec(value) { return decodeURIComponent(value || ""); }

function icon(name) {
  const paths = {
    folder: '<path d="M2 4.5h4l1.2 1.4H14v7.2H2z" fill="currentColor" fill-opacity=".16" stroke="currentColor"/>',
    file: '<path d="M4 2.2h5.2L12.8 6v7.8H4z" fill="currentColor" fill-opacity=".08" stroke="currentColor"/><path d="M9.2 2.4V6H12.6"/>',
    back: '<path d="M10 3.2 5.2 8 10 12.8"/>',
    forward: '<path d="M6 3.2 10.8 8 6 12.8"/>',
    up: '<path d="M8 12.5V3.8M4.6 6.8 8 3.4l3.4 3.4"/>',
    refresh: '<path d="M13 8a5 5 0 1 1-1.4-3.4"/><path d="M13 2.8V6H9.8"/>',
    share: '<circle cx="4" cy="8" r="1.5"/><circle cx="11.5" cy="4" r="1.5"/><circle cx="11.5" cy="12" r="1.5"/><path d="m5.3 7.2 4.9-2.5M5.3 8.8l4.9 2.5"/>',
    tag: '<path d="M2.6 3.2h5.1l5.7 5.7-4.5 4.5-5.7-5.7V3.2z"/><circle cx="5.2" cy="5.8" r=".8"/>',
    gear: '<circle cx="8" cy="8" r="2.3"/><path d="M8 2.5v1.2M8 12.3v1.2M2.5 8h1.2M12.3 8h1.2M4.1 4.1l.8.8M11.1 11.1l.8.8M11.9 4.1l-.8.8M4.9 11.1l-.8.8"/>',
    copy: '<rect x="5.2" y="5.2" width="7.2" height="7.2" rx="1.2"/><path d="M3.6 10.6V3.8h6.8"/>',
    move: '<path d="M3 8h10M9.2 4.8 12.4 8 9.2 11.2"/>',
    plus: '<path d="M8 3.2v9.6M3.2 8h9.6"/>',
    eye: '<path d="M1.6 8S4 4.2 8 4.2 14.4 8 14.4 8 12 11.8 8 11.8 1.6 8 1.6 8z"/><circle cx="8" cy="8" r="1.6"/>',
    info: '<circle cx="8" cy="8" r="5.4"/><path d="M8 7.2V11.2M8 5.1h.01"/>',
    chev: '<path d="M6 4.2 9.6 8 6 11.8"/>',
    search: '<circle cx="7" cy="7" r="3.4"/><path d="M9.6 9.6 13 13"/>',
    sidebar: '<rect x="2.2" y="2.6" width="11.6" height="10.8" rx="1.2"/><path d="M6.2 2.8v10.4"/>',
    check: '<path d="M3.2 8.2 6.4 11.2 12.8 4.6"/>',
    close: '<path d="M4 4l8 8M12 4 4 12"/>',
    list: '<path d="M3 4.2h10M3 8h10M3 11.8h10"/>',
    icons: '<rect x="2.4" y="2.4" width="4.4" height="4.4" rx=".6"/><rect x="9.2" y="2.4" width="4.4" height="4.4" rx=".6"/><rect x="2.4" y="9.2" width="4.4" height="4.4" rx=".6"/><rect x="9.2" y="9.2" width="4.4" height="4.4" rx=".6"/>',
    columns: '<path d="M3 2.8h3.2v10.4H3zM6.6 2.8h3.2v10.4H6.6zM10.2 2.8H13v10.4h-2.8z"/>',
    gallery: '<rect x="2.2" y="3" width="11.6" height="8.2" rx="1"/><circle cx="6" cy="6.2" r="1.1"/><path d="M3.2 10.2 6.4 7.6l2 1.8 1.4-1.2 2.8 2"/>',
    drive: '<rect x="2.4" y="3" width="11.2" height="7.2" rx="1.2"/><path d="M6 12.6h4"/>',
    star: '<path d="M8 2.6 9.4 6h3.6L10.4 8.2l1 3.6L8 9.6 4.6 11.8l1-3.6L3 6h3.6z"/>',
  };
  return `<svg class="glyph" viewBox="0 0 16 16" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${paths[name] || paths.file}</svg>`;
}

function formatFree(n) {
  if (Number(n) > 100 * 1024 ** 4) return "充足";
  return formatBytes(n);
}

function formatBytes(n) {
  const value = Number(n) || 0;
  if (value < 1024) return value + " B";
  const units = ["KB", "MB", "GB", "TB", "PB"];
  let size = value;
  let i = -1;
  do { size /= 1024; i += 1; } while (size >= 1024 && i < units.length - 1);
  return (size >= 10 ? size.toFixed(0) : size.toFixed(1)) + " " + units[i];
}

function formatDate(stamp) {
  if (!stamp) return "";
  const date = new Date(stamp * 1000);
  const now = new Date();
  const sameDay = date.toDateString() === now.toDateString();
  const yest = new Date(now);
  yest.setDate(now.getDate() - 1);
  const hm = date.toLocaleTimeString("zh-CN", { hour: "2-digit", minute: "2-digit", hour12: false });
  if (sameDay) return "今天 " + hm;
  if (date.toDateString() === yest.toDateString()) return "昨天 " + hm;
  if (date.getFullYear() === now.getFullYear()) return (date.getMonth() + 1) + "月" + date.getDate() + "日 " + hm;
  return date.getFullYear() + "年" + (date.getMonth() + 1) + "月" + date.getDate() + "日";
}

function parentPath(path) {
  if (!path || path === "/") return "/";
  const cut = path.replace(/\/+$/, "").lastIndexOf("/");
  return cut <= 0 ? "/" : path.slice(0, cut);
}
function baseName(path) {
  if (!path || path === "/") return "电脑";
  return path.replace(/\/+$/, "").split("/").pop();
}
function splitPosix(path) {
  const parts = String(path || "").split("/").filter(Boolean);
  if (parts.length <= 2) return { start: path, end: "" };
  const end = "/" + parts.slice(-2).join("/");
  return { start: "/" + parts.slice(0, -2).join("/"), end };
}

async function copyText(text) {
  const inApp = typeof window.asteam !== "undefined" && typeof window.asteam.rpc === "function";
  if (inApp) {
    try {
      const raw = window.asteam.rpc(JSON.stringify({ method: "device.writeClipboard", params: { text } }));
      const parsed = JSON.parse(raw);
      if (!parsed.error) return true;
    } catch (err) { /* fall through */ }
  }
  try {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      await navigator.clipboard.writeText(text);
      return true;
    }
  } catch (err) { /* fall through */ }
  const area = document.createElement("textarea");
  area.value = text;
  area.setAttribute("readonly", "");
  area.style.position = "fixed";
  area.style.left = "-9999px";
  document.body.appendChild(area);
  area.select();
  let ok = false;
  try { ok = document.execCommand("copy"); } catch (err) { ok = false; }
  area.remove();
  return ok;
}

async function api(url, body, signal) {
  const opts = body ? { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body), signal } : { signal };
  const res = await fetch(url, opts);
  const data = await res.json().catch(() => ({ error: "响应无法读取" }));
  data._status = res.status;
  return data;
}

function toast(text) {
  state.toast = text;
  scheduleRender();
  clearTimeout(toast._t);
  toast._t = setTimeout(() => {
    state.toast = null;
    scheduleRender();
  }, 1800);
}

function loadPrefs() {
  try {
    const raw = localStorage.getItem("alongside.workspace");
    return raw ? JSON.parse(raw) : null;
  } catch (err) {
    return null;
  }
}

function saveWorkspace() {
  const data = {
    paneCount: state.paneCount,
    active: state.active,
    panes: state.panes.slice(0, 3).map((pane) => ({
      path: pane.path,
      view: pane.view,
      showHidden: pane.showHidden,
      sortKey: pane.sortKey,
      sortDir: pane.sortDir,
    })),
    iconSize: state.iconSize,
    textSize: state.textSize,
    pathColumn: state.pathColumn,
    toolbarItems: state.toolbarItems,
    toolbarMode: state.toolbarMode,
    toolbarOn: state.toolbarOn,
    theme: state.theme,
    sidebar: state.sidebar,
    pathBar: state.pathBar,
    statusBar: state.statusBar,
    selectionMode: state.selectionMode,
  };
  localStorage.setItem("alongside.workspace", JSON.stringify(data));
}

function applyTheme() {
  const root = document.documentElement;
  root.dataset.theme = state.theme === "system" ? "" : state.theme;
  if (state.theme === "system") delete root.dataset.theme;
  root.style.setProperty("--text-size", state.textSize + "px");
  root.style.setProperty("--icon", state.iconSize + "px");
  root.style.setProperty("--tile", Math.max(72, state.iconSize * 3.4) + "px");
}

function makePane(path) {
  return {
    path,
    history: [path],
    hist: 0,
    entries: [],
    selected: [],
    anchor: null,
    sortKey: "name",
    sortDir: 1,
    showHidden: false,
    filter: "",
    view: "list",
    loading: false,
    error: null,
    meta: null,
    editing: false,
    editValue: "",
    suggest: [],
    suggestIndex: 0,
    cacheVersion: 0,
    visibleCacheKey: "",
    visibleCache: null,
    abort: null,
    filterTimer: null,
    pathExpanded: false,
    renaming: null,
    renameValue: "",
    search: null,
    pendingSelect: null,
  };
}

function visiblePanes() {
  return state.panes.slice(0, state.paneCount);
}

function activePane() { return state.panes[state.active]; }

function otherIndex() {
  if (state.paneCount < 2) return null;
  if (state.paneCount === 2) return state.active === 0 ? 1 : 0;
  if (state.lastOther != null && state.lastOther !== state.active && state.lastOther < state.paneCount) return state.lastOther;
  return (state.active + 1) % state.paneCount;
}

function setActive(index) {
  if (index === state.active) {
    state.mobilePane = index;
    return;
  }
  state.lastOther = state.active;
  state.active = index;
  state.mobilePane = index;
}

function leafOf(pane) {
  return (pane.meta && pane.meta.name) || baseName(pane.path);
}
function parentLabel(pane) {
  return (pane.meta && pane.meta.parent_name) || "";
}
function colliding(index) {
  const leaf = leafOf(state.panes[index]);
  return visiblePanes().some((pane, i) => i !== index && leafOf(pane) === leaf);
}

function sortedEntries(pane) {
  const cacheKey = [pane.cacheVersion, pane.filter, pane.showHidden, pane.sortKey, pane.sortDir, pane.search ? pane.search.query + ":" + pane.search.hits.length : ""].join("|");
  if (pane.visibleCacheKey === cacheKey && pane.visibleCache) return pane.visibleCache;
  let rows = pane.search ? pane.search.hits.slice() : pane.entries.slice();
  if (!pane.showHidden) rows = rows.filter((row) => !row.hidden);
  const q = pane.filter.trim().toLowerCase();
  if (q && !pane.search) rows = rows.filter((row) => row.name.toLowerCase().includes(q));
  const dir = pane.sortDir;
  rows.sort((a, b) => {
    if (!pane.search && a.is_dir !== b.is_dir) return a.is_dir ? -1 : 1;
    let cmp = 0;
    if (pane.sortKey === "size") cmp = (a.size || 0) - (b.size || 0);
    else if (pane.sortKey === "mtime") cmp = (a.mtime || 0) - (b.mtime || 0);
    else if (pane.sortKey === "kind") cmp = (a.kind || "").localeCompare(b.kind || "", "zh");
    else cmp = a.name.localeCompare(b.name, "zh", { numeric: true, sensitivity: "base" });
    return cmp * dir;
  });
  pane.visibleCacheKey = cacheKey;
  pane.visibleCache = rows;
  return rows;
}

function selectedEntries(pane) {
  const names = new Set(pane.selected);
  return sortedEntries(pane).filter((row) => names.has(row.name) || names.has(row.path));
}

function selectedPaths(index) {
  const pane = state.panes[index];
  const rows = pane.search ? pane.search.hits : pane.entries;
  const picked = new Set(pane.selected);
  return rows.filter((row) => picked.has(row.name) || picked.has(row.path)).map((row) => row.path);
}

function pathToCopy(index) {
  const pane = state.panes[index];
  const paths = selectedPaths(index);
  if (!paths.length) return pane.path;
  return paths.join("\n");
}

async function loadPane(index) {
  const pane = state.panes[index];
  if (!pane) return;
  if (pane.abort) pane.abort.abort();
  const controller = new AbortController();
  pane.abort = controller;
  const token = (pane.token || 0) + 1;
  pane.token = token;
  pane.loading = true;
  pane.error = null;
  scheduleRender();
  let data;
  try {
    data = await api("/api/list?path=" + encodeURIComponent(pane.path), null, controller.signal);
  } catch (error) {
    if (error.name === "AbortError") return;
    pane.loading = false;
    pane.error = "读取目录失败，请稍后重试";
    scheduleRender();
    return;
  }
  if (pane.token !== token) return;
  pane.loading = false;
  if (data.error) {
    pane.error = data.error;
    pane.entries = [];
    pane.meta = data.path ? { path: data.path, segments: [], writable: false, name: baseName(pane.path) } : null;
  } else {
    pane.error = null;
    pane.meta = data;
    pane.entries = data.entries || [];
    pane.cacheVersion += 1;
    pane.path = data.path;
    if (pane.history[pane.hist] !== data.path) pane.history[pane.hist] = data.path;
    if (pane.pendingSelect) {
      pane.selected = [pane.pendingSelect];
      pane.anchor = pane.pendingSelect;
      pane.pendingSelect = null;
    }
  }
  scheduleRender();
  saveWorkspace();
}

function navigate(index, path, push) {
  const pane = state.panes[index];
  pane.search = null;
  pane.filter = "";
  pane.editing = false;
  pane.renaming = null;
  pane.selected = [];
  if (push !== false && pane.path !== path) {
    pane.history = pane.history.slice(0, pane.hist + 1);
    pane.history.push(path);
    pane.hist = pane.history.length - 1;
  }
  pane.path = path;
  setActive(index);
  loadPane(index);
}

async function goInput(index, raw) {
  const pane = state.panes[index];
  const data = await api("/api/list?path=" + encodeURIComponent(raw) + "&base=" + encodeURIComponent(pane.path));
  if (data.error) {
    toast(data.error);
    pane.editing = true;
    pane.editValue = raw;
    state.focus = { id: "path-edit-" + index, select: "all" };
    scheduleRender();
    return;
  }
  pane.editing = false;
  if (data.select) pane.pendingSelect = data.select;
  navigate(index, data.path);
}

let completeTimer = 0;
function scheduleComplete(index) {
  clearTimeout(completeTimer);
  completeTimer = setTimeout(async () => {
    const pane = state.panes[index];
    if (!pane.editing) return;
    const data = await api("/api/complete?q=" + encodeURIComponent(pane.editValue) + "&base=" + encodeURIComponent(pane.path));
    pane.suggest = data.items || [];
    pane.suggestIndex = 0;
    scheduleRender();
  }, 140);
}

async function transfer(op, sources, dest, policy) {
  if (!sources.length) {
    toast("先选择文件");
    return;
  }
  const data = await api("/api/transfer", { op, sources, dest, policy: policy || "ask" });
  if (data._status === 409 && data.conflicts) {
    state.dialog = { type: "conflict", op, sources, dest, conflicts: data.conflicts, applyAll: true };
    scheduleRender();
    return;
  }
  if (data.error) {
    toast(data.error);
    return;
  }
  if (op === "move") state.cut = null;
  state.clip = null;
  toast(op === "move" ? "已移动" : "已复制");
  await Promise.all(visiblePanes().map((_, i) => loadPane(i)));
}

function beginEdit(index) {
  const pane = state.panes[index];
  pane.editing = true;
  pane.editValue = pane.path;
  pane.pathExpanded = false;
  pane.suggest = [];
  state.focus = { id: "path-edit-" + index, select: "all" };
  scheduleRender();
  scheduleComplete(index);
}

function chooseView(index, view) {
  if (view === "column" || view === "gallery") {
    toast(view === "column" ? "分栏视图在下一阶段。当前先用列表。" : "画廊视图在下一阶段。当前先用图标或列表。");
    return;
  }
  state.panes[index].view = view;
  saveWorkspace();
  scheduleRender();
}

let renderQueued = false;
function scheduleRender() {
  if (renderQueued) return;
  renderQueued = true;
  requestAnimationFrame(() => {
    renderQueued = false;
    render();
  });
}

function render() {
  applyTheme();
  const active = document.activeElement;
  const focusId = state.focus ? state.focus.id : (active && active.id);
  const selectAll = state.focus && state.focus.select === "all";
  const selStart = !selectAll && active ? active.selectionStart : null;
  const selEnd = !selectAll && active ? active.selectionEnd : null;
  app().innerHTML = view();
  const next = focusId ? document.getElementById(focusId) : null;
  if (next) {
    next.focus();
    if (selectAll && next.setSelectionRange) next.setSelectionRange(0, next.value.length);
    else if (selStart != null && next.setSelectionRange) {
      try { next.setSelectionRange(selStart, selEnd); } catch (err) { /* not a text control */ }
    }
  }
  document.querySelectorAll(".posix.is-scroll").forEach((el) => { el.scrollLeft = el.scrollWidth; });
  state.focus = null;
}

function toolButton(id, label, glyph, act, extra) {
  const showLabel = state.toolbarMode !== "icon";
  const showIcon = state.toolbarMode !== "text";
  const disabled = extra && extra.disabled ? "disabled" : "";
  const on = extra && extra.on ? " is-on" : "";
  return `<button type="button" class="tool${on}" data-tool="${id}" data-act="${act}" ${disabled} title="${esc(label)}" aria-label="${esc(label)}">${showIcon ? icon(glyph) : ""}${showLabel ? `<span class="tool-label">${esc(label)}</span>` : ""}</button>`;
}

function renderToolbar() {
  if (!state.toolbarOn) return "";
  const pane = activePane();
  const bits = state.toolbarItems.map((id) => {
    if (id === "sep") return '<span class="toolbar-sep"></span>';
    if (id === "flex") return '<span class="toolbar-flex"></span>';
    if (id === "back") return toolButton(id, "后退", "back", "back", { disabled: !pane || pane.hist <= 0 });
    if (id === "forward") return toolButton(id, "前进", "forward", "forward", { disabled: !pane || pane.hist >= pane.history.length - 1 });
    if (id === "up") return toolButton(id, "上一级", "up", "up");
    if (id === "refresh") return toolButton(id, "刷新", "refresh", "refresh");
    if (id === "share") return toolButton(id, "共享", "share", "share");
    if (id === "tags") return toolButton(id, "标签", "tag", "tags");
    if (id === "actions") return toolButton(id, "动作", "gear", "actions");
    if (id === "search") return toolButton(id, "搜索", "search", "focus-filter");
    if (id === "copyPath") return toolButton(id, "复制路径", "copy", "copy-path");
    if (id === "copyTo") return toolButton(id, "复制到另一栏", "copy", "copy-to");
    if (id === "moveTo") return toolButton(id, "移动到另一栏", "move", "move-to");
    if (id === "newFolder") return toolButton(id, "新建文件夹", "folder", "new-folder");
    if (id === "newFile") return toolButton(id, "新建文件", "plus", "new-file");
    if (id === "hidden") return toolButton(id, "显示隐藏文件", "eye", "toggle-hidden", { on: pane && pane.showHidden });
    if (id === "inspector") return toolButton(id, "检查器", "info", "toggle-inspector", { on: state.inspector });
    if (id === "view") {
      const view = pane ? pane.view : "list";
      const item = (vid, glyph, label, key) => `<button type="button" class="tool${view === vid ? " is-on" : ""}" data-act="view" data-view="${vid}" title="${label}" aria-label="${label}">${state.toolbarMode === "text" ? label : icon(glyph)}${state.toolbarMode === "both" ? `<span class="tool-label">${label}</span>` : ""}</button>`;
      return item("icon", "icons", "图标", "1") + item("list", "list", "列表", "2") + item("column", "columns", "分栏", "3") + item("gallery", "gallery", "画廊", "4");
    }
    if (id === "iconSize") {
      return `<label class="icon-size">${icon("icons")}<input id="icon-size" type="range" min="14" max="48" value="${state.iconSize}" data-act="icon-size" aria-label="图标大小"></label>`;
    }
    return "";
  }).join("");
  return `<div class="toolbar" role="toolbar">${bits}<button type="button" class="tool" data-act="toggle-drawer" title="位置" aria-label="位置">${icon("sidebar")}${state.toolbarMode !== "icon" ? '<span class="tool-label">位置</span>' : ""}</button></div>`;
}

function renderCustomize() {
  if (!state.customize) return "";
  const have = new Set(state.toolbarItems);
  const add = TOOL_IDS.filter((id) => !have.has(id)).map((id) => `<button type="button" data-act="tool-add" data-id="${id}">加上 ${esc(toolName(id))}</button>`).join("");
  return `<div class="customize">
    <span>自定工具栏</span>
    <button type="button" data-act="tool-mode" data-mode="icon">仅图标</button>
    <button type="button" data-act="tool-mode" data-mode="both">图标和文字</button>
    <button type="button" data-act="tool-mode" data-mode="text">仅文字</button>
    <button type="button" data-act="tool-reset">恢复默认</button>
    <button type="button" data-act="customize-done">完成</button>
    ${add}
  </div>`;
}

function toolName(id) {
  return {
    back: "后退", forward: "前进", up: "上一级", refresh: "刷新", view: "视图", iconSize: "图标大小",
    share: "共享", tags: "标签", actions: "动作", search: "搜索",
    copyPath: "复制路径", copyTo: "复制到另一栏", moveTo: "移动到另一栏", newFolder: "新建文件夹",
    newFile: "新建文件", hidden: "隐藏文件", inspector: "检查器",
  }[id] || id;
}

function renderSidebar() {
  if (!state.boot) return "";
  const group = (label, rows) => `<div class="side-label">${label}</div>` + rows.map((row) => `
    <button type="button" class="side-item" data-act="open-place" data-path="${enc(row.path)}" title="${esc(row.path)}">
      <span class="file-icon is-dir">${icon(row.icon || "folder")}</span>
      <span class="name">${esc(row.name)}</span>
      ${row.free != null ? `<span class="vol-free">${formatFree(row.free)}</span>` : ""}
    </button>`).join("");
  const fav = state.boot.favorites.map((row) => ({ ...row, icon: "star" }));
  const locs = state.boot.locations.map((row) => ({ ...row, icon: "drive" }));
  const cls = state.drawer ? "sidebar is-drawer" : "sidebar";
  if (!state.sidebar && !state.drawer && !state.narrow) return "";
  if (state.narrow && !state.drawer) return "";
  const icloud = [{ name: "iCloud 云盘", path: state.boot.demo + "/家目录", icon: "drive" }];
  const tags = [{ name: "红色标签", path: state.boot.demo + "/下载", icon: "tag" }, { name: "蓝色标签", path: state.boot.demo + "/家目录", icon: "tag" }];
  return `<aside class="${cls}" aria-label="边栏">${group("个人收藏", fav)}${group("iCloud", icloud)}${group("位置", locs)}${group("标签", tags)}</aside>`;
}

function renderChips() {
  if (!state.boot) return "";
  const chips = state.boot.favorites.slice(0, 6).map((row) => `<button type="button" class="chip" data-act="open-place" data-path="${enc(row.path)}">${esc(row.name)}</button>`).join("");
  return `<div class="place-chips">${chips}<button type="button" class="chip" data-act="toggle-drawer">位置</button></div>`;
}

function renderCrumbs(pane, index) {
  const segs = (pane.meta && pane.meta.segments) || [{ name: leafOf(pane), path: pane.path }];
  let shown = segs.map((seg, i) => ({ ...seg, index: i }));
  let hidden = [];
  if (segs.length > 4) {
    hidden = segs.slice(1, -2);
    shown = [segs[0], { ellipsis: true, hidden }, segs[segs.length - 2], segs[segs.length - 1]];
  }
  return shown.map((seg, i) => {
    if (seg.ellipsis) {
      return `<button type="button" class="chev" data-act="crumb-ellipsis" data-pane="${index}" title="中间路径">…</button>`;
    }
    const last = i === shown.length - 1;
    const chev = last ? "" : `<button type="button" class="chev" data-act="siblings" data-pane="${index}" data-path="${enc(seg.path)}" title="同级文件夹">${icon("chev")}</button>`;
    return `<button type="button" class="crumb${last ? " is-last" : ""}" data-act="crumb" data-pane="${index}" data-path="${enc(seg.path)}" title="${esc(seg.path)}">${esc(seg.name)}</button>${chev}`;
  }).join("");
}

function renderPosix(pane, index) {
  if (!state.pathBar) return "";
  if (pane.editing) {
    const items = pane.suggest.map((item, n) => `<button type="button" class="${n === pane.suggestIndex ? "is-on" : ""}" data-act="suggest" data-pane="${index}" data-path="${enc(item.path)}"><span>${esc(item.name)}</span><span class="pathish">${esc(item.path)}</span></button>`).join("");
    return `<div class="posix-row"><input id="path-edit-${index}" class="path-input" data-act="path-input" data-pane="${index}" value="${esc(pane.editValue)}" aria-label="编辑完整路径" spellcheck="false"></div>${items ? `<div class="suggest" data-popup="1">${items}</div>` : ""}`;
  }
  return `<div class="posix-row"><button type="button" class="posix is-scroll" id="posix-${index}" data-act="edit-path" data-pane="${index}" title="${esc(pane.path)}。点击编辑完整路径"><span class="posix-full">${esc(pane.path)}</span></button><button type="button" class="tiny" data-act="edit-path" data-pane="${index}">编辑</button></div>`;
}

function renderSelectionRow(pane, index) {
  const picked = selectedEntries(pane);
  if (!picked.length) return "";
  if (picked.length > 1) {
    return `<div class="sel-row"><span class="sel-name">${picked.length} 项</span><span class="sel-full">已选项目的路径可以一次复制</span><button type="button" class="copy-btn" data-act="copy-path" data-pane="${index}">复制全部路径</button></div>`;
  }
  const row = picked[0];
  const target = row.is_link && row.target ? `<span class="sel-target" title="${esc(row.target_path || row.target)}">→ ${esc(row.target_path || row.target)}</span>` : "";
  return `<div class="sel-row"><span class="file-icon ${row.is_dir ? "is-dir" : ""} ${row.is_link ? "is-link" : ""}">${icon(row.is_dir ? "folder" : "file")}</span><span class="sel-name">${esc(row.name)}</span><span class="sel-full" title="${esc(row.path)}">${esc(row.path)}</span>${target}<button type="button" class="copy-btn" data-act="copy-one" data-path="${enc(row.path)}">复制</button></div>`;
}

function renderAddress(pane, index) {
  const collision = colliding(index) && parentLabel(pane);
  const disambig = collision ? `<span class="disambig" title="同名文件夹，已补上一级"><span class="parent">${esc(parentLabel(pane))}</span><span>/</span><span class="leaf">${esc(leafOf(pane))}</span></span>` : "";
  const readonly = pane.meta && pane.meta.writable === false ? '<span class="readonly">只读</span>' : "";
  const search = pane.search ? `<div class="search-chip">搜索结果 · <strong>当前目录</strong> · ${pane.search.hits.length} 项<button type="button" class="tiny" data-act="clear-search" data-pane="${index}">清除</button></div>` : "";
  return `<div class="address">
    <div class="address-top">
      <button type="button" class="proxy" draggable="true" data-act="proxy" data-pane="${index}" data-path="${enc(pane.path)}" title="拖到另一栏，在那里打开">${icon("folder")}</button>
      ${disambig}
      <nav class="crumbs" aria-label="当前位置">${renderCrumbs(pane, index)}</nav>
      ${readonly}
      <button type="button" class="copy-btn" data-act="copy-path" data-pane="${index}">复制路径</button>
    </div>
    ${renderPosix(pane, index)}
    ${renderSelectionRow(pane, index)}
    <div class="filter-row">
      <label>筛选<input id="filter-${index}" data-act="filter" data-pane="${index}" value="${esc(pane.filter)}" aria-label="筛选此文件夹"></label>
      <button type="button" class="tiny" data-act="search" data-pane="${index}">搜索</button>
    </div>
    ${search}
  </div>`;
}

function renderRows(pane, index) {
  const rows = sortedEntries(pane);
  const shown = rows.slice(0, 500);
  const pathCol = state.pathColumn || !!pane.search;
  const check = state.selectionMode || state.narrow;
  const cols = `${check ? "28px " : ""}minmax(160px, 2.2fr) 132px 72px 108px${pathCol ? " minmax(180px, 1.5fr)" : ""}`;
  const colsSm = check ? "28px minmax(0,1fr)" : "minmax(0,1fr)";
  if (pane.loading && !pane.entries.length && !pane.search) {
    return `<div class="skeleton"><i></i><i></i><i></i><i></i><i></i></div>`;
  }
  if (pane.error) {
    return `<div class="error-box"><strong>${esc(pane.error)}</strong><p>可以返回上一级，或重新输入路径。</p><button type="button" data-act="up" data-pane="${index}">返回上一级</button><button type="button" data-act="edit-path" data-pane="${index}">编辑路径</button></div>`;
  }
  if (!shown.length) {
    const title = pane.search ? "没有匹配的项目" : (pane.filter ? "没有符合筛选的项目" : "此文件夹是空的");
    return `<div class="empty"><strong>${title}</strong><p>${pane.filter && !pane.search ? "地址栏路径没有改变。" : "可以新建文件，或从另一栏复制过来。"}</p></div>`;
  }
  const head = `<div class="list-head">
    ${check ? "<span></span>" : ""}
    <button type="button" data-act="sort" data-pane="${index}" data-key="name">名称</button>
    <button type="button" class="hide-sm" data-act="sort" data-pane="${index}" data-key="mtime">修改日期</button>
    <button type="button" class="hide-sm" data-act="sort" data-pane="${index}" data-key="size">大小</button>
    <button type="button" class="hide-sm" data-act="sort" data-pane="${index}" data-key="kind">种类</button>
    ${pathCol ? '<span class="hide-sm">路径</span>' : ""}
  </div>`;
  const body = shown.map((row) => {
    const selected = pane.selected.includes(row.name) || pane.selected.includes(row.path);
    const cut = state.cut && state.cut.paths.includes(row.path);
    const renaming = pane.renaming === row.name;
    const name = renaming
      ? `<input id="rename-${index}" class="rename-input" data-act="rename-input" data-pane="${index}" data-path="${enc(row.path)}" value="${esc(pane.renameValue)}">`
      : esc(row.name);
    const iconCls = `file-icon${row.is_dir ? " is-dir" : ""}${row.is_link ? " is-link" : ""}`;
    return `<div class="row${selected ? " is-selected" : ""}${cut ? " is-cut" : ""}" role="option" aria-selected="${selected}" data-act="row" data-pane="${index}" data-name="${enc(row.name)}" data-path="${enc(row.path)}" data-dir="${row.is_dir ? "1" : "0"}" tabindex="0">
      ${check ? `<input class="check" type="checkbox" data-act="check" data-pane="${index}" data-name="${enc(row.name)}" ${selected ? "checked" : ""} aria-label="选择 ${esc(row.name)}">` : ""}
      <span class="cell name"><span class="${iconCls}">${icon(row.is_dir ? "folder" : "file")}</span>${name}</span>
      <span class="cell date hide-sm">${formatDate(row.mtime)}</span>
      <span class="cell num hide-sm">${row.is_dir && !row.is_link ? "目录" : formatBytes(row.size)}</span>
      <span class="cell hide-sm">${esc(row.kind || "")}</span>
      ${pathCol ? `<button type="button" class="cell path hide-sm" data-act="reveal" data-pane="${index}" data-path="${enc(row.path)}">${esc(row.path)}</button>` : ""}
    </div>`;
  }).join("");
  const more = rows.length > shown.length ? `<div class="empty">还有 ${rows.length - shown.length} 项没有列出。先筛选名字。</div>` : "";
  if (pane.view === "icon") {
    const tiles = shown.map((row) => {
      const selected = pane.selected.includes(row.name) || pane.selected.includes(row.path);
      const cut = state.cut && state.cut.paths.includes(row.path);
      return `<button type="button" class="tile${selected ? " is-selected" : ""}${cut ? " is-cut" : ""}" data-act="row" data-pane="${index}" data-name="${enc(row.name)}" data-path="${enc(row.path)}" data-dir="${row.is_dir ? "1" : "0"}">
        <span class="file-icon${row.is_dir ? " is-dir" : ""}">${icon(row.is_dir ? "folder" : "file")}</span>
        <span class="file-name">${esc(row.name)}</span>
      </button>`;
    }).join("");
    return `<div class="icons" style="--tile:${Math.max(84, state.iconSize * 4)}px">${tiles}</div>${more}`;
  }
  return `<div class="list-wrap" style="--cols:${cols};--cols-sm:${colsSm}">${head}${body}</div>${more}`;
}

function renderPane(pane, index) {
  const mobile = state.narrow && state.mobilePane === index ? " is-mobile" : "";
  const active = state.active === index ? " is-active" : "";
  return `<section class="pane${active}${mobile}" data-pane="${index}" aria-label="${esc(leafOf(pane))}">
    ${renderAddress(pane, index)}
    ${renderRows(pane, index)}
  </section>`;
}

function renderSwitch() {
  const buttons = visiblePanes().map((pane, index) => {
    const label = colliding(index) && parentLabel(pane) ? parentLabel(pane) + " / " + leafOf(pane) : leafOf(pane);
    return `<button type="button" class="${state.mobilePane === index ? "is-on" : ""}" data-act="focus-pane" data-pane="${index}">${esc(label)}</button>`;
  }).join("");
  return `<div class="pane-switch">${buttons}</div>`;
}

function menuItems(id) {
  const pane = activePane();
  const items = {
    app: [
      ["关于 xfinder", "about"],
      "sep",
      ["跟随系统外观", "theme", "system"],
      ["浅色", "theme", "light"],
      ["深色", "theme", "dark"],
    ],
    file: [
      ["新建文件夹", "new-folder", "", "⇧⌘N"],
      ["新建文件", "new-file", "", "⌥⌘N"],
      "sep",
      ["复制路径", "copy-path", "", "⇧⌘C"],
      ["复制到另一栏", "copy-to", "", "⇧⌘→"],
      ["移动到另一栏", "move-to"],
      "sep",
      ["重新命名", "rename", "", "F2"],
      ["显示检查器", "toggle-inspector"],
    ],
    edit: [
      ["剪切", "cut", "", "⌘X"],
      ["拷贝", "copy-files", "", "⌘C"],
      ["粘贴", "paste", "", "⌘V"],
      ["取消剪切", "cancel-cut", "", "Esc"],
      "sep",
      ["全选", "select-all", "", "⌘A"],
      ["反选", "invert"],
    ],
    view: [
      ["作为图标", "view", "icon", "⌘1"],
      ["作为列表", "view", "list", "⌘2"],
      ["作为分栏", "view", "column", "⌘3"],
      ["作为画廊", "view", "gallery", "⌘4"],
      "sep",
      ["显示视图选项", "view-options", "", "⌘J"],
      ["自定工具栏", "customize"],
      "sep",
      [state.toolbarOn ? "隐藏工具栏" : "显示工具栏", "toggle-toolbar"],
      [state.sidebar ? "隐藏边栏" : "显示边栏", "toggle-sidebar"],
      [state.pathBar ? "隐藏路径栏" : "显示路径栏", "toggle-pathbar"],
      [state.statusBar ? "隐藏状态栏" : "显示状态栏", "toggle-status"],
      [state.selectionMode ? "关闭选择模式" : "选择模式", "toggle-select-mode"],
    ],
    go: [
      ["前往文件夹", "edit-path", "", "⌘⇧G"],
      ["上一级", "up", "", "⌘↑"],
      ["示例深层路径", "open-deep"],
      "sep",
    ].concat((state.boot ? state.boot.favorites : []).map((row) => [row.name, "open-place", row.path])),
    window: [
      ["一栏", "panes", "1"],
      ["两栏", "panes", "2"],
      ["三栏", "panes", "3"],
      "sep",
      ["交换两栏", "swap"],
      ["把另一栏同步到这里", "sync"],
      ["恢复示例布局", "reset-demo"],
    ],
    help: [
      ["快捷键", "help"],
      ["这是网页原型", "about"],
    ],
  };
  return (items[id] || []).map((item) => {
    if (item === "sep") return '<div class="sep"></div>';
    const disabled = item[1] === "back" && pane && pane.hist <= 0 ? "disabled" : "";
    const arg = item[2] != null ? ` data-arg="${esc(item[2])}"` : "";
    return `<button type="button" data-act="menu-item" data-do="${item[1]}"${arg} ${disabled}><span>${esc(item[0])}</span>${item[3] ? `<kbd>${esc(item[3])}</kbd>` : ""}</button>`;
  }).join("");
}

function renderMenu() {
  if (!state.menu) return "";
  const left = Math.max(8, Math.min(state.menu.x, window.innerWidth - 250));
  const top = Math.max(8, Math.min(state.menu.y, window.innerHeight - 280));
  return `<div class="menu" data-popup="1" style="left:${left}px;top:${top}px" role="menu">${menuItems(state.menu.id)}</div>`;
}

function renderPopover() {
  if (!state.popover) return "";
  const left = Math.max(8, Math.min(state.popover.x, window.innerWidth - 280));
  const top = Math.max(8, Math.min(state.popover.y, window.innerHeight - 280));
  if (state.popover.type === "siblings" || state.popover.type === "ellipsis") {
    const buttons = state.popover.items.map((item) => `<button type="button" data-act="crumb" data-pane="${state.popover.pane}" data-path="${enc(item.path)}">${icon(item.is_dir === false ? "file" : "folder")}<span>${esc(item.name)}</span></button>`).join("");
    return `<div class="menu" data-popup="1" style="left:${left}px;top:${top}px">${buttons || "<button type=\"button\" disabled>没有同级文件夹</button>"}</div>`;
  }
  if (state.popover.type === "options") {
    return `<div class="menu" data-popup="1" style="left:${left}px;top:${top}px">
      <div class="side-label">视图选项</div>
      <label class="checkline">文字大小
        <input id="text-size" data-act="text-size" type="range" min="12" max="16" value="${state.textSize}">
      </label>
      <label class="checkline"><input type="checkbox" data-act="opt-path" ${state.pathColumn ? "checked" : ""}> 显示路径列</label>
      <label class="checkline"><input type="checkbox" data-act="opt-hidden" ${activePane() && activePane().showHidden ? "checked" : ""}> 显示隐藏文件</label>
      <button type="button" data-act="save-default">用作默认</button>
    </div>`;
  }
  return "";
}

function renderContext() {
  if (!state.context) return "";
  const left = Math.max(8, Math.min(state.context.x, window.innerWidth - 240));
  const top = Math.max(8, Math.min(state.context.y, window.innerHeight - 280));
  return `<div class="context" data-popup="1" style="left:${left}px;top:${top}px">
    <button type="button" data-act="menu-item" data-do="open-selected">打开</button>
    <button type="button" data-act="menu-item" data-do="copy-path">复制路径</button>
    <button type="button" data-act="menu-item" data-do="copy-to">复制到另一栏</button>
    <button type="button" data-act="menu-item" data-do="move-to">移动到另一栏</button>
    <div class="sep"></div>
    <button type="button" data-act="menu-item" data-do="rename">重新命名</button>
    <button type="button" data-act="menu-item" data-do="new-folder">新建文件夹</button>
    <button type="button" data-act="menu-item" data-do="new-file">新建文件</button>
    <button type="button" data-act="menu-item" data-do="terminal">复制终端命令</button>
  </div>`;
}

function renderDialog() {
  const dialog = state.dialog;
  if (!dialog) return "";
  if (dialog.type === "conflict") {
    const rows = dialog.conflicts.map((item) => `<li>${esc(item.name)}${item.is_dir ? " · 文件夹" : ""}</li>`).join("");
    return `<div class="scrim" data-act="scrim"><div class="dialog-card" data-popup="1" role="dialog" aria-modal="true">
      <h2>已有同名项目</h2>
      <p>确认前不会写入。保留两者时，新名字会加上空格和数字。</p>
      <ul class="conflict-list">${rows}</ul>
      <label class="checkline"><input type="checkbox" data-act="conflict-all" ${dialog.applyAll ? "checked" : ""}> 对后续冲突使用此选择</label>
      <div class="choice-row">
        <button type="button" class="primary" data-act="conflict-go" data-policy="replace">替换</button>
        <button type="button" data-act="conflict-go" data-policy="skip">跳过</button>
        <button type="button" data-act="conflict-go" data-policy="keep">保留两者</button>
        <button type="button" data-act="conflict-go" data-policy="merge">合并文件夹</button>
        <button type="button" data-act="close-dialog">取消</button>
      </div>
    </div></div>`;
  }
  if (dialog.type === "about") {
    return `<div class="scrim" data-act="scrim"><div class="dialog-card" data-popup="1" role="dialog">
      <h2>xfinder</h2>
      <p>这是交互原型，不是系统访达替换件。它用来看清完整路径，并在同一窗口里并排处理两个目录。</p>
      <p>写入限于工作区、临时目录和家目录。其它位置可以查看。</p>
      <div class="dialog-actions"><button type="button" class="primary" data-act="close-dialog">知道了</button></div>
    </div></div>`;
  }
  if (dialog.type === "help") {
    return `<div class="scrim" data-act="scrim"><div class="dialog-card" data-popup="1" role="dialog">
      <h2>快捷键</h2>
      <ul class="help-list">
        <li>点击 POSIX 路径，或按 ⌘L / Ctrl+L，编辑完整路径。</li>
        <li>⌘1 到 ⌘4 切换图标、列表、分栏、画廊。分栏和画廊下一阶段再做。</li>
        <li>Alt+1 / Alt+2 切换栏。⇧⌘→ 复制到另一栏。</li>
        <li>⌘X 剪切，Esc 取消。按住 Option 拖拽是复制。</li>
        <li>F2 重命名。双击打开文件夹。⌘O 打开。</li>
      </ul>
      <div class="dialog-actions"><button type="button" class="primary" data-act="close-dialog">关闭</button></div>
    </div></div>`;
  }
  return "";
}

function renderInspector() {
  if (!state.inspector) return "";
  const pane = activePane();
  const row = pane ? selectedEntries(pane)[0] : null;
  if (!row) {
    return `<aside class="inspector"><h3>检查器</h3><p>选择一个项目后，这里显示它的完整位置。</p></aside>`;
  }
  const preview = state.preview && state.preview.path === row.path ? state.preview.html : "";
  return `<aside class="inspector">
    <h3>${esc(row.name)}</h3>
    <dl class="kv">
      <dt>位置</dt><dd>${esc(row.path)}</dd>
      <dt>种类</dt><dd>${esc(row.kind || "")}</dd>
      <dt>大小</dt><dd>${row.is_dir && !row.is_link ? "目录" : formatBytes(row.size)}</dd>
      <dt>修改</dt><dd>${formatDate(row.mtime)}</dd>
      ${row.is_link ? `<dt>指向</dt><dd>${esc(row.target_path || row.target || "")}</dd>` : ""}
    </dl>
    ${preview}
    <button type="button" class="tiny" data-act="copy-one" data-path="${enc(row.path)}">复制路径</button>
  </aside>`;
}

function renderStatus() {
  if (!state.statusBar) return "";
  const pane = activePane();
  if (!pane) return "";
  const rows = sortedEntries(pane);
  const picked = selectedEntries(pane);
  let path = pane.path;
  let label = rows.length + " 项";
  if (pane.meta && pane.meta.truncated) label += "，列表已截断";
  if (picked.length === 1) path = picked[0].path;
  else if (picked.length > 1) path = picked.length + " 项的路径";
  const bytes = picked.reduce((sum, row) => sum + (row.is_dir ? 0 : (row.size || 0)), 0);
  const pickedLabel = picked.length ? `${picked.length} 项已选${bytes ? "，" + formatBytes(bytes) : ""}` : "未选择";
  const free = pane.meta ? `可用 ${formatFree(pane.meta.free)}` : "";
  const cut = state.cut ? `<span class="cut-flag">待移动 ${state.cut.paths.length} 项 · Esc 取消</span>` : "";
  return `<footer class="statusbar">
    <span>${label}</span>
    <span>${pickedLabel}</span>
    ${cut}
    <span class="status-path" title="${esc(path)}">${esc(path)}</span>
    <button type="button" class="copy-btn" data-act="copy-path">复制路径</button>
    <span class="status-free">${free}</span>
  </footer>`;
}

function view() {
  if (!state.boot) {
    return `<div class="boot">${state.bootError ? esc(state.bootError) : "正在打开工作台"}</div>`;
  }
  const note = state.note ? `<div class="note"><span><strong>交互原型，不是系统访达替换件。</strong> 写入限于工作区、临时目录和家目录。</span><button type="button" data-act="dismiss-note">关闭</button></div>` : "";
  const menus = ["app", "file", "edit", "view", "go", "window", "help"];
  const names = { app: "xfinder", file: "文件", edit: "编辑", view: "显示", go: "前往", window: "窗口", help: "帮助" };
  const menuBar = menus.map((id) => `<button type="button" class="menu-btn${id === "app" ? " app-name" : ""}${state.menu && state.menu.id === id ? " is-open" : ""}" data-act="open-menu" data-menu="${id}">${id === "app" ? `<img class="app-mark" src="icon.svg" alt="">` : ""}${names[id]}</button>`).join("");
  return `<div class="app">
    ${note}
    <header class="menubar">
      <button type="button" class="mobile-menu-btn" data-act="open-sheet">菜单</button>
      ${menuBar}
    </header>
    ${renderToolbar()}
    ${renderCustomize()}
    ${renderChips()}
    ${renderSwitch()}
    <div class="workspace">
      ${renderSidebar()}
      <div class="panes">${visiblePanes().map(renderPane).join("")}</div>
      ${renderInspector()}
    </div>
    <div class="mobile-actions">
      <button type="button" data-act="copy-path">复制路径</button>
      <button type="button" data-act="move-to">移动到另一栏</button>
      <button type="button" data-act="copy-to">复制到另一栏</button>
    </div>
    ${renderStatus()}
    ${renderMenu()}
    ${renderPopover()}
    ${renderContext()}
    ${renderDialog()}
    ${state.sheet ? renderSheet() : ""}
    ${state.toast ? `<div class="toast" role="status">${esc(state.toast)}</div>` : ""}
  </div>`;
}

function renderSheet() {
  const blocks = ["file", "edit", "view", "go", "window", "help"].map((id) => `<div class="side-label">${{ file: "文件", edit: "编辑", view: "显示", go: "前往", window: "窗口", help: "帮助" }[id]}</div>${menuItems(id)}`).join("");
  return `<div class="scrim" data-act="scrim"><div class="sheet dialog-card" data-popup="1" style="width:min(520px,100%);max-height:80dvh;overflow:auto">${blocks}<button type="button" class="primary" data-act="close-dialog">关闭</button></div></div>`;
}

function selectRow(index, name, event) {
  const pane = state.panes[index];
  setActive(index);
  const rows = sortedEntries(pane);
  const names = rows.map((row) => row.name);
  if (state.selectionMode || event.metaKey || event.ctrlKey) {
    pane.selected = pane.selected.includes(name) ? pane.selected.filter((item) => item !== name) : pane.selected.concat(name);
    pane.anchor = name;
    return;
  }
  if (event.shiftKey && pane.anchor) {
    const a = names.indexOf(pane.anchor);
    const b = names.indexOf(name);
    if (a >= 0 && b >= 0) {
      const [start, end] = a < b ? [a, b] : [b, a];
      pane.selected = names.slice(start, end + 1);
      return;
    }
  }
  pane.selected = [name];
  pane.anchor = name;
}

async function openEntry(index, path, isDir) {
  const pane = state.panes[index];
  const row = (pane.search ? pane.search.hits : pane.entries).find((item) => item.path === path);
  if (isDir || (row && row.is_dir)) {
    const dest = row && row.is_link && row.follow ? row.follow : path;
    navigate(index, dest);
    return;
  }
  state.inspector = true;
  await loadPreview(row || { path, name: baseName(path), kind: "" });
  scheduleRender();
}

async function loadPreview(row) {
  const ext = (row.name || "").split(".").pop().toLowerCase();
  const textExt = ["txt", "md", "json", "swift", "py", "js", "css", "html", "csv", "log"];
  const imageExt = ["png", "jpg", "jpeg", "gif", "svg", "webp"];
  if (imageExt.includes(ext)) {
    state.preview = { path: row.path, html: `<img class="preview-img" alt="" src="/api/raw?path=${enc(row.path)}">` };
    return;
  }
  if (textExt.includes(ext)) {
    const res = await fetch("/api/raw?path=" + encodeURIComponent(row.path));
    if (!res.ok) {
      state.preview = { path: row.path, html: "" };
      return;
    }
    const text = (await res.text()).slice(0, 4000);
    state.preview = { path: row.path, html: `<pre class="preview-text">${esc(text)}</pre>` };
    return;
  }
  state.preview = { path: row.path, html: "" };
}

async function createItem(index, directory) {
  const pane = state.panes[index];
  if (pane.meta && pane.meta.writable === false) {
    toast("这个位置只能查看，不能新建");
    return;
  }
  const name = directory ? "未命名文件夹" : "未命名.txt";
  const data = await api(directory ? "/api/mkdir" : "/api/touch", { parent: pane.path, name });
  if (data.error) {
    toast(data.error);
    return;
  }
  pane.pendingSelect = data.name;
  await loadPane(index);
  const ext = directory ? "" : data.name.slice(data.name.lastIndexOf("."));
  state.panes[index].renaming = data.name;
  state.panes[index].renameValue = data.name;
  state.focus = { id: "rename-" + index };
  state.panes[index].renameRange = directory ? [0, data.name.length] : [0, Math.max(0, data.name.length - ext.length)];
  scheduleRender();
  requestAnimationFrame(() => {
    const input = document.getElementById("rename-" + index);
    const range = state.panes[index].renameRange;
    if (input && range) input.setSelectionRange(range[0], range[1]);
  });
}

async function commitRename(index) {
  const pane = state.panes[index];
  const source = (pane.search ? pane.search.hits : pane.entries).find((row) => row.name === pane.renaming);
  if (!source) {
    pane.renaming = null;
    return;
  }
  const name = pane.renameValue.trim();
  if (!name || name === source.name) {
    pane.renaming = null;
    scheduleRender();
    return;
  }
  const data = await api("/api/rename", { path: source.path, name });
  pane.renaming = null;
  if (data.error) {
    toast(data.error);
    return;
  }
  pane.pendingSelect = data.name;
  await loadPane(index);
}

function startRename(index) {
  const pane = state.panes[index];
  const paths = selectedPaths(index);
  if (paths.length !== 1) {
    toast("先选择一个项目");
    return;
  }
  const row = (pane.search ? pane.search.hits : pane.entries).find((item) => item.path === paths[0]);
  if (!row) return;
  pane.renaming = row.name;
  pane.renameValue = row.name;
  state.focus = { id: "rename-" + index };
  scheduleRender();
}

async function doSearch(index) {
  const pane = state.panes[index];
  const q = pane.filter.trim();
  if (!q) {
    toast("先在筛选框输入名字");
    return;
  }
  const data = await api("/api/search?path=" + encodeURIComponent(pane.path) + "&q=" + encodeURIComponent(q));
  if (data.error) {
    toast(data.error);
    return;
  }
  pane.search = data;
  pane.selected = [];
  pane.cacheVersion += 1;
  scheduleRender();
}

async function reveal(index, path) {
  const data = await api("/api/list?path=" + encodeURIComponent(parentPath(path)));
  if (data.error) {
    toast(data.error);
    return;
  }
  const pane = state.panes[index];
  pane.search = null;
  pane.pendingSelect = baseName(path);
  navigate(index, data.path, true);
}

function applyMenu(act, arg) {
  const index = state.active;
  state.menu = null;
  state.sheet = false;
  state.context = null;
  if (act === "about") state.dialog = { type: "about" };
  else if (act === "help") state.dialog = { type: "help" };
  else if (act === "theme") { state.theme = arg; saveWorkspace(); }
  else if (act === "new-folder") createItem(index, true);
  else if (act === "new-file") createItem(index, false);
  else if (act === "copy-path") copyActivePath();
  else if (act === "copy-to") sendToOther("copy");
  else if (act === "move-to") sendToOther("move");
  else if (act === "rename") startRename(index);
  else if (act === "toggle-inspector") state.inspector = !state.inspector;
  else if (act === "cut") cutSelection();
  else if (act === "copy-files") copySelection();
  else if (act === "paste") pasteInto(index);
  else if (act === "cancel-cut") { state.cut = null; }
  else if (act === "select-all") selectAll(index);
  else if (act === "invert") invert(index);
  else if (act === "view") chooseView(index, arg);
  else if (act === "view-options") state.popover = { type: "options", x: 80, y: 80 };
  else if (act === "customize") state.customize = true;
  else if (act === "toggle-toolbar") state.toolbarOn = !state.toolbarOn;
  else if (act === "toggle-sidebar") { state.sidebar = !state.sidebar; state.drawer = false; }
  else if (act === "toggle-pathbar") state.pathBar = !state.pathBar;
  else if (act === "toggle-status") state.statusBar = !state.statusBar;
  else if (act === "toggle-select-mode") state.selectionMode = !state.selectionMode;
  else if (act === "edit-path") beginEdit(index);
  else if (act === "up") navigate(index, parentPath(activePane().path));
  else if (act === "open-deep" && state.boot) navigate(index, state.boot.deep);
  else if (act === "open-place") navigate(index, arg);
  else if (act === "panes") setPaneCount(Number(arg));
  else if (act === "swap") swapPanes();
  else if (act === "sync") syncOther();
  else if (act === "reset-demo") resetDemo();
  else if (act === "open-selected") openSelected();
  else if (act === "terminal") copyTerminal();
  else if (act === "share") shareCurrent();
  else if (act === "tags") toast("标签已准备好，原型使用本地彩色标签");
  else if (act === "actions") { state.context = { x: 96, y: 76 }; }
  else if (act === "focus-filter") state.focus = { id: "filter-" + index };
  scheduleRender();
  saveWorkspace();
}

function copyActivePath() {
  const text = pathToCopy(state.active);
  copyText(text).then((ok) => toast(ok ? "已复制路径" : "复制失败，请长按路径选择"));
}

function sendToOther(op) {
  const destPane = otherIndex();
  if (destPane == null) {
    toast("先打开两栏");
    return;
  }
  const sources = selectedPaths(state.active);
  transfer(op, sources, state.panes[destPane].path);
}

function shareCurrent() {
  const paths = selectedPaths(state.active);
  const text = paths.length ? paths.join("\n") : activePane().path;
  if (navigator.share) {
    navigator.share({ title: "xfinder", text }).catch(() => {});
    return;
  }
  copyText(text).then(() => toast("已复制共享内容"));
}

function cutSelection() {
  const paths = selectedPaths(state.active);
  if (!paths.length) {
    toast("先选择文件");
    return;
  }
  state.cut = { paths };
  state.clip = { op: "cut", paths };
  toast("待移动 " + paths.length + " 项");
}

function copySelection() {
  const paths = selectedPaths(state.active);
  if (!paths.length) {
    toast("先选择文件");
    return;
  }
  state.cut = null;
  state.clip = { op: "copy", paths };
  toast("已拷贝 " + paths.length + " 项");
}

function pasteInto(index) {
  if (!state.clip) {
    toast("剪贴板里没有文件");
    return;
  }
  const op = state.clip.op === "cut" ? "move" : "copy";
  transfer(op, state.clip.paths, state.panes[index].path);
}

function selectAll(index) {
  state.panes[index].selected = sortedEntries(state.panes[index]).map((row) => row.name);
}

function invert(index) {
  const pane = state.panes[index];
  const have = new Set(pane.selected);
  pane.selected = sortedEntries(pane).map((row) => row.name).filter((name) => !have.has(name));
}

function setPaneCount(count) {
  state.paneCount = count;
  while (state.panes.length < count) {
    state.panes.push(makePane(state.boot.right));
    loadPane(state.panes.length - 1);
  }
  if (state.active >= count) setActive(count - 1);
}

function swapPanes() {
  if (state.paneCount < 2) return;
  const first = state.panes[0];
  state.panes[0] = state.panes[1];
  state.panes[1] = first;
}

function syncOther() {
  const other = otherIndex();
  if (other == null) return;
  navigate(other, activePane().path);
}

function resetDemo() {
  state.paneCount = 2;
  state.panes[0] = makePane(state.boot.left);
  state.panes[1] = makePane(state.boot.right);
  state.active = 0;
  loadPane(0);
  loadPane(1);
}

function openSelected() {
  const paths = selectedPaths(state.active);
  if (!paths.length) return;
  const pane = activePane();
  const row = (pane.search ? pane.search.hits : pane.entries).find((item) => item.path === paths[0]);
  openEntry(state.active, paths[0], row && row.is_dir);
}

function copyTerminal() {
  const path = activePane().path;
  const cmd = "cd " + JSON.stringify(path);
  copyText(cmd).then(() => toast("已复制终端命令"));
}

function handle(el, event) {
  const act = el.dataset.act;
  const paneAttr = el.closest ? el.closest("[data-pane]") : null;
  const index = el.dataset.pane != null ? Number(el.dataset.pane) : (paneAttr ? Number(paneAttr.dataset.pane) : state.active);
  if (act === "open-menu") {
    const rect = el.getBoundingClientRect();
    state.menu = { id: el.dataset.menu, x: rect.left, y: rect.bottom + 4, guard: true };
    state.popover = null;
    state.context = null;
    setTimeout(() => { if (state.menu) state.menu.guard = false; }, 0);
    scheduleRender();
    return;
  }
  if (act === "open-sheet") {
    state.sheet = true;
    scheduleRender();
    return;
  }
  if (act === "menu-item") {
    applyMenu(el.dataset.do, el.dataset.arg);
    return;
  }
  if (act === "scrim" || act === "close-dialog") {
    state.dialog = null;
    state.sheet = false;
    state.context = null;
    scheduleRender();
    return;
  }
  if (act === "dismiss-note") { state.note = false; scheduleRender(); return; }
  if (act === "focus-pane") { setActive(index); scheduleRender(); return; }
  if (act === "row") {
    selectRow(index, dec(el.dataset.name), event);
    if (state.inspector) {
      const row = selectedEntries(state.panes[index])[0];
      if (row) loadPreview(row).then(scheduleRender);
    }
    scheduleRender();
    return;
  }
  if (act === "check") {
    event.preventDefault();
    selectRow(index, dec(el.dataset.name), { metaKey: true, ctrlKey: true, shiftKey: false });
    scheduleRender();
    return;
  }
  if (act === "crumb" || act === "open-place") {
    const dest = dec(el.dataset.path);
    const useOther = event.metaKey || event.ctrlKey;
    const target = useOther && otherIndex() != null ? otherIndex() : index;
    state.popover = null;
    state.menu = null;
    navigate(target, dest);
    return;
  }
  if (act === "siblings") {
    event.stopPropagation();
    const rect = el.getBoundingClientRect();
    const path = dec(el.dataset.path);
    api("/api/list?path=" + encodeURIComponent(parentPath(path))).then((data) => {
      const items = (data.entries || []).filter((row) => row.is_dir && !row.hidden);
      state.popover = { type: "siblings", pane: index, items, x: rect.left, y: rect.bottom + 4 };
      scheduleRender();
    });
    return;
  }
  if (act === "crumb-ellipsis") {
    const segs = (state.panes[index].meta && state.panes[index].meta.segments) || [];
    const rect = el.getBoundingClientRect();
    state.popover = { type: "ellipsis", pane: index, items: segs.slice(1, -2), x: rect.left, y: rect.bottom };
    scheduleRender();
    return;
  }
  if (act === "copy-path") { setActive(index); copyActivePath(); return; }
  if (act === "copy-one") {
    copyText(dec(el.dataset.path)).then((ok) => toast(ok ? "已复制路径" : "复制失败"));
    return;
  }
  if (act === "edit-path") { beginEdit(index); return; }
  if (act === "expand-path") {
    state.panes[index].pathExpanded = !state.panes[index].pathExpanded;
    if (!state.panes[index].pathExpanded) beginEdit(index);
    else scheduleRender();
    return;
  }
  if (act === "suggest") {
    state.panes[index].editing = false;
    navigate(index, dec(el.dataset.path));
    return;
  }
  if (act === "back") {
    const pane = state.panes[index];
    if (pane.hist > 0) {
      pane.hist -= 1;
      pane.path = pane.history[pane.hist];
      loadPane(index);
    }
    return;
  }
  if (act === "forward") {
    const pane = state.panes[index];
    if (pane.hist < pane.history.length - 1) {
      pane.hist += 1;
      pane.path = pane.history[pane.hist];
      loadPane(index);
    }
    return;
  }
  if (act === "up") { navigate(index, parentPath(state.panes[index].path)); return; }
  if (act === "refresh") { loadPane(state.active); return; }
  if (act === "view") { chooseView(state.active, el.dataset.view); return; }
  if (act === "copy-to") { sendToOther("copy"); return; }
  if (act === "move-to") { sendToOther("move"); return; }
  if (act === "new-folder") { createItem(state.active, true); return; }
  if (act === "new-file") { createItem(state.active, false); return; }
  if (act === "toggle-hidden") {
    activePane().showHidden = !activePane().showHidden;
    saveWorkspace();
    scheduleRender();
    return;
  }
  if (act === "toggle-inspector") { state.inspector = !state.inspector; scheduleRender(); return; }
  if (act === "toggle-drawer") { state.drawer = !state.drawer; scheduleRender(); return; }
  if (act === "sort") {
    const pane = state.panes[index];
    if (pane.sortKey === el.dataset.key) pane.sortDir *= -1;
    else { pane.sortKey = el.dataset.key; pane.sortDir = 1; }
    scheduleRender();
    return;
  }
  if (act === "search") { doSearch(index); return; }
  if (act === "clear-search") { state.panes[index].search = null; scheduleRender(); return; }
  if (act === "reveal") { reveal(index, dec(el.dataset.path)); return; }
  if (act === "conflict-go") {
    const dialog = state.dialog;
    state.dialog = null;
    transfer(dialog.op, dialog.sources, dialog.dest, el.dataset.policy);
    return;
  }
  if (act === "conflict-all") {
    if (state.dialog) state.dialog.applyAll = el.checked;
    return;
  }
  if (act === "tool-mode") { state.toolbarMode = el.dataset.mode; saveWorkspace(); scheduleRender(); return; }
  if (act === "tool-reset") { state.toolbarItems = DEFAULT_TOOLS.slice(); state.toolbarMode = "icon"; saveWorkspace(); scheduleRender(); return; }
  if (act === "tool-add") {
    state.toolbarItems = state.toolbarItems.concat(el.dataset.id);
    saveWorkspace();
    scheduleRender();
    return;
  }
  if (act === "customize-done") { state.customize = false; scheduleRender(); return; }
  if (act === "save-default") { saveWorkspace(); toast("已保存为默认"); return; }
  if (act === "opt-path") { state.pathColumn = el.checked; scheduleRender(); return; }
  if (act === "opt-hidden") { activePane().showHidden = el.checked; scheduleRender(); return; }
}

document.addEventListener("click", (event) => {
  const el = event.target.closest("[data-act]");
  if (!el) {
    if (event.target.closest("[data-popup]")) return;
    let changed = false;
    if (state.menu && !state.menu.guard) { state.menu = null; changed = true; }
    if (state.popover) { state.popover = null; changed = true; }
    if (state.context) { state.context = null; changed = true; }
    if (changed) scheduleRender();
    return;
  }
  if (el.dataset.act === "path-input" || el.dataset.act === "filter" || el.dataset.act === "rename-input" || el.dataset.act === "icon-size" || el.dataset.act === "text-size") return;
  handle(el, event);
});

document.addEventListener("dblclick", (event) => {
  const el = event.target.closest("[data-act='row']");
  if (!el) return;
  const index = Number(el.dataset.pane);
  openEntry(index, dec(el.dataset.path), el.dataset.dir === "1");
});

document.addEventListener("contextmenu", (event) => {
  const row = event.target.closest("[data-act='row']");
  const pane = event.target.closest("[data-pane]");
  if (!pane) return;
  event.preventDefault();
  const index = Number(pane.dataset.pane);
  setActive(index);
  if (row) selectRow(index, dec(row.dataset.name), event);
  state.context = { x: event.clientX, y: event.clientY };
  state.menu = null;
  scheduleRender();
});

document.addEventListener("input", (event) => {
  const el = event.target;
  if (event.isComposing) return;
  if (el.dataset.act === "filter") {
    const index = Number(el.dataset.pane);
    const pane = state.panes[index];
    pane.filter = el.value;
    clearTimeout(pane.filterTimer);
    pane.filterTimer = setTimeout(scheduleRender, 80);
  } else if (el.dataset.act === "path-input") {
    const index = Number(el.dataset.pane);
    state.panes[index].editValue = el.value;
    scheduleComplete(index);
  } else if (el.dataset.act === "rename-input") {
    state.panes[Number(el.dataset.pane)].renameValue = el.value;
  } else if (el.dataset.act === "icon-size") {
    state.iconSize = Number(el.value);
    applyTheme();
    document.querySelectorAll(".file-icon svg, .glyph").forEach((node) => {
      node.setAttribute("width", state.iconSize);
      node.setAttribute("height", state.iconSize);
    });
  } else if (el.dataset.act === "text-size") {
    state.textSize = Number(el.value);
    applyTheme();
  }
});

document.addEventListener("change", (event) => {
  const el = event.target;
  if (el.dataset.act === "icon-size" || el.dataset.act === "text-size") saveWorkspace();
  if (el.dataset.act === "opt-path" || el.dataset.act === "opt-hidden" || el.dataset.act === "conflict-all") handle(el, event);
});

document.addEventListener("keydown", (event) => {
  if (event.key === "Alt") state.altDown = true;
  const typing = event.target.matches("input, textarea");
  const mod = event.metaKey || event.ctrlKey;
  if (event.key === "Escape") {
    state.menu = null;
    state.popover = null;
    state.context = null;
    state.dialog = null;
    state.sheet = false;
    if (state.cut) state.cut = null;
    state.panes.forEach((pane) => { pane.editing = false; pane.renaming = null; });
    scheduleRender();
    return;
  }
  if (typing && event.target.dataset.act === "path-input") {
    const index = Number(event.target.dataset.pane);
    const pane = state.panes[index];
    if (event.key === "Enter") {
      event.preventDefault();
      const value = pane.editValue;
      pane.editing = false;
      goInput(index, value);
      return;
    }
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      const step = event.key === "ArrowDown" ? 1 : -1;
      pane.suggestIndex = Math.max(0, Math.min(pane.suggest.length - 1, pane.suggestIndex + step));
      scheduleRender();
      return;
    }
    if (event.key === "Tab" && pane.suggest.length) {
      event.preventDefault();
      pane.editValue = pane.suggest[pane.suggestIndex].path;
      state.focus = { id: "path-edit-" + index };
      scheduleRender();
      scheduleComplete(index);
    }
    return;
  }
  if (typing && event.target.dataset.act === "rename-input") {
    if (event.key === "Enter") {
      event.preventDefault();
      commitRename(Number(event.target.dataset.pane));
    }
    return;
  }
  if (typing && event.target.dataset.act === "filter" && event.key === "Enter") {
    event.preventDefault();
    doSearch(Number(event.target.dataset.pane));
    return;
  }
  if (typing) return;
  if (mod && event.shiftKey && event.key.toLowerCase() === "c") { event.preventDefault(); copyActivePath(); return; }
  if (mod && event.shiftKey && event.key.toLowerCase() === "n") { event.preventDefault(); createItem(state.active, true); return; }
  if (mod && event.altKey && event.key.toLowerCase() === "n") { event.preventDefault(); createItem(state.active, false); return; }
  if (mod && event.key.toLowerCase() === "l") { event.preventDefault(); beginEdit(state.active); return; }
  if (mod && event.shiftKey && event.key.toLowerCase() === "g") { event.preventDefault(); beginEdit(state.active); return; }
  if (mod && ["1", "2", "3", "4"].includes(event.key)) {
    event.preventDefault();
    chooseView(state.active, ["icon", "list", "column", "gallery"][Number(event.key) - 1]);
    return;
  }
  if (event.altKey && ["1", "2", "3"].includes(event.key)) {
    const n = Number(event.key) - 1;
    if (n < state.paneCount) { setActive(n); scheduleRender(); }
    return;
  }
  if (mod && event.shiftKey && event.key === "ArrowRight") { event.preventDefault(); sendToOther(event.altKey ? "move" : "copy"); return; }
  if (mod && event.shiftKey && event.key === "ArrowLeft") { event.preventDefault(); setActive(Math.max(0, state.active - 1)); scheduleRender(); return; }
  if (mod && event.key === "ArrowUp") { event.preventDefault(); navigate(state.active, parentPath(activePane().path)); return; }
  if (mod && event.key === "[") { event.preventDefault(); handle({ dataset: { act: "back", pane: String(state.active) } }, event); return; }
  if (mod && event.key === "]") { event.preventDefault(); handle({ dataset: { act: "forward", pane: String(state.active) } }, event); return; }
  if (mod && event.key.toLowerCase() === "x") { event.preventDefault(); cutSelection(); scheduleRender(); return; }
  if (mod && event.key.toLowerCase() === "c") { event.preventDefault(); copySelection(); return; }
  if (mod && event.key.toLowerCase() === "v") { event.preventDefault(); pasteInto(state.active); return; }
  if (mod && event.key.toLowerCase() === "a") { event.preventDefault(); selectAll(state.active); scheduleRender(); return; }
  if (mod && event.key.toLowerCase() === "o") { event.preventDefault(); openSelected(); return; }
  if (mod && event.key.toLowerCase() === "j") { event.preventDefault(); state.popover = { type: "options", x: 72, y: 64 }; scheduleRender(); return; }
  if (event.key === "F2") { event.preventDefault(); startRename(state.active); return; }
  if (event.key === "Enter") {
    const paths = selectedPaths(state.active);
    if (paths.length === 1) openSelected();
    return;
  }
  if (event.key === "ArrowDown" || event.key === "ArrowUp") {
    event.preventDefault();
    moveCursor(event.key === "ArrowDown" ? 1 : -1, event.shiftKey);
  }
});

function moveCursor(step, extend) {
  const pane = activePane();
  const rows = sortedEntries(pane);
  if (!rows.length) return;
  const current = rows.findIndex((row) => pane.selected.includes(row.name));
  const next = Math.max(0, Math.min(rows.length - 1, (current < 0 ? 0 : current) + step));
  if (extend && pane.anchor) {
    selectRow(state.active, rows[next].name, { shiftKey: true });
  } else {
    pane.selected = [rows[next].name];
    pane.anchor = rows[next].name;
  }
  scheduleRender();
}

document.addEventListener("keyup", (event) => {
  if (event.key === "Alt") state.altDown = false;
});

document.addEventListener("dragstart", (event) => {
  const row = event.target.closest("[data-path]");
  if (!row) return;
  const path = dec(row.dataset.path);
  const paneEl = row.closest("[data-pane]");
  const index = paneEl ? Number(paneEl.dataset.pane) : state.active;
  let paths = selectedPaths(index);
  if (!paths.includes(path)) paths = [path];
  if (row.dataset.act === "proxy") paths = [path];
  event.dataTransfer.setData("text/plain", JSON.stringify({ paths, proxy: row.dataset.act === "proxy" }));
  event.dataTransfer.effectAllowed = "copyMove";
  state.dragPaths = paths;
});

document.addEventListener("dragover", (event) => {
  const pane = event.target.closest(".pane");
  if (!pane || !state.dragPaths) return;
  event.preventDefault();
  event.dataTransfer.dropEffect = event.altKey ? "copy" : "move";
  document.querySelectorAll(".is-drop").forEach((node) => node.classList.remove("is-drop"));
  const folder = event.target.closest(".row[data-dir='1'], .tile[data-dir='1']");
  (folder || pane).classList.add("is-drop");
  let badge = document.getElementById("drag-badge");
  if (!badge) {
    badge = document.createElement("div");
    badge.id = "drag-badge";
    badge.className = "drag-badge";
    document.body.appendChild(badge);
  }
  const which = pane.dataset.pane === "0" ? "左栏" : pane.dataset.pane === "1" ? "右栏" : "此栏";
  badge.textContent = (event.altKey ? "复制到" : "移动到") + which;
  badge.style.left = (event.clientX + 14) + "px";
  badge.style.top = (event.clientY + 16) + "px";
});

document.addEventListener("drop", (event) => {
  const pane = event.target.closest(".pane");
  const badge = document.getElementById("drag-badge");
  if (badge) badge.remove();
  document.querySelectorAll(".is-drop").forEach((node) => node.classList.remove("is-drop"));
  if (!pane) return;
  event.preventDefault();
  let payload = null;
  try { payload = JSON.parse(event.dataTransfer.getData("text/plain")); } catch (err) { payload = null; }
  if (!payload || !payload.paths) return;
  const index = Number(pane.dataset.pane);
  if (payload.proxy) {
    navigate(index, payload.paths[0]);
    return;
  }
  const folder = event.target.closest(".row[data-dir='1'], .tile[data-dir='1']");
  const dest = folder ? dec(folder.dataset.path) : state.panes[index].path;
  transfer((event.altKey || state.altDown) ? "copy" : "move", payload.paths, dest);
  state.dragPaths = null;
});

document.addEventListener("dragend", () => {
  const badge = document.getElementById("drag-badge");
  if (badge) badge.remove();
  state.dragPaths = null;
});

function watchWidth() {
  const apply = () => {
    const narrow = window.innerWidth < 860;
    if (narrow !== state.narrow) {
      state.narrow = narrow;
      if (narrow) state.selectionMode = true;
      scheduleRender();
    }
  };
  apply();
  window.addEventListener("resize", apply);
}

async function boot() {
  state.narrow = window.innerWidth < 860;
  if (state.narrow) state.selectionMode = true;
  const data = await api("/api/bootstrap");
  if (data.error) {
    state.bootError = data.error;
    render();
    return;
  }
  state.boot = data;
  const prefs = loadPrefs();
  const migratePath = (path) => path && data.demo && path.startsWith("/tmp/alongside-files")
    ? data.demo + path.slice("/tmp/alongside-files".length)
    : path;
  if (prefs) {
    state.theme = prefs.theme || "system";
    state.iconSize = prefs.iconSize || 18;
    state.textSize = prefs.textSize || 13;
    state.pathColumn = !!prefs.pathColumn;
    state.toolbarMode = prefs.toolbarMode || "icon";
    state.toolbarOn = prefs.toolbarOn !== false;
    state.toolbarItems = Array.isArray(prefs.toolbarItems) && prefs.toolbarItems.length ? prefs.toolbarItems : DEFAULT_TOOLS.slice();
    state.sidebar = prefs.sidebar !== false;
    state.pathBar = prefs.pathBar !== false;
    state.statusBar = prefs.statusBar !== false;
    state.paneCount = prefs.paneCount || 2;
    if (!state.narrow && prefs.selectionMode) state.selectionMode = true;
  }
  const saved = prefs && Array.isArray(prefs.panes) ? prefs.panes : [];
  const left = migratePath((saved[0] && saved[0].path)) || data.left;
  const right = migratePath((saved[1] && saved[1].path)) || data.right;
  state.panes = [makePane(left), makePane(right)];
  if ((saved[2] && saved[2].path) || state.paneCount > 2) state.panes.push(makePane(migratePath((saved[2] && saved[2].path)) || data.right));
  saved.forEach((item, i) => {
    if (!state.panes[i] || !item) return;
    state.panes[i].view = item.view || "list";
    state.panes[i].showHidden = !!item.showHidden;
    state.panes[i].sortKey = item.sortKey || "name";
    state.panes[i].sortDir = item.sortDir || 1;
  });
  state.active = Math.min(prefs && prefs.active || 0, state.paneCount - 1);
  watchWidth();
  render();
  await Promise.all(visiblePanes().map((_, i) => loadPane(i)));
}

boot().catch((err) => {
  state.bootError = "打不开工作台";
  render();
  console.error(err);
});
