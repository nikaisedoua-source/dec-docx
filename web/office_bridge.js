(() => {
  // Bridge between the DEC DOCX Web app (opened by the Word add-in as an
  // Office dialog with ?officeBridge=1) and the Word task pane.
  //
  // Protocol 1 (legacy): one message for the selection, one for the DOCX.
  // Protocol 2: both sides announce `protocol: 2`; large payloads are then
  // split into chunks so that long chapters never exceed Office's message
  // size. Each side falls back to protocol 1 when the other does not
  // announce protocol 2, so old and new task panes keep working.
  const PROTOCOL = 2;
  const CHUNK_SIZE = 24000;
  const SELECTION_TIMEOUT_MS = 60000;
  const TRANSFER_TIMEOUT_MS = 120000;

  const params = new URLSearchParams(window.location.search);
  const bridgeMode = params.get("officeBridge") === "1";
  let selection = null;
  let parentProtocol = 1;
  let incomingSelection = null;
  let resolveSelectionPromise;
  let resolveTransfer = null;
  let transferTimer;

  // Word separates paragraphs with "\r" and manual line breaks with "\v";
  // the DEC DOCX parser expects "\n".
  const normalize = (text) => String(text == null ? "" : text)
    .replace(/\r\n?|[\u000b\u000c]/g, "\n")
    .replace(/[\u0000-\u0008\u000e-\u001f]/g, "");

  const selectionPromise = new Promise((resolve) => {
    resolveSelectionPromise = resolve;
  });
  const deliverSelection = (text) => {
    if (selection !== null) return;
    selection = normalize(text);
    resolveSelectionPromise(selection);
  };
  window.setTimeout(() => resolveSelectionPromise(""), SELECTION_TIMEOUT_MS);

  const post = (message) => {
    Office.context.ui.messageParent(JSON.stringify(message));
  };

  const finishTransfer = (result) => {
    if (!resolveTransfer) return;
    window.clearTimeout(transferTimer);
    const resolve = resolveTransfer;
    resolveTransfer = null;
    resolve(result);
  };

  window.decOfficeBridgeActive = () => bridgeMode;
  window.decOfficeReceiveSelection = () => selection === null
    ? selectionPromise
    : Promise.resolve(selection);
  window.decOfficeSendDocx = (base64, fileName) => new Promise((resolve) => {
    if (!bridgeMode || !window.Office?.context?.ui) {
      resolve("unavailable");
      return;
    }
    if (resolveTransfer) {
      resolve("error: a transfer to Word is already running");
      return;
    }
    resolveTransfer = resolve;
    try {
      if (parentProtocol >= 2) {
        const total = Math.max(1, Math.ceil(base64.length / CHUNK_SIZE));
        post({ type: "docx-begin", protocol: PROTOCOL, fileName, total, length: base64.length });
        for (let index = 0; index < total; index++) {
          post({
            type: "docx-chunk",
            index,
            data: base64.slice(index * CHUNK_SIZE, (index + 1) * CHUNK_SIZE),
          });
        }
        post({ type: "docx-end", total });
      } else {
        post({ type: "docx", base64, fileName });
      }
    } catch (error) {
      finishTransfer(`error: ${error.message || error}`);
      return;
    }
    transferTimer = window.setTimeout(() => finishTransfer("timeout"), TRANSFER_TIMEOUT_MS);
  });

  const handleParentMessage = (event) => {
    let message;
    try {
      message = JSON.parse(event.message);
    } catch (_) {
      return;
    }
    if (!message || typeof message.type !== "string") return;
    if (typeof message.protocol === "number") parentProtocol = message.protocol;

    switch (message.type) {
      case "selection":
        deliverSelection(typeof message.text === "string" ? message.text : "");
        break;
      case "selection-begin":
        incomingSelection = { total: Number(message.total) || 0, parts: [], count: 0 };
        break;
      case "selection-chunk":
        if (incomingSelection && typeof message.data === "string"
            && incomingSelection.parts[message.index] === undefined) {
          incomingSelection.parts[message.index] = message.data;
          incomingSelection.count++;
        }
        break;
      case "selection-end":
        if (incomingSelection && incomingSelection.count === incomingSelection.total) {
          deliverSelection(incomingSelection.parts.join(""));
        } else {
          deliverSelection("");
        }
        incomingSelection = null;
        break;
      case "inserted":
        finishTransfer("inserted");
        break;
      case "error":
        finishTransfer(`error: ${message.message || "Word insertion failed"}`);
        break;
      default:
        break;
    }
  };

  window.decOfficeBridgeInternals = { normalize, handleParentMessage };

  if (!bridgeMode) return;

  // Office.js remplace history.pushState/replaceState par null. Flutter s'en
  // sert pour la navigation : sans eux, la page plante (écran gris) au premier
  // lancement dans la fenêtre Word. On les garde et on les remet.
  const history = window.history;
  const keepHistory = history
    ? { pushState: history.pushState, replaceState: history.replaceState }
    : null;
  const restoreHistory = () => {
    if (!keepHistory) return;
    for (const name of ["pushState", "replaceState"]) {
      if (typeof history[name] !== "function" && typeof keepHistory[name] === "function") {
        history[name] = keepHistory[name];
      }
    }
  };

  const officeScript = document.createElement("script");
  officeScript.src = "https://appsforoffice.microsoft.com/lib/1/hosted/office.js";
  officeScript.onload = () => {
    restoreHistory();
    Office.onReady(() => {
      restoreHistory();
      if (!Office.context || !Office.context.ui) {
        resolveSelectionPromise(""); // page ouverte hors de Word
        return;
      }
      Office.context.ui.addHandlerAsync(
        Office.EventType.DialogParentMessageReceived,
        handleParentMessage,
        (result) => {
          if (result.status === Office.AsyncResultStatus.Succeeded) {
            post({ type: "ready", protocol: PROTOCOL });
          } else {
            resolveSelectionPromise("");
          }
        },
      );
    });
  };
  officeScript.onerror = () => resolveSelectionPromise("");
  document.head.appendChild(officeScript);
})();
