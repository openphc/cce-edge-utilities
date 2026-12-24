// The demonstration's pages: facility A (the seeker), facility B (the provider) and the centre. The
// server says which one this host is (/api/page). The data is fetched every 2 s and the page redrawn
// only when it changed; the countdowns tick every second in place, so a click is never lost to a redraw.
"use strict";

const PARTIES = {
  a: { badge: "A", name: "Facility A · Spice HMIS", role: "Seeker: refers the patient", link: "a" },
  b: { badge: "B", name: "Facility B · OpenMRS", role: "Provider: receives the patient", link: "b" },
  centre: { badge: "C", name: "Case management centre", role: "Receives escalations", link: "centre" },
};

const STEPS = {
  placed: "Placed by A",
  received: "Received by B",
  declined: "Declined by B",
  accepted: "Accepted by B",
  attended: "Patient attended",
  completed: "Completed",
  cancelled: "Cancelled",
};

const MOVES = {
  receipt: "Confirm receipt",
  decline: "Decline",
  accept: "Accept",
  attended: "Patient attended",
  close: "Close referral",
  cancel: "Cancel",
};

let party = null;
let skew = 0;           // server time minus this browser's
let lastData = null;    // the JSON last drawn
let page = null;
const pending = new Set();
let busy = false;

// ---------------------------------------------------------------- helpers
const esc = (v) => String(v ?? "").replace(/[&<>"']/g, (c) =>
  ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const now = () => Date.now() + skew;
const ms = (t) => (t ? Date.parse(t) : null);
const clock = (t) => (t ? new Date(ms(t)).toLocaleTimeString([], { hour12: false }) : "");
function mmss(millis) {
  const s = Math.max(0, Math.round(Math.abs(millis) / 1000));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
}
const rel = (t, base) => (t && base ? `+${mmss(ms(t) - ms(base))}` : "");

function toast(text, bad) {
  const el = document.createElement("div");
  el.className = "toast" + (bad ? " bad" : "");
  el.textContent = text;
  document.getElementById("toasts").appendChild(el);
  setTimeout(() => el.remove(), bad ? 9000 : 5000);
}

async function act(url, label) {
  if (pending.has(url)) return;
  pending.add(url);
  draw(true);
  try {
    const response = await fetch(url, { method: "POST" });
    const body = await response.json().catch(() => ({}));
    if (!response.ok) {
      toast(`${label}: ${body.error || response.status}`, true);
    } else if (body.ok === false) {
      toast(`${label}: ${body.message || body.detail || "not acknowledged"}`, true);
    } else {
      toast(body.message || `${label}: ${body.detail || "done"}`);
    }
  } catch (e) {
    toast(`${label}: ${e.message}`, true);
  } finally {
    pending.delete(url);
    await refresh();
  }
}

function button(url, label, cls = "", confirmText = "") {
  const dis = pending.has(url) ? " disabled" : "";
  return `<button class="btn ${cls}" data-url="${esc(url)}" data-label="${esc(label)}"` +
    `${confirmText ? ` data-confirm="${esc(confirmText)}"` : ""}${dis}>${esc(label)}</button>`;
}

document.addEventListener("click", (e) => {
  const b = e.target.closest("button[data-url]");
  if (!b || b.disabled) return;
  if (b.dataset.confirm && !window.confirm(b.dataset.confirm)) return;
  act(b.dataset.url, b.dataset.label);
});

// ---------------------------------------------------------------- the ticking parts
function tick() {
  document.getElementById("clock").textContent = new Date(now()).toLocaleTimeString([], { hour12: false });
  for (const el of document.querySelectorAll(".tick")) {
    const t = ms(el.dataset.t);
    const d = t - now();
    switch (el.dataset.kind) {
      case "since": el.textContent = `+${mmss(now() - t)}`; break;
      case "due": el.textContent = d > 0 ? `due in ${mmss(d)}` : "deadline passed · judging"; break;
      case "overdue": el.textContent = `overdue by ${mmss(d)}`; break;
    }
  }
}

// ---------------------------------------------------------------- header
function header(data) {
  const p = PARTIES[party];
  document.body.className = `party-${party}`;
  document.getElementById("badge").textContent = p.badge;
  document.getElementById("name").textContent = p.name;
  document.getElementById("role").textContent = p.role;
  document.title = `${p.name} · CCE Edge demonstration`;
  const nav = Object.entries(PARTIES).map(([k, v]) =>
    `<a href="${esc(data.links[v.link])}" class="${k === party ? "here" : ""}">${esc(v.name)}</a>`).join("");
  document.getElementById("nav").innerHTML = nav;
  const s = data.state;
  const dots = [];
  if (s.hmis) dots.push(`<span title="${esc(s.hmis.error || "")}"><span class="dot ${s.hmis.up ? "" : "down"}"></span>HMIS</span>`);
  if (s.edge) dots.push(`<span title="${esc(s.edge.error || "")}"><span class="dot ${s.edge.up ? "" : "down"}"></span>Edge</span>`);
  document.getElementById("health").innerHTML = dots.join("");
}

// ---------------------------------------------------------------- facility A
function stepView(step, enrolledAt, ended) {
  const label = STEPS[step.action] || step.action;
  const due = step.due ? `due ${rel(step.due, enrolledAt)}` : "";
  let cls = "wait", state;
  if (step.status === "COMPLETED") {
    const late = step.sla === "OVERDUE" || step.sla === "MISSED";
    cls = late ? "late" : "ok";
    state = `${late ? "done late" : "done"} ${rel(step.done, enrolledAt)}`;
  } else if (step.sla === "MISSED") {
    cls = "bad"; state = "missed";
  } else if (step.sla === "OVERDUE") {
    cls = "warn"; state = `<span class="tick" data-kind="overdue" data-t="${esc(step.due)}"></span>`;
  } else if (ended) {
    state = "not reached";
  } else if (step.due) {
    state = `<span class="tick" data-kind="due" data-t="${esc(step.due)}"></span>`;
  } else {
    state = "waiting";
  }
  return `<div class="step ${cls}"><div class="s-name">${esc(label)}</div>` +
    `<div class="s-when">${esc(due)}</div><div class="s-state">${state}</div></div>`;
}

function messagesView(messages, base) {
  if (!messages.length) return `<p class="note">No messages yet.</p>`;
  return `<div class="msgs">` + messages.map((m) => {
    const from = m.sentBy === "A" ? "A → B" : m.sentBy === "B" ? "B → A" : esc(m.sentBy);
    return `<div class="msg"><span class="time">${esc(clock(m.sentAt))}</span><span class="dir">${from}</span>` +
      `<span class="what">${esc(m.action)}${m.lifecycleState && m.lifecycleState !== "ACTIVE" ? " " + esc(m.lifecycleState) : ""}</span>` +
      `<span class="${m.ok ? "muted" : "bad"}">${esc(m.ok ? "✓ " + rel(m.sentAt, base) : m.answer)}</span></div>`;
  }).join("") + `</div>`;
}

function deviationView(d, base) {
  const open = d.status === "OPEN";
  const cls = open ? (d.escalatedAt ? "escalated" : "open") : "";
  const pills = [
    `<span class="pill ${open ? "warn" : "ok"}">${esc(d.status)}</span>`,
    d.answer ? `<span class="pill accent">B: ${esc(d.answer)}</span>` : "",
    d.escalatedAt ? `<span class="pill bad">escalated ${esc(rel(d.escalatedAt, base))}</span>` : "",
  ].join(" ");
  const what = d.type === "NOT_RECEIVED"
    ? "B did not confirm receipt in time"
    : `expected <b>${esc(d.expected)}</b>, observed <b>${esc(d.observed)}</b>`;
  const flags = d.flags.map((f) => {
    const to = f.receiver === "centre" ? "the centre" : f.receiver;
    const st = f.status === "SENT" ? `sent ${rel(f.sentAt, base)}`
      : f.status === "FAILED" ? `failed: ${f.failure || ""}`
      : `waiting, ${f.attempts} attempt(s)`;
    return `<div class="flag"><span class="pill ${f.status === "SENT" ? "ok" : f.status === "FAILED" ? "bad" : "warn"}">${esc(f.flag)}</span>` +
      `<span>flag to ${esc(to)}</span><span class="muted">${esc(st)}</span></div>`;
  }).join("");
  return `<div class="dev ${cls}"><div class="dev-head"><span class="dev-type">${esc(d.type)}</span>` +
    `<span class="pill">${esc(d.severity)}</span><span class="muted">step ${esc(d.step || "")}</span>` +
    `<span class="grow"></span>${pills}</div>` +
    `<div class="dev-body">${what}. Judged ${esc(rel(d.judgedAt, base))}.</div>` +
    `<div class="flags">${flags || '<span class="muted">no flag yet</span>'}</div></div>`;
}

function referralPill(r) {
  const t = r.tracking;
  if (!t) return `<span class="pill">not tracked yet</span>`;
  if (r.deviations.some((d) => d.status === "OPEN" && d.escalatedAt)) return `<span class="pill bad">Escalated</span>`;
  if (r.deviations.some((d) => d.status === "OPEN")) return `<span class="pill warn">Deviation open</span>`;
  if (t.status !== "ACTIVE") return `<span class="pill accent">${esc(t.status)}</span>`;
  if (t.steps.some((s) => s.action === "completed" && s.status === "COMPLETED")) return `<span class="pill ok">Completed</span>`;
  if (t.steps.some((s) => s.action === "declined" && s.status === "COMPLETED")) return `<span class="pill accent">Declined</span>`;
  if (t.steps.some((s) => s.action === "cancelled" && s.status === "COMPLETED")) return `<span class="pill accent">Cancelled</span>`;
  return `<span class="pill ok">On track</span>`;
}

function seekerReferral(r) {
  const t = r.tracking;
  const base = t ? t.enrolledAt : r.placedAt;
  const ended = t && (t.status !== "ACTIVE" ||
    t.steps.some((s) => ["completed", "declined", "cancelled"].includes(s.action) && s.status === "COMPLETED"));
  const steps = t
    ? `<div class="steps">${t.steps.map((s) => stepView(s, t.enrolledAt, ended)).join("")}</div>`
    : `<p class="note">A's edge has not enrolled this referral yet. It does within seconds of the confirm,
       once the plan is loaded.</p>`;
  const actions = [];
  if (!ended) actions.push(button(`/api/a/referrals/${r.id}/cancel`, "Cancel referral", "danger",
    `Cancel referral ${r.id}? A sends Beckn cancel to B.`));
  if (t && t.missedShortcut) actions.push(button(`/api/a/referrals/${r.id}/missed`, "Presenter: judge missed now", "",
    "The plan allows 1 day after the deadline before acceptance is judged missed. Judge it missed now?"));
  return `<div class="card"><div class="ref-head"><span class="ref-id">${esc(r.id)}</span>` +
    `<span class="ref-meta">placed ${esc(clock(r.placedAt))} · <span class="tick" data-kind="since" data-t="${esc(r.placedAt)}"></span>` +
    `${t && t.planVersion ? ` · plan ${esc(t.planVersion)}` : ""}</span><span class="grow"></span>${referralPill(r)}</div>` +
    steps +
    (r.deviations.length ? `<h3>Deviations A's edge reported</h3>${r.deviations.map((d) => deviationView(d, base)).join("")}` : "") +
    `<h3>Beckn messages</h3>${messagesView(r.messages, r.placedAt)}` +
    (actions.length ? `<div class="actions">${actions.join("")}</div>` : "") + `</div>`;
}

function jobView(job) {
  const buttons = `<div class="actions">` +
    button("/api/jobs/privacy", "Check privacy") +
    button("/api/jobs/reset", "Clean start", "danger",
      "Clean start removes every referral, deviation and flag on A, B and the centre, and restarts them. About 2 minutes. Go on?") +
    `</div>`;
  if (!job) return buttons;
  const running = job.status === "queued" || job.status === "running";
  const pill = running ? "warn" : job.status === "passed" ? "ok" : "bad";
  let verdict = "";
  if (job.name === "privacy" && !running) {
    verdict = job.exitCode === 0
      ? `<div class="verdict ok">No patient data in either edge's tables, logs or any flag.</div>`
      : job.exitCode === 1 ? `<div class="verdict bad">Patient data found.</div>`
      : `<div class="verdict bad">The search could not run.</div>`;
  }
  if (job.name === "reset" && job.status === "passed") verdict = `<div class="verdict ok">Ready: a clean demonstration.</div>`;
  return buttons + `<h3>${esc(job.name === "reset" ? "Clean start" : "Privacy check")} ` +
    `<span class="pill ${pill}">${esc(job.status)}</span></h3>` +
    `<div class="note">${job.startedAt ? "started " + esc(clock(job.startedAt)) : ""}` +
    `${job.finishedAt ? ", finished " + esc(clock(job.finishedAt)) : ""}</div>` +
    verdict + (job.log && job.log.length ? `<div class="job-log">${esc(job.log.join("\n"))}</div>` : "");
}

function seekerPage(data) {
  const s = data.state;
  const side = `<div class="side">
    <div class="card"><h2>New referral</h2>
      <div class="patient"><div class="pname">${esc(s.patient.name)}</div><div class="mono">${esc(s.patient.identifier)}</div></div>
      <p class="note">The patient's data is A's HMIS's. It travels to B in the Beckn messages, and never reaches
      either edge or any flag.</p>
      <div class="actions">${button("/api/a/referrals", "Refer to facility B", "primary big")}</div>
    </div>
    <div class="card"><h2>The plan's deadlines</h2>
      <div class="legend">
        <span class="t">1 min</span><span>B confirms receipt</span>
        <span class="t">2 min</span><span>B accepts</span>
        <span class="t">4 min</span><span>the patient attends</span>
        <span class="t">6 min</span><span>the referral is completed</span>
      </div>
      <p class="note">A late step is a deviation: A's edge flags it to B. Missed outright, it is also escalated
      to the centre.</p>
    </div>
    <div class="card"><h2>Presenter</h2>${jobView(data.job)}</div>
  </div>`;
  const list = s.referrals.length
    ? s.referrals.map(seekerReferral).join("")
    : `<div class="empty">No referrals yet. Refer the patient to facility B to start.</div>`;
  return side + `<div class="list"><div class="section-title">Referrals, as A's edge tracks them</div>${list}</div>`;
}

// ---------------------------------------------------------------- facility B and the centre
function flagThread(t, withAnswers) {
  const latest = t.flags[t.flags.length - 1];
  const open = latest.reporterStatus === "OPEN";
  const received = t.flags.map((f) => `<div class="flag"><span class="pill ${f.reporterStatus === "OPEN" ? "warn" : "ok"}">` +
    `${esc(f.reporterStatus)}</span><span class="muted">received ${esc(clock(f.receivedAt))}</span></div>`).join("");
  const what = t.type === "NOT_RECEIVED"
    ? "B did not confirm receipt in time."
    : `Expected <b>${esc(t.expected)}</b>, observed <b>${esc(t.observed)}</b>.`;
  let answers = "";
  if (withAnswers) {
    answers = `<div class="flags"><div class="flag"><span class="pill accent">ACKNOWLEDGED</span>` +
      `<span class="muted">by B's HMIS on arrival, automatically</span></div>` +
      t.answers.map((a) => `<div class="flag"><span class="pill ${a.ok ? "accent" : "bad"}">${esc(a.respondentStatus)}</span>` +
        `<span class="muted">sent ${esc(clock(a.sentAt))}${a.ok ? "" : " · " + esc(a.detail)}</span></div>`).join("") + `</div>` +
      `<div class="actions">` +
      button(`/api/b/flags/${t.deviationId}/resolved`, "Mark resolved") +
      button(`/api/b/flags/${t.deviationId}/disputed`, "Dispute") + `</div>`;
  }
  return `<div class="dev ${open ? "open" : ""}"><div class="dev-head"><span class="dev-type">${esc(t.type)}</span>` +
    `<span class="pill">${esc(t.severity)}</span><span class="mono">${esc(t.referral)}</span>` +
    `<span class="muted">from ${esc(t.reportedBy)}</span><span class="grow"></span>` +
    `<span class="pill ${open ? "warn" : "ok"}">${esc(latest.reporterStatus)}</span></div>` +
    `<div class="dev-body">${what}</div><div class="flags">${received}</div>${answers}</div>`;
}

function providerReferral(r) {
  const mine = r.messages.filter((m) => m.ok);
  const has = (action, state) => mine.some((m) => m.action === action && (!state || m.lifecycleState === state));
  const receipt = has("on_confirm");
  const declined = has("on_confirm", "PROVIDER_CANCELLED");
  const accepted = has("on_status", "BOOKING_CONFIRMED");
  const attended = has("on_status", "ATTENDED");
  const closed = has("on_status", "CLOSED");
  const cancelled = has("on_status", "CANCELLED");
  const ended = declined || closed || cancelled;
  const state = declined ? ["Declined", "accent"] : cancelled ? ["Cancelled", "accent"] : closed ? ["Closed", "ok"]
    : attended ? ["Patient attended", "ok"] : accepted ? ["Accepted", "ok"] : receipt ? ["Receipt confirmed", "accent"]
    : ["New", "warn"];
  const move = (m, cls = "", confirm = "") => button(`/api/b/referrals/${r.id}/${m}`, MOVES[m], cls, confirm);
  const buttons = [];
  if (!receipt) {
    buttons.push(move("receipt", "primary"), move("decline", "danger", `Decline referral ${r.id}?`));
  } else if (!ended) {
    if (!accepted) buttons.push(move("accept", "primary"));
    if (!attended) buttons.push(move("attended", accepted ? "primary" : ""));
    buttons.push(move("close", attended ? "primary" : ""));
    buttons.push(move("cancel", "danger", `Cancel referral ${r.id}?`));
  }
  const history = [{ action: "confirm", sentBy: "A", sentAt: r.receivedAt, ok: true }, ...r.messages];
  return `<div class="card"><div class="ref-head"><span class="ref-id">${esc(r.id)}</span>` +
    `<span class="ref-meta">received ${esc(clock(r.receivedAt))} · <span class="tick" data-kind="since" data-t="${esc(r.receivedAt)}"></span></span>` +
    `<span class="grow"></span><span class="pill ${state[1]}">${state[0]}</span></div>` +
    `<div class="patient"><div class="pname">${esc(r.patientName || "")}</div><div class="mono">${esc(r.patientIdentifier || "")}</div></div>` +
    `<h3>Beckn messages</h3>${messagesView(history, r.receivedAt)}` +
    (buttons.length ? `<div class="actions">${buttons.join("")}</div>` : "") + `</div>`;
}

function providerPage(data) {
  const s = data.state;
  const e = s.edgeView;
  const side = `<div class="side">
    <div class="card"><h2>B's own edge</h2>
      ${e ? `<div class="stats">
        <div class="stat"><div class="n">${e.events}</div><div class="l">Beckn messages seen</div></div>
        <div class="stat"><div class="n">${e.notTracked}</div><div class="l">not tracked</div></div>
        <div class="stat"><div class="n">${e.enrolments}</div><div class="l">referrals tracked</div></div>
        <div class="stat"><div class="n">${e.deviations}</div><div class="l">deviations</div></div></div>` : `<p class="muted">unreachable</p>`}
      <p class="note">B's edge sees every message B sends and receives, and tracks none: the referral is A's, and
      only the seeker tracks it.</p>
    </div>
    <div class="card"><h2>Flags A's edge raised against B</h2>
      ${s.flags.length ? s.flags.map((t) => flagThread(t, true)).join("") : `<p class="note">None. A flag arrives when B misses a deadline.</p>`}
    </div>
  </div>`;
  const list = s.referrals.length
    ? s.referrals.map(providerReferral).join("")
    : `<div class="empty">No referrals received yet. Facility A refers a patient from its page.</div>`;
  return side + `<div class="list"><div class="section-title">Referrals received from facility A</div>${list}</div>`;
}

function centrePage(data) {
  const s = data.state;
  const side = `<div class="side"><div class="card"><h2>Escalations</h2>
    <p class="note">When a deviation is missed outright, A's edge escalates it here as well as to B, and tells the
    centre again when it closes. The flags carry the referral's id and the breach, never the patient.</p>
    <p class="note">In this proof of concept the centre records each escalation and does not answer it: an edge
    takes an answer only from the facility it flagged.</p></div></div>`;
  const list = s.escalations.length
    ? `<div class="card">${s.escalations.map((t) => flagThread(t, false)).join("")}</div>`
    : `<div class="empty">No escalations. They arrive when a deviation is missed outright.</div>`;
  return side + `<div class="list"><div class="section-title">Escalated deviations</div>${list}</div>`;
}

// ---------------------------------------------------------------- refresh and draw
function draw(force) {
  if (!page) return;
  const json = JSON.stringify({ ...page, state: { ...page.state, now: null } });
  if (!force && json === lastData) return;
  lastData = json;
  party = page.party;
  header(page);
  const main = document.getElementById("main");
  main.innerHTML = party === "b" ? providerPage(page) : party === "centre" ? centrePage(page) : seekerPage(page);
  tick();
}

async function refresh() {
  if (busy) return;
  busy = true;
  try {
    const response = await fetch("/api/page" + location.search, { cache: "no-store" });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    page = await response.json();
    skew = ms(page.state.now) - Date.now();
    draw(false);
  } catch (e) {
    document.getElementById("health").innerHTML = `<span><span class="dot down"></span>console: ${esc(e.message)}</span>`;
  } finally {
    busy = false;
  }
}

refresh();
setInterval(refresh, 2000);
setInterval(tick, 1000);
