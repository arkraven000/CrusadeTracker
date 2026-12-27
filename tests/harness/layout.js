/* Runs in a browser page. Lays out a TTS XML UI table the way Unity's
 * LayoutGroups do (which is what TTS uses) and paints it with absolutely
 * positioned divs. Also returns a list of layout problems.
 * Reference: https://api.tabletopsimulator.com/ui/ */
(() => {
  const NAMED = { White: "#FFFFFF", Brown: "#713B17", Red: "#DA1918", Orange: "#F4641D", Yellow: "#E7E52C", Green: "#31B32B", Teal: "#21B19B", Blue: "#1F87FF", Purple: "#A020F0", Pink: "#F570CE", Grey: "#AAAAAA", Black: "#3F3F3F", clear: "rgba(0,0,0,0)" };
  const LAYOUT = new Set(["VerticalLayout", "HorizontalLayout"]);
  const TAGS = new Set(["Panel", "VerticalLayout", "HorizontalLayout", "Text", "Button", "InputField", "Image", "Defaults", "Toggle", "Dropdown", "Option", "GridLayout", "VerticalScrollView", "ProgressBar", "TableLayout", "Row", "Cell"]);
  const cv = document.createElement("canvas").getContext("2d");
  let issues, viewer;
  const num = (v, d) => (v === undefined || v === null || v === "" || isNaN(parseFloat(v)) ? d : parseFloat(v));
  const bool = (v, d) => (v === undefined ? d : /^(true|1)$/i.test(String(v)));
  function color(c) {
    if (!c) return null;
    c = String(c).trim();
    if (NAMED[c]) return NAMED[c];
    const m = c.match(/^rgba?\(([^)]+)\)$/);
    // TTS channels are 0-1 floats; anything larger saturates.
    if (m) { const p = m[1].split(",").map((x) => Math.max(0, Math.min(1, parseFloat(x)))); return `rgba(${p.slice(0, 3).map((x) => Math.round(x * 255)).join(",")},${p[3] === undefined ? 1 : p[3]})`; }
    if (/^#([0-9a-f]{6}|[0-9a-f]{8})$/i.test(c)) return c;
    issues.push({ kind: "bad-colour", detail: c });
    return null;
  }
  const label = (n) => (n.attributes.id || n.tag) + (n.attributes.text ? ` "${String(n.attributes.text).slice(0, 40)}"` : "");
  const textOf = (n) => (n.attributes.text !== undefined ? String(n.attributes.text) : n.value ? String(n.value).trim().replace(/\s+/g, " ") : "");
  const fontOf = (n) => { const s = n.attributes.fontStyle || ""; return `${/Italic/.test(s) ? "italic " : ""}${/Bold/.test(s) ? "bold " : ""}${num(n.attributes.fontSize, 14)}px Arial, "Liberation Sans", sans-serif`; };
  const lineH = (n) => num(n.attributes.fontSize, 14) * 1.15;
  function wrap(n, width) {
    cv.font = fontOf(n);
    const lines = [];
    for (const para of textOf(n).split("\n")) {
      let line = "";
      for (const word of para.split(" ")) {
        const t = line ? line + " " + word : word;
        if (cv.measureText(t).width > width + 0.5 && line) { lines.push(line); line = word; } else line = t;
      }
      lines.push(line);
    }
    return lines;
  }
  const kids = (n) => (n.children || []).filter((c) => { c.attributes = c.attributes || {}; if (c.tag === "Defaults" || c.tag === "Option") return false; if (!bool(c.attributes.active, true)) return false; const v = c.attributes.visibility; return !v || !viewer || v.split("|").includes(viewer); });
  const pad = (n) => { const p = String(n.attributes.padding || "0 0 0 0").trim().split(/[\s,]+/).map(Number); return p.length === 4 ? p : [p[0], p[0], p[0], p[0]]; };
  const isGroup = (n) => LAYOUT.has(n.tag) || (n.tag === "Panel" && n.attributes.padding !== undefined);
  // [min, preferred, flexible] on an axis (0 = x, 1 = y)
  function sizes(n, ax, w) {
    const A = n.attributes, s = ax ? "Height" : "Width";
    let min = 0, pref = 0, flex = 0;
    if (isGroup(n)) {
      const p = pad(n), pp = ax ? p[2] + p[3] : p[0] + p[1], along = (n.tag === "VerticalLayout") === !!ax && n.tag !== "Panel";
      const cs = kids(n), sp = num(A.spacing, 0), force = bool(A["childForceExpand" + s], true);
      for (const c of cs) {
        let [a, b, f] = sizes(c, ax, w);
        if (force) f = Math.max(f, 1);
        if (along) { min += a + sp; pref += b + sp; flex += f; } else { min = Math.max(min, a); pref = Math.max(pref, b); flex = Math.max(flex, f); }
      }
      if (along && cs.length) { min -= sp; pref -= sp; }
      min += pp; pref += pp;
    } else if (n.tag === "Text") {
      cv.font = fontOf(n);
      pref = ax ? wrap(n, n._w || 1e9).length * lineH(n) : Math.max(...textOf(n).split("\n").map((t) => cv.measureText(t).width));
    }
    min = num(A["min" + s], min); pref = Math.max(min, num(A["preferred" + s], pref)); flex = num(A["flexible" + s], flex);
    return [min, pref, flex];
  }
  function place(n, x, y, w, h, parent) {
    Object.assign(n, { _x: x, _y: y, _w: w, _h: h, _p: parent });
    if (!TAGS.has(n.tag)) issues.push({ kind: "unknown-tag", detail: n.tag });
    const cs = kids(n);
    if (!isGroup(n)) {
      for (const c of cs) {
        const A = c.attributes, dim = (v, p) => (v === undefined ? p : String(v).endsWith("%") ? (parseFloat(v) / 100) * p : parseFloat(v));
        const cw = dim(A.width, w), ch = dim(A.height, h), al = A.rectAlignment || "MiddleCenter", o = String(A.offsetXY || "0 0").split(/[\s,]+/).map(Number);
        const cx = /Left/.test(al) ? 0 : /Right/.test(al) ? w - cw : (w - cw) / 2, cy = /Upper/.test(al) ? 0 : /Lower/.test(al) ? h - ch : (h - ch) / 2;
        place(c, x + cx + o[0], y + cy - o[1], cw, ch, n);
      }
      return;
    }
    const p = pad(n), sp = num(n.attributes.spacing, 0), vert = n.tag === "VerticalLayout", al = n.attributes.childAlignment || "UpperLeft";
    for (const c of cs) for (const k of ["width", "height"]) if (c.attributes[k] !== undefined) issues.push({ kind: "ignored-size", detail: `${label(c)}: ${k} has no effect inside ${n.tag}` });
    const res = cs.map(() => [0, 0, 0, 0]);
    for (const ax of [0, 1]) {
      const size = ax ? h : w, p0 = ax ? p[2] : p[0], pp = ax ? p[2] + p[3] : p[0] + p[1], force = bool(n.attributes["childForceExpand" + (ax ? "Height" : "Width")], true);
      const frac = ax ? (/Upper/.test(al) ? 0 : /Lower/.test(al) ? 1 : 0.5) : /Left/.test(al) ? 0 : /Right/.test(al) ? 1 : 0.5;
      if (ax) cs.forEach((c, i) => { c._w = res[i][2]; });
      const ss = cs.map((c) => { const s = sizes(c, ax); if (force) s[2] = Math.max(s[2], 1); return s; });
      if (n.tag !== "Panel" && vert === !!ax) {
        const tmin = ss.reduce((a, s) => a + s[0], 0) + sp * Math.max(0, cs.length - 1) + pp, tpref = ss.reduce((a, s) => a + s[1], 0) + sp * Math.max(0, cs.length - 1) + pp, tflex = ss.reduce((a, s) => a + s[2], 0);
        if (tmin > size + 1) issues.push({ kind: "overflow", detail: `${label(n)}: children need ${Math.round(tmin)}px of ${Math.round(size)}px ${ax ? "height" : "width"}` });
        else if (tpref > size + 1) issues.push({ kind: "squeezed", detail: `${label(n)}: children want ${Math.round(tpref)}px of ${Math.round(size)}px ${ax ? "height" : "width"} (first: ${cs[0] && label(cs[0])})` });
        let pos = p0, mult = 0;
        if (size > tpref) { if (tflex === 0) pos += (size - tpref) * frac; else mult = (size - tpref) / tflex; }
        const lerp = tpref !== tmin ? Math.max(0, Math.min(1, (size - tmin) / (tpref - tmin))) : 0;
        ss.forEach((s, i) => { const sz = s[0] + (s[1] - s[0]) * lerp + s[2] * mult; res[i][ax] = pos; res[i][ax + 2] = sz; pos += sz + sp; });
      } else {
        const inner = size - pp;
        ss.forEach((s, i) => { const sz = Math.max(s[0], Math.min(inner, s[2] > 0 ? inner : s[1])); res[i][ax] = p0 + (inner - sz) * frac; res[i][ax + 2] = sz; });
      }
    }
    cs.forEach((c, i) => place(c, x + res[i][0], y + res[i][1], res[i][2], res[i][3], n));
  }
  function rgba(c) { const d = document.createElement("div"); d.style.color = c; document.body.append(d); const m = getComputedStyle(d).color.match(/[\d.]+/g).map(Number); d.remove(); return m; }
  const lum = (c) => { const [r, g, b] = c.map((v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; }); return 0.2126 * r + 0.7152 * g + 0.0722 * b; };
  function paint(n, root, bg) {
    const A = n.attributes, d = document.createElement("div"), S = d.style;
    S.cssText = `position:absolute;left:${n._x}px;top:${n._y}px;width:${n._w}px;height:${n._h}px;box-sizing:border-box;`;
    const btn = n.tag === "Button" || n.tag === "InputField", off = btn && !bool(A.interactable, true);
    let fill = null;
    if (btn) fill = color(String(A.colors || "#FFFFFF|#FFFFFF|#C8C8C8|rgba(0.78,0.78,0.78,0.5)").split("|")[off ? 3 : 0]);
    else if (n.tag === "Dropdown") fill = color(A.color) || "#FFFFFF";
    else if (n.tag !== "Text" && n.tag !== "Toggle") fill = color(A.color);
    if (fill) { S.background = fill; const f = rgba(fill), a = f[3] === undefined ? 1 : f[3]; bg = bg.map((v, i) => v * (1 - a) + f[i] * a); }
    if (A.outline) S.boxShadow = `inset 0 0 0 1px ${color(A.outline)}`;
    if (btn) S.borderRadius = "3px";
    root.append(d);
    if (n._p && isGroup(n._p) && (n._w < 1 || n._h < 1) && (n.tag !== "Panel" || kids(n).length)) issues.push({ kind: "collapsed", detail: `${label(n)} is ${Math.round(n._w)}x${Math.round(n._h)}` });
    if (n._p && (n._x < n._p._x - 1 || n._y < n._p._y - 1 || n._x + n._w > n._p._x + n._p._w + 1 || n._y + n._h > n._p._y + n._p._h + 1)) issues.push({ kind: "outside-parent", detail: label(n) });
    let txt = textOf(n), ph = false;
    if (n.tag === "InputField" && !txt && A.placeholder) { txt = String(A.placeholder); ph = true; }
    if (n.tag === "Dropdown") txt = textOf((n.children || []).find((c) => c.tag === "Option") || { attributes: {} }) + "  ▾";
    if (txt && n.tag !== "VerticalLayout" && n.tag !== "HorizontalLayout") {
      const isT = n.tag === "Text", probe = { attributes: { ...A, text: txt } }, bp = n.tag === "Button" ? pad(n) : [0, 0, 0, 0], inset = n.tag === "InputField" ? 8 : bp[0], w = n._w - inset - (n.tag === "InputField" ? 8 : bp[1]);
      const lines = (A.horizontalOverflow || (btn ? "Wrap" : "Overflow")) === "Wrap" ? wrap(probe, w) : txt.split("\n");
      const lh = lineH(n), max = A.verticalOverflow === "Overflow" ? 1e9 : Math.max(1, Math.floor((n._h + 3) / lh)), shown = lines.slice(0, max);
      cv.font = fontOf(n);
      const wide = Math.max(...lines.map((l) => cv.measureText(l).width));
      if (n.tag !== "InputField" && (lines.length > max || lh > n._h + 3)) issues.push({ kind: "text-cut", detail: `${label(n)}: ${lines.length} lines, room for ${n._h < lh - 3 ? 0 : max}` });
      if (n.tag !== "InputField" && wide > w + 1) issues.push({ kind: "text-too-wide", detail: `${label(n)}: ${Math.round(wide)}px in ${Math.round(w)}px` });
      const al = (isT ? A.alignment || "MiddleCenter" : n.tag === "InputField" ? A.alignment || "UpperLeft" : A.textAlignment || (n.tag === "Button" ? "UpperLeft" : "MiddleLeft"));
      const fg = color((isT ? A.color : A.textColor) || (n.tag === "Toggle" || n.tag === "Dropdown" ? "#000000" : "#323232"));
      const t = document.createElement("div");
      t.style.cssText = `position:absolute;left:${inset}px;right:${n._w - inset - w}px;white-space:pre;font:${fontOf(n)};line-height:${lh}px;color:${fg};opacity:${ph ? 0.5 : 1};text-align:${/Left/.test(al) ? "left" : /Right/.test(al) ? "right" : "center"};top:${/Upper/.test(al) ? (n.tag === "InputField" ? 7 : 0) : /Lower/.test(al) ? n._h - lh * shown.length : (n._h - lh * shown.length) / 2}px`;
      t.textContent = shown.join("\n");
      d.append(t);
      if (!ph && !off) { const l1 = lum(rgba(fg).slice(0, 3)), l2 = lum(bg.slice(0, 3)), r = (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05); if (r < 4.5) issues.push({ kind: "low-contrast", detail: `${label(n)}: ${r.toFixed(1)}:1` }); }
    }
    for (const c of kids(n)) paint(c, root, bg);
  }
  window.renderTTS = (nodes, opts) => {
    issues = []; viewer = opts.viewer;
    document.body.innerHTML = "";
    const root = { tag: "Panel", attributes: {}, children: nodes };
    place(root, 0, 0, opts.width, opts.height, null);
    for (const c of kids(root)) paint(c, document.body, [40, 44, 40]);
    const seen = new Set();
    return issues.filter((i) => { const k = i.kind + i.detail; if (seen.has(k)) return false; seen.add(k); return true; });
  };
  // Parse raw TTS XML (applying <Defaults>) into the same table shape.
  window.parseTTS = (xml) => {
    const doc = new DOMParser().parseFromString(`<r>${xml}</r>`, "text/xml"), err = doc.querySelector("parsererror");
    if (err) throw new Error(err.textContent);
    const defs = {};
    const conv = (e) => {
      if (e.tagName === "Defaults") { for (const c of e.children) defs[c.tagName] = Object.fromEntries([...c.attributes].map((a) => [a.name, a.value])); return { tag: "Defaults", attributes: {}, children: [] }; }
      const own = Object.fromEntries([...e.attributes].map((a) => [a.name, a.value])), ch = [...e.children].map(conv);
      return { tag: e.tagName, attributes: { ...defs[e.tagName], ...own }, value: ch.length ? undefined : e.textContent, children: ch };
    };
    return [...doc.documentElement.children].map(conv);
  };
})();
