/* global Office, Word */
(() => {
  "use strict";

  const APP_URL = "https://nikaisedoua-source.github.io/dec-docx/";
  const APP_ORIGIN = new URL(APP_URL).origin;
  const PROTOCOL = 2;
  const CHUNK_SIZE = 24000;
  const MAX_DOCX_BYTES = 4 * 1024 * 1024;
  const MODE_KEY = "decdocx.word.insertMode";
  const PREVIEW_LINES = 4;

  const $ = (id) => document.getElementById(id);
  const ui = {
    app: $("app"),
    chip: $("host-chip"),
    refresh: $("btn-refresh"),
    all: $("btn-all"),
    empty: $("sel-empty"),
    filled: $("sel-filled"),
    verses: $("stat-verses"),
    paras: $("stat-paras"),
    words: $("stat-words"),
    preview: $("sel-preview"),
    note: $("sel-note"),
    start: $("btn-start"),
    hint: $("start-hint"),
    work: $("stage-work"),
    workTitle: $("work-title"),
    workBar: $("work-bar"),
    recvPct: $("recv-pct"),
    cancel: $("btn-cancel"),
    done: $("stage-done"),
    doneText: $("done-text"),
    again: $("btn-again"),
    error: $("stage-error"),
    errorTitle: $("error-title"),
    errorText: $("error-text"),
    fallbackHere: $("btn-fallback-here"),
    fallbackNew: $("btn-fallback-new"),
    retry: $("btn-retry"),
    modeNewWrap: $("mode-new-wrap"),
  };

  let verseLine;
  try {
    verseLine = new RegExp("^[^\\p{L}\\p{N}]{0,8}\\s*(\\d{1,3})[\\s.)\\-]+(.+)$", "u");
  } catch (_) {
    verseLine = /^[^A-Za-z0-9À-￿]{0,8}\s*(\d{1,3})[\s.)-]+(.+)$/;
  }

  const state = {
    phase: "idle",
    inWord: false,
    canCreateDocument: false,
    dialog: null,
    dialogProtocol: 1,
    selectionText: "",
    target: null,
    incoming: null,
    pendingDoc: null,
    inserted: false,
    previewTimer: 0,
    previewToken: 0,
  };

  // ---------- Text helpers ----------

  // Word separates paragraphs with "\r" and manual line breaks with "\v".
  function normalizeWordText(text) {
    return String(text == null ? "" : text)
      .replace(/\r\n?|[\u000b\u000c]/g, "\n")
      .replace(/[\u0000-\u0008\u000e-\u001f]/g, "");
  }

  function analyze(text) {
    const lines = normalizeWordText(text).split("\n").map((l) => l.trim()).filter(Boolean);
    let verses = 0;
    const parsed = lines.map((line) => {
      const match = verseLine.exec(line);
      if (match) {
        verses++;
        return { n: match[1], t: match[2] };
      }
      return { n: "", t: line };
    });
    const words = lines.join(" ").split(/\s+/).filter(Boolean).length;
    return { lines: parsed, paragraphs: lines.length, verses, words };
  }

  const fmt = (n) => new Intl.NumberFormat("fr-FR").format(n);

  // ---------- UI state ----------

  function setPhase(phase) {
    state.phase = phase;
    ui.app.dataset.state = phase;
    ui.work.hidden = phase !== "working";
    ui.done.hidden = phase !== "done";
    ui.error.hidden = phase !== "error";
    const rail = { idle: ["active", "", ""], working: ["done", "active", ""], done: ["done", "done", "done"], error: ["done", "done", "active"] }[phase];
    document.querySelectorAll(".rail li").forEach((li, i) => {
      if (rail[i]) li.dataset.state = rail[i];
      else delete li.dataset.state;
    });
    updateStartButton();
  }

  function setChip(tone, label) {
    ui.chip.dataset.tone = tone;
    ui.chip.querySelector("span").textContent = label;
  }

  function setHint(text, tone) {
    ui.hint.textContent = text;
    if (tone) ui.hint.dataset.tone = tone;
    else delete ui.hint.dataset.tone;
  }

  const TASK_PROGRESS = { read: 10, open: 25, generate: 45, receive: 60, insert: 92 };
  function setTask(name, taskState) {
    const li = ui.work.querySelector(`[data-task="${name}"]`);
    if (!li) return;
    li.dataset.state = taskState;
    if (taskState === "active" || taskState === "done") {
      const base = TASK_PROGRESS[name] || 0;
      setProgress(taskState === "done" ? base + 8 : base);
    }
  }
  function resetTasks() {
    ui.work.querySelectorAll("[data-task]").forEach((li) => { delete li.dataset.state; });
    ui.recvPct.textContent = "";
    setProgress(0);
  }
  function setProgress(pct) {
    ui.workBar.style.width = `${Math.max(0, Math.min(100, Math.round(pct)))}%`;
  }

  function currentMode() {
    const checked = document.querySelector('input[name="mode"]:checked');
    return checked ? checked.value : "replace";
  }

  function updateStartButton() {
    ui.start.disabled = !state.inWord || state.phase !== "idle" || !state.selectionText.trim();
  }

  function renderSelection(text) {
    state.selectionText = text;
    const info = analyze(text);
    const hasText = info.paragraphs > 0;
    ui.empty.hidden = hasText;
    ui.filled.hidden = !hasText;
    if (hasText) {
      ui.verses.textContent = fmt(info.verses);
      ui.paras.textContent = fmt(info.paragraphs);
      ui.words.textContent = fmt(info.words);
      ui.preview.replaceChildren(...info.lines.slice(0, PREVIEW_LINES).map((line) => {
        const li = document.createElement("li");
        const n = document.createElement("span");
        n.className = line.n ? "n" : "n none";
        n.textContent = line.n || "¶";
        const t = document.createElement("span");
        t.className = "t";
        t.textContent = line.t;
        li.append(n, t);
        return li;
      }));
      if (info.lines.length > PREVIEW_LINES) {
        const more = document.createElement("li");
        more.className = "more";
        const rest = info.lines.length - PREVIEW_LINES;
        more.textContent = `+ ${fmt(rest)} ${rest > 1 ? "autres lignes" : "autre ligne"}`;
        ui.preview.append(more);
      }
      if (info.verses === 0) {
        showNote("warn", "Aucun numéro de verset détecté. DEC DOCX t’aidera à les vérifier dans la fenêtre de contrôle.");
      } else if (info.paragraphs > info.verses) {
        const other = info.paragraphs - info.verses;
        showNote("info", `${fmt(other)} ${other > 1 ? "lignes sans numéro seront contrôlées" : "ligne sans numéro sera contrôlée"} (titre, suite de verset…).`);
      } else {
        ui.note.hidden = true;
      }
      if (state.phase === "idle") setHint("DEC DOCX s’ouvre dans une fenêtre pour contrôler les versets avant l’insertion.");
    }
    updateStartButton();
  }

  function showNote(tone, text) {
    ui.note.dataset.tone = tone;
    ui.note.textContent = text;
    ui.note.hidden = false;
  }

  function showError(title, text, options = {}) {
    ui.errorTitle.textContent = title;
    ui.errorText.textContent = text;
    ui.fallbackHere.hidden = !options.offerHere;
    ui.fallbackNew.hidden = !(options.offerNew && state.canCreateDocument);
    setPhase("error");
  }

  // ---------- Word access ----------

  async function readSelectionText() {
    return Word.run(async (context) => {
      const range = context.document.getSelection();
      range.load("text");
      await context.sync();
      return normalizeWordText(range.text);
    });
  }

  async function refreshPreview() {
    if (!state.inWord || state.phase !== "idle") return;
    const token = ++state.previewToken;
    ui.refresh.classList.add("spinning");
    try {
      const text = await readSelectionText();
      if (token === state.previewToken) renderSelection(text);
    } catch (error) {
      setHint(`Lecture de la sélection impossible : ${messageOf(error)}`, "warn");
    } finally {
      ui.refresh.classList.remove("spinning");
    }
  }

  function schedulePreview() {
    window.clearTimeout(state.previewTimer);
    state.previewTimer = window.setTimeout(refreshPreview, 350);
  }

  // Keeps a handle on the selected range so the result lands in the right
  // place even if the cursor moves while DEC DOCX is open.
  async function captureTarget() {
    await releaseTarget();
    return Word.run(async (context) => {
      const range = context.document.getSelection();
      range.load("text");
      context.trackedObjects.add(range);
      await context.sync();
      state.target = range;
      return normalizeWordText(range.text);
    });
  }

  async function releaseTarget() {
    const target = state.target;
    state.target = null;
    if (!target) return;
    try {
      target.context.trackedObjects.remove(target);
      await target.context.sync();
    } catch (_) {
      // The tracked range may already be gone; nothing to release.
    }
  }

  function placeDocument(range, base64, mode) {
    if (mode === "after") {
      const paragraph = range.insertParagraph("", "After");
      paragraph.insertFileFromBase64(base64, "Replace");
    } else {
      range.insertFileFromBase64(base64, "Replace");
    }
  }

  async function insertAtTarget(base64, mode) {
    if (!state.target) throw Object.assign(new Error("target lost"), { code: "TARGET_LOST" });
    try {
      await Word.run(state.target, async (context) => {
        placeDocument(state.target, base64, mode);
        await context.sync();
      });
    } catch (error) {
      throw Object.assign(new Error(messageOf(error)), { code: "TARGET_LOST" });
    }
  }

  async function insertAtCursor(base64, mode) {
    await Word.run(async (context) => {
      placeDocument(context.document.getSelection(), base64, mode);
      await context.sync();
    });
  }

  async function openInNewDocument(base64) {
    await Word.run(async (context) => {
      context.application.createDocument(base64).open();
      await context.sync();
    });
  }

  // ---------- Dialog bridge ----------

  function sendToDialog(message) {
    if (!state.dialog) return;
    state.dialog.messageChild(JSON.stringify(message));
  }

  function sendSelection() {
    const text = state.selectionText;
    if (state.dialogProtocol >= 2) {
      const total = Math.max(1, Math.ceil(text.length / CHUNK_SIZE));
      sendToDialog({ type: "selection-begin", protocol: PROTOCOL, total });
      for (let index = 0; index < total; index++) {
        sendToDialog({ type: "selection-chunk", index, data: text.slice(index * CHUNK_SIZE, (index + 1) * CHUNK_SIZE) });
      }
      sendToDialog({ type: "selection-end", total });
    } else {
      sendToDialog({ type: "selection", protocol: PROTOCOL, text });
    }
  }

  function closeDialog() {
    const dialog = state.dialog;
    state.dialog = null;
    if (dialog) {
      try { dialog.close(); } catch (_) { /* already closed */ }
    }
  }

  function onDialogMessage(arg) {
    if (arg.origin && arg.origin !== APP_ORIGIN) return;
    let message;
    try {
      message = JSON.parse(arg.message);
    } catch (_) {
      return;
    }
    if (!message || typeof message.type !== "string") return;

    switch (message.type) {
      case "ready":
        state.dialogProtocol = Number(message.protocol) || 1;
        try {
          sendSelection();
          setTask("open", "done");
          setTask("generate", "active");
          ui.workTitle.textContent = "Contrôle les versets dans DEC DOCX";
        } catch (error) {
          failWork("La sélection n’a pas pu être envoyée", messageOf(error));
        }
        break;
      case "docx":
        setTask("generate", "done");
        void receiveDocument(message.base64, message.fileName);
        break;
      case "docx-begin":
        setTask("generate", "done");
        setTask("receive", "active");
        state.incoming = { fileName: message.fileName, total: Number(message.total) || 0, parts: [], count: 0 };
        break;
      case "docx-chunk": {
        const incoming = state.incoming;
        if (!incoming || typeof message.data !== "string" || incoming.parts[message.index] !== undefined) break;
        incoming.parts[message.index] = message.data;
        incoming.count++;
        const pct = incoming.total ? incoming.count / incoming.total : 1;
        ui.recvPct.textContent = `${Math.round(pct * 100)} %`;
        setProgress(60 + pct * 28);
        break;
      }
      case "docx-end": {
        const incoming = state.incoming;
        state.incoming = null;
        if (!incoming || incoming.count !== incoming.total) {
          sendToDialog({ type: "error", message: "Transfert incomplet vers Word." });
          failWork("Le document n’est pas arrivé en entier", "Le transfert a été interrompu. Le fichier reste disponible au téléchargement dans DEC DOCX.");
          break;
        }
        void receiveDocument(incoming.parts.join(""), incoming.fileName);
        break;
      }
      default:
        break;
    }
  }

  function onDialogEvent(arg) {
    const wasWorking = state.phase === "working" && !state.inserted;
    state.dialog = null;
    if (!wasWorking) return;
    void releaseTarget();
    resetTasks();
    setPhase("idle");
    if (arg.error === 12006) {
      setHint("Fenêtre DEC DOCX fermée. Ton document n’a pas été modifié.", "warn");
    } else {
      setHint(`La fenêtre DEC DOCX s’est fermée (code ${arg.error}). Ton document n’a pas été modifié.`, "warn");
    }
    schedulePreview();
  }

  async function receiveDocument(base64, fileName) {
    setTask("receive", "done");
    ui.recvPct.textContent = "";
    if (typeof base64 !== "string" || !base64) {
      sendToDialog({ type: "error", message: "Le document DOCX est vide." });
      failWork("Le document reçu est vide", "Génère à nouveau le document dans DEC DOCX.");
      return;
    }
    if (Math.floor((base64.length * 3) / 4) > MAX_DOCX_BYTES) {
      sendToDialog({ type: "error", message: "Word limite l’insertion directe à 4 Mo." });
      failWork("Document trop volumineux pour une insertion directe", "Word limite l’insertion à 4 Mo. Le fichier reste disponible au téléchargement dans DEC DOCX.");
      return;
    }

    state.pendingDoc = { base64, fileName };
    setTask("insert", "active");
    ui.workTitle.textContent = "Insertion dans ton document";
    const mode = currentMode();
    try {
      if (mode === "new") await openInNewDocument(base64);
      else await insertAtTarget(base64, mode);
      finishSuccess(mode);
    } catch (error) {
      setTask("insert", "error");
      sendToDialog({ type: "error", message: messageOf(error) });
      if (error && error.code === "TARGET_LOST") {
        failWork(
          "La sélection d’origine a disparu",
          "Le passage sélectionné a été modifié pendant le contrôle. Choisis où placer le document mis en forme.",
          { offerHere: true, offerNew: true, keepDialog: true },
        );
      } else {
        failWork("Word a refusé l’insertion", messageOf(error), { offerHere: mode === "new", offerNew: mode !== "new", keepDialog: true });
      }
    }
  }

  function finishSuccess(mode) {
    state.inserted = true;
    setTask("insert", "done");
    setProgress(100);
    sendToDialog({ type: "inserted" });
    window.setTimeout(closeDialog, 600);
    void releaseTarget();
    state.pendingDoc = null;
    ui.doneText.textContent = {
      replace: "Le texte mis en forme a remplacé ta sélection.",
      after: "Le texte mis en forme a été ajouté juste après ta sélection.",
      new: "Le texte mis en forme s’est ouvert dans un nouveau document.",
    }[mode] || "Le texte mis en forme est dans ton document.";
    window.setTimeout(() => setPhase("done"), 450);
  }

  function failWork(title, text, options = {}) {
    if (!options.keepDialog) closeDialog();
    void releaseTarget();
    showError(title, text, options);
  }

  // ---------- Actions ----------

  async function start() {
    if (state.phase !== "idle") return;
    if (!Office.context.requirements.isSetSupported("DialogApi", "1.2")) {
      showError("Cette version de Word est trop ancienne", "Le transfert direct demande Word 2021, Microsoft 365 ou Word sur le Web. Tu peux toujours générer le DOCX dans DEC DOCX puis l’ouvrir dans Word.");
      return;
    }

    let text;
    try {
      text = await captureTarget();
    } catch (error) {
      setHint(`Lecture de la sélection impossible : ${messageOf(error)}`, "warn");
      return;
    }
    if (!text.trim()) {
      await releaseTarget();
      renderSelection("");
      setHint("Sélectionne d’abord les versets à traiter dans Word.", "warn");
      return;
    }

    renderSelection(text);
    state.inserted = false;
    state.incoming = null;
    state.pendingDoc = null;
    state.dialogProtocol = 1;
    resetTasks();
    ui.workTitle.textContent = "Ouverture de DEC DOCX";
    setPhase("working");
    setTask("read", "done");
    setTask("open", "active");

    const url = new URL(APP_URL);
    url.searchParams.set("officeBridge", "1");
    Office.context.ui.displayDialogAsync(url.href, { height: 90, width: 90, promptBeforeOpen: false }, (result) => {
      if (result.status !== Office.AsyncResultStatus.Succeeded) {
        void releaseTarget();
        const code = result.error && result.error.code;
        const blocked = code === 12009 || code === 12011;
        showError(
          blocked ? "La fenêtre DEC DOCX a été bloquée" : "DEC DOCX n’a pas pu s’ouvrir",
          blocked
            ? "Ton navigateur ou Word a bloqué la fenêtre. Autorise les fenêtres pour ce complément puis recommence."
            : `${result.error ? result.error.message : "Erreur inconnue"}${code ? ` (code ${code})` : ""}`,
        );
        return;
      }
      state.dialog = result.value;
      state.dialog.addEventHandler(Office.EventType.DialogMessageReceived, onDialogMessage);
      state.dialog.addEventHandler(Office.EventType.DialogEventReceived, onDialogEvent);
    });
  }

  function cancel() {
    closeDialog();
    void releaseTarget();
    resetTasks();
    setPhase("idle");
    setHint("Opération annulée. Ton document n’a pas été modifié.", "warn");
  }

  async function fallback(kind) {
    const doc = state.pendingDoc;
    if (!doc) return;
    resetTasks();
    setPhase("working");
    setTask("read", "done");
    setTask("open", "done");
    setTask("generate", "done");
    setTask("receive", "done");
    setTask("insert", "active");
    ui.workTitle.textContent = "Insertion dans ton document";
    try {
      const mode = kind === "new" ? "new" : (currentMode() === "new" ? "replace" : currentMode());
      if (kind === "new") await openInNewDocument(doc.base64);
      else await insertAtCursor(doc.base64, mode);
      finishSuccess(mode);
    } catch (error) {
      showError("Word a refusé l’insertion", `${messageOf(error)} Le fichier reste disponible au téléchargement dans DEC DOCX.`, { offerNew: kind !== "new" });
    }
  }

  function backToStart() {
    closeDialog();
    void releaseTarget();
    state.pendingDoc = null;
    resetTasks();
    setPhase("idle");
    setHint("DEC DOCX s’ouvre dans une fenêtre pour contrôler les versets avant l’insertion.");
    void refreshPreview();
  }

  async function selectWholeDocument() {
    try {
      await Word.run(async (context) => {
        context.document.body.select();
        await context.sync();
      });
      await refreshPreview();
    } catch (error) {
      setHint(`Sélection impossible : ${messageOf(error)}`, "warn");
    }
  }

  function messageOf(error) {
    if (!error) return "Erreur inconnue.";
    if (error.debugInfo && error.debugInfo.message) return error.debugInfo.message;
    return error.message || String(error);
  }

  // ---------- Theme & preferences ----------

  function applyTheme() {
    let dark = window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches;
    try {
      const theme = Office.context.officeTheme;
      if (theme && theme.bodyBackgroundColor) {
        const hex = theme.bodyBackgroundColor.replace("#", "");
        const [r, g, b] = [0, 2, 4].map((i) => parseInt(hex.substr(i, 2), 16));
        dark = (0.299 * r + 0.587 * g + 0.114 * b) < 128;
      }
    } catch (_) {
      // officeTheme is not available on every host.
    }
    document.documentElement.classList.toggle("theme-dark", Boolean(dark));
  }

  function restoreMode() {
    let saved = "replace";
    try { saved = window.localStorage.getItem(MODE_KEY) || "replace"; } catch (_) { /* storage blocked */ }
    const input = document.querySelector(`input[name="mode"][value="${saved}"]`);
    if (input && !input.disabled) input.checked = true;
    document.querySelectorAll('input[name="mode"]').forEach((radio) => {
      radio.addEventListener("change", () => {
        try { window.localStorage.setItem(MODE_KEY, radio.value); } catch (_) { /* storage blocked */ }
      });
    });
  }

  // ---------- Boot ----------

  function wire() {
    ui.start.addEventListener("click", () => { void start(); });
    ui.refresh.addEventListener("click", () => { void refreshPreview(); });
    ui.all.addEventListener("click", () => { void selectWholeDocument(); });
    ui.cancel.addEventListener("click", cancel);
    ui.again.addEventListener("click", backToStart);
    ui.retry.addEventListener("click", backToStart);
    ui.fallbackHere.addEventListener("click", () => { void fallback("here"); });
    ui.fallbackNew.addEventListener("click", () => { void fallback("new"); });
  }

  function boot(info) {
    applyTheme();
    wire();
    state.inWord = Boolean(info && info.host === Office.HostType.Word);
    if (!state.inWord) {
      setChip("off", "Hors de Word");
      ui.empty.querySelector(".empty-title").textContent = "Ouvre ce panneau dans Microsoft Word";
      ui.empty.querySelector(".muted").textContent = "Accueil → Compléments → DEC DOCX, puis sélectionne tes versets.";
      ui.all.hidden = true;
      ui.refresh.disabled = true;
      setHint("Le panneau fonctionne uniquement à l’intérieur de Word.", "warn");
      setPhase("idle");
      return;
    }

    state.canCreateDocument = Office.context.requirements.isSetSupported("WordApi", "1.3");
    if (!state.canCreateDocument) {
      const input = ui.modeNewWrap.querySelector("input");
      input.disabled = true;
      ui.modeNewWrap.title = "Demande une version plus récente de Word";
    }
    restoreMode();
    setChip("ok", "Word connecté");
    setPhase("idle");

    try {
      Office.context.document.addHandlerAsync(Office.EventType.DocumentSelectionChanged, schedulePreview);
    } catch (_) {
      // Live preview is optional; the refresh button still works.
    }
    void refreshPreview();
  }

  window.decDocxTaskpane = { normalizeWordText, analyze };

  if (window.Office && typeof Office.onReady === "function") {
    Office.onReady(boot);
  } else {
    document.addEventListener("DOMContentLoaded", () => boot(null));
  }
})();
