// Shared helpers for every page. Data comes from data.js (window.DASH), written by the build script.
const SH = (() => {
  const SEV = ["CRITICAL", "HIGH", "MEDIUM", "LOW", "INFORMATIONAL"];
  const SEV_COLOR = { CRITICAL: "#ff4d6d", HIGH: "#ff8a3d", MEDIUM: "#ffd166", LOW: "#4cc9f0", INFORMATIONAL: "#94a3b8" };
  const RANK = Object.fromEntries(SEV.map((s, i) => [s, i]));
  const SECURITY_RE = /GuardDuty|Inspector|Security Hub|AWS Config|CloudTrail|Macie|Detective/i;
  const PAGES = [
    { id: "clients", href: "/portfolio.html", label: "Clients" },
    { id: "overview", href: "/", label: "Overview" },
    { id: "security", href: "/security.html", label: "Security" },
    { id: "cost", href: "/cost.html", label: "Cost" },
    { id: "inventory", href: "/inventory.html", label: "Inventory" },
    { id: "audit", href: "/audit.html", label: "Audit" },
    { id: "services", href: "/services.html", label: "Services" },
  ];
  const esc = s => String(s ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const money = n => new Intl.NumberFormat("en-US", { style: "currency", currency: "USD", maximumFractionDigits: 2 }).format(n || 0);
  const fmtDate = s => s ? new Date(s).toLocaleString() : "";
  const friendly = t => String(t || "").replace("AWS::", "").replace("::", " · ");
  const maskAcct = a => a ? "Account ••••" + String(a).slice(-4) : "";
  const monthStart = () => { const n = new Date(); return `${n.getFullYear()}-${String(n.getMonth() + 1).padStart(2, "0")}-01`; };
  const sevCounts = arr => arr.reduce((m, f) => { m[f.severity] = (m[f.severity] || 0) + 1; return m; }, {});
  const data = () => window.DASH || { meta: {}, findings: [], cost: { ok: true, rows: [], usage: [] }, inventory: { ok: true, items: [] } };

  // Theme: dark is the default. The choice is remembered in this browser.
  function currentTheme() { return document.documentElement.getAttribute("data-theme") === "light" ? "light" : "dark"; }
  function setTheme(t) {
    if (t === "light") document.documentElement.setAttribute("data-theme", "light");
    else document.documentElement.removeAttribute("data-theme");
    try { localStorage.setItem("sh-theme", t); } catch (e) { /* storage blocked: keep the session choice */ }
  }
  try { if (localStorage.getItem("sh-theme") === "light") document.documentElement.setAttribute("data-theme", "light"); } catch (e) { /* ignore */ }

  const animated = new Set();
  function countUp(el, to, key) {
    if (!el) return;
    if (animated.has(key)) { el.textContent = Number(to).toLocaleString(); return; }
    animated.add(key);
    const t0 = performance.now(), dur = 900;
    const step = t => {
      const p = Math.min(1, (t - t0) / dur), e = 1 - Math.pow(1 - p, 3);
      el.textContent = Math.round(to * e).toLocaleString();
      if (p < 1) requestAnimationFrame(step);
    };
    requestAnimationFrame(step);
  }
  function animateBars(root = document) {
    requestAnimationFrame(() => {
      root.querySelectorAll("[data-w]").forEach(el => el.style.width = el.dataset.w + "%");
      root.querySelectorAll("[data-h]").forEach(el => el.style.height = el.dataset.h + "%");
    });
  }
  function kpi(label, value, sub, accent) {
    return `<div class="kpi" style="--accent:${accent}"><div class="v">${value}</div><div class="k">${label}</div>${sub ? `<div class="s">${sub}</div>` : ""}</div>`;
  }
  function risk(findings) {
    const c = sevCounts(findings);
    return Math.min(100, Math.round(5 * (c.CRITICAL || 0) + 2 * (c.HIGH || 0) + (c.MEDIUM || 0) + 0.2 * (c.LOW || 0)));
  }
  function setGauge(valueId, numId, labelId, r) {
    const ring = document.getElementById(valueId);
    const color = r < 25 ? "#34d399" : r < 50 ? "#fbbf24" : "#ff4d6d";
    if (ring) { ring.style.stroke = color; requestAnimationFrame(() => ring.style.strokeDashoffset = (339.3 * (1 - Math.min(r, 100) / 100)).toFixed(1)); }
    countUp(document.getElementById(numId), r, "gauge-" + numId);
    const lbl = document.getElementById(labelId);
    if (lbl) lbl.textContent = r < 25 ? "Risk index · low" : r < 50 ? "Risk index · moderate" : "Risk index · high";
  }
  function nav(active) {
    const el = document.getElementById("topbar");
    if (!el) return;
    const meta = data().meta || {};
    el.innerHTML = `
      <a class="brand" href="/" aria-label="Shellkode home"><img src="/assets/shellkode-logo.png" alt="Shellkode"></a>
      <nav class="nav">${PAGES.map(p => `<a href="${p.href}" class="${p.id === active ? "active" : ""}">${p.label}</a>`).join("")}</nav>
      <div class="spacer"></div>
      <div class="who">${esc(maskAcct(meta.account))} · ${esc(meta.region || "")}</div>
      <button class="btn" id="themeBtn" type="button" aria-label="Switch theme"></button>
      <button class="btn" id="logoutBtn">Sign out</button>`;
    const themeBtn = document.getElementById("themeBtn");
    const paintThemeButton = () => { themeBtn.textContent = currentTheme() === "light" ? "Dark mode" : "Light mode"; };
    paintThemeButton();
    themeBtn.onclick = () => { setTheme(currentTheme() === "light" ? "dark" : "light"); paintThemeButton(); };
    document.getElementById("logoutBtn").onclick = async () => {
      try { await fetch("/auth/logout", { method: "POST", credentials: "same-origin" }); } catch (e) { /* ignore */ }
      location.href = "/login.html";
    };
  }
  function modal() {
    let ov = document.getElementById("ov");
    if (!ov) {
      ov = document.createElement("div");
      ov.id = "ov"; ov.className = "ov";
      ov.innerHTML = `<div class="modal" id="modal" role="dialog" aria-modal="true"></div>`;
      document.body.appendChild(ov);
    }
    ov.addEventListener("click", e => { if (e.target.id === "ov") close(); });
    document.addEventListener("keydown", e => { if (e.key === "Escape") close(); });
    function close() { ov.classList.remove("open"); }
    return { el: document.getElementById("modal"), open: html => { document.getElementById("modal").innerHTML = html; ov.classList.add("open"); }, close };
  }
  return { SEV, SEV_COLOR, RANK, SECURITY_RE, esc, money, fmtDate, friendly, maskAcct, monthStart, sevCounts, data, countUp, animateBars, kpi, risk, setGauge, nav, modal };
})();
