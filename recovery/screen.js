// The only allowed inputs are a file explicitly selected here and its
// matching personal backup key. There is no sync, storage or remote path.
const text = {
  en: {
    title: "Open a backup · Cumulus",
    chooseTitle: "Open your backup.",
    chooseLead: "Get a readable copy of your Cumulus data on this device. No app or sign-in required.",
    choose: "Choose backup",
    drop: "or drop a .cumulus file here",
    readingTitle: "Checking your file…",
    readingLead: "The original stays unchanged.",
    unlockTitle: "Enter your backup key.",
    unlockLead: "Use the key you saved when you created this particular backup.",
    keyLabel: "Backup key",
    hint: "48 characters, starting with CMK1-. Never share this key.",
    unlock: "Open backup",
    waitingTitle: "Opening your backup…",
    waitingLead: "The check runs on this device.",
    readyTitle: "Your backup is open.",
    readyLead: "Check the counts before saving. This preview closes when you switch tabs.",
    accounts: "Accounts", entries: "Entries",
    consent: "I understand that anyone with the JSON file can read its contents, including names, amounts and notes.",
    save: "Save readable JSON",
    reset: "Choose another file", lock: "Close without saving", cancel: "Cancel",
    savedTitle: "Check your downloads.",
    savedLead: "Look for Cumulus.json. Keep it private and keep your original backup until you’ve checked the copy.",
    privacy: "Runs locally. No upload or analytics.",
    unavailableTitle: "Open the file locally.",
    unavailableLead: "Open the downloaded HTML file directly in an up-to-date browser. This tool cannot unlock backups on a website or inside a preview.",
    q1: "Which file do I need?",
    a1: "Choose the encrypted .cumulus backup you saved on a Mac or iPhone. On iPhone, use Data → Export and backup. On Mac, use Devices and sync → Data → Backup & export. A setup file, a statement or an operator rescue file won’t work here.",
    q2: "Where do I find my key?",
    a2: "Look where you stored the key for this export, such as a password manager. It’s different from your sync recovery key and sign-in code. If your workspace still opens in the app, you can create another backup and save its new key. This tool cannot recover a lost key.",
    q3: "What happens to my data?",
    a3: "The file opens in this tab. The summary shows only counts. Saving makes a separate, unencrypted copy of the complete workspace, including your plan. Pick a private destination outside shared folders. Browser extensions, your clipboard, downloads and device backups are outside this tool’s control. Use a trusted device.",
    key: "Check the format. Enter the complete backup key, including CMK1-.",
    pair: "This backup could not be opened. Check that the key belongs to this file and the file is intact.",
    file: "Choose one complete Cumulus backup in .cumulus format, up to 6,000,036 bytes.",
    rescue: "This is an operator rescue file. Open it in Cumulus with the corresponding sync recovery key.",
    document: "The contents do not match a supported personal workspace. Keep the original and try the app that created it.",
    download: "The browser couldn’t start a download. Check its local file permissions and try again.",
    closed: "Preview cleared. Reopen the backup to continue.",
    one: "Select one backup at a time.",
  },
  de: {
    title: "Backup öffnen · Cumulus",
    chooseTitle: "Dein Backup öffnen.",
    chooseLead: "Speichere deine Cumulus-Daten als lesbare Datei auf diesem Gerät. Ohne App und ohne Anmeldung.",
    choose: "Backup auswählen",
    drop: "oder eine .cumulus-Datei hier ablegen",
    readingTitle: "Datei wird geprüft …",
    readingLead: "Das Original bleibt unverändert.",
    unlockTitle: "Backup-Schlüssel eingeben.",
    unlockLead: "Verwende den Schlüssel, den du beim Erstellen dieses Backups gesichert hast.",
    keyLabel: "Backup-Schlüssel",
    hint: "48 Zeichen, beginnend mit CMK1-. Gib den Schlüssel nie weiter.",
    unlock: "Backup öffnen",
    waitingTitle: "Backup wird geöffnet …",
    waitingLead: "Die Prüfung läuft auf diesem Gerät.",
    readyTitle: "Dein Backup ist offen.",
    readyLead: "Prüfe die Anzahl vor dem Speichern. Beim Tabwechsel schließt sich die Vorschau.",
    accounts: "Konten", entries: "Buchungen",
    consent: "Mir ist klar, dass jeder mit der JSON-Datei alle Inhalte lesen kann, auch Namen, Beträge und Notizen.",
    save: "Lesbare JSON-Datei sichern",
    reset: "Andere Datei auswählen", lock: "Ohne Speichern schließen", cancel: "Abbrechen",
    savedTitle: "Schau in die Downloads.",
    savedLead: "Suche nach Cumulus.json und schütze die Datei vor fremdem Zugriff. Behalte das Original, bis du die Kopie geprüft hast.",
    privacy: "Läuft lokal. Kein Upload und kein Tracking.",
    unavailableTitle: "Datei lokal öffnen.",
    unavailableLead: "Öffne die heruntergeladene HTML-Datei direkt in einem aktuellen Browser. Auf Webseiten und in Vorschaufenstern bleibt dein Backup gesperrt.",
    q1: "Welche Datei brauche ich?",
    a1: "Wähle das verschlüsselte Backup mit der Endung .cumulus. Du erstellst es in der App auf dem iPhone oder Mac unter Daten im Bereich für Backup und Export. Ein Kontoauszug, eine Einrichtungsdatei oder eine Rettungsdatei vom Server lässt sich hier nicht öffnen.",
    q2: "Wo finde ich meinen Schlüssel?",
    a2: "Sieh dort nach, wo du den Schlüssel für diesen Export gesichert hast, etwa im Passwortmanager. Der Wiederherstellungsschlüssel für die Synchronisierung und der Anmeldecode sind andere Schlüssel. Wenn sich der Arbeitsbereich in der App noch öffnen lässt, kannst du ein neues Backup erstellen. Ein verlorener Schlüssel lässt sich hier nicht wiederherstellen.",
    q3: "Was passiert mit meinen Daten?",
    a3: "Die Datei öffnet sich in diesem Tab. Die Vorschau zeigt nur die Anzahl der Konten und Buchungen. Beim Speichern entsteht eine unverschlüsselte Kopie des gesamten Arbeitsbereichs inklusive deiner Planung. Wähle einen geschützten Speicherort außerhalb geteilter Ordner. Das Werkzeug hat keinen Einfluss auf Browser-Erweiterungen, Zwischenablage, Downloads oder Gerätesicherungen. Nutze ein vertrauenswürdiges Gerät.",
    key: "Prüfe das Format und gib den vollständigen Backup-Schlüssel mit CMK1- am Anfang ein.",
    pair: "Öffnen fehlgeschlagen. Prüfe, ob der Schlüssel zu genau diesem Backup gehört und die Datei vollständig ist.",
    file: "Wähle ein vollständiges Cumulus-Backup mit der Endung .cumulus und höchstens 6.000.036 Byte.",
    rescue: "Das ist eine Rettungsdatei vom Server. Öffne sie in Cumulus mit dem passenden Wiederherstellungsschlüssel für die Synchronisierung.",
    document: "Der Inhalt passt zu keinem unterstützten Arbeitsbereich. Behalte das Original und versuche es mit der App, die das Backup erstellt hat.",
    download: "Der Download konnte nicht starten. Prüfe die Berechtigungen für lokale Dateien und versuche es erneut.",
    closed: "Vorschau geschlossen. Öffne das Backup bei Bedarf erneut.",
    one: "Wähle nur ein Backup auf einmal.",
  },
};
const by = (id) => document.getElementById(id);
const local = location.protocol === "file:" && !location.search && !location.hash &&
  self === top && self.isSecureContext && Boolean(self.crypto?.subtle?.decrypt);
const keyInput = by("key");
const agree = by("consent");
const fileInput = by("source");
let lang = "en", view = local ? "choose" : "unavailable", notice = "";
let fileBytes = null, result = null, serial = 0;

function clearData() {
  serial++;
  fileBytes?.fill(0);
  fileBytes = null;
  result?.bytes.fill(0);
  result = null;
  fileInput.value = "";
  keyInput.value = "";
  agree.checked = false;
  by("accounts").textContent = "";
  by("entries").textContent = "";
  by("surface").classList.remove("target");
}

function render() {
  const copy = text[lang];
  document.documentElement.lang = lang;
  document.title = copy.title;
  document.body.dataset.view = view;
  document.querySelectorAll("[data-lang]").forEach((el) =>
    el.setAttribute("aria-pressed", String(el.dataset.lang === lang)));
  document.querySelectorAll("[data-copy]").forEach((el) => {
    el.textContent = copy[el.dataset.copy];
  });
  const choosing = local && (view === "choose" || view === "saved");
  const ready = view === "ready" && result !== null;
  by("title").textContent = copy[view + "Title"];
  by("lead").textContent = copy[view + "Lead"];
  by("chooser").hidden = !choosing;
  by("entry").hidden = view !== "unlock";
  by("review").hidden = !ready;
  by("choose").disabled = fileInput.disabled = !choosing;
  keyInput.disabled = by("unlock").disabled = view !== "unlock";
  keyInput.setAttribute("aria-invalid", String(notice === "key" || notice === "pair"));
  agree.disabled = !ready;
  by("save").disabled = !ready || !agree.checked;
  by("reset").hidden = choosing || !local;
  by("reset").textContent = ready ? copy.lock : view === "unlock" ? copy.reset : copy.cancel;
  by("privacy").textContent = local ? copy.privacy : "";
  const message = by("message");
  if (view === "unlock") keyInput.after(message);
  else by("surface").append(message);
  message.textContent = copy[notice] || "";
  if (ready) {
    for (const id of ["accounts", "entries"]) {
      by(id).textContent = String(result.counts[id]);
    }
  }
}

function show(next, status = "", focus = true) {
  view = next;
  notice = status;
  render();
  if (focus) (next === "unlock" ? keyInput : by("title")).focus();
}
function reset(status = "", focus = true) {
  clearData();
  show(local ? "choose" : "unavailable", status, focus);
}
function report(err) {
  return err instanceof BackupError ? err.message : "file";
}

async function chooseFile(files) {
  if (!local || !["choose", "saved"].includes(view) || !files.length) return;
  const file = files[0];
  if (files.length !== 1) return reset("one");
  clearData();
  if (!file || file.size <= 36 || file.size > maxBackupBytes + 768) return reset("file");
  const token = serial;
  show("reading");
  let bytes;
  try {
    bytes = new Uint8Array(await file.arrayBuffer());
    if (serial !== token) return;
    inspectBackup(bytes);
    fileBytes = bytes;
    show("unlock");
  } catch (e) {
    if (serial === token) reset(report(e));
  } finally {
    if (fileBytes !== bytes) bytes?.fill(0);
  }
}

async function unlock() {
  if (!local || view !== "unlock" || !fileBytes || document.hidden) return;
  const token = ++serial;
  const opening = openPersonalBackup(fileBytes, keyInput.value);
  keyInput.value = "";
  show("waiting");
  try {
    const next = await opening;
    if (serial !== token || document.hidden) {
      next.bytes.fill(0);
      if (serial === token) reset("closed", false);
      return;
    }
    fileBytes.fill(0);
    fileBytes = null;
    result = next;
    agree.checked = false;
    show("ready");
  } catch (e) {
    if (serial !== token) return;
    const message = report(e);
    if (message === "key" || message === "pair") show("unlock", message);
    else reset(message);
  }
}

function save() {
  if (!local || view !== "ready" || !result || !agree.checked || document.hidden) return;
  let url;
  try {
    url = URL.createObjectURL(new Blob([result.bytes], { type: "application/json" }));
    const anchor = document.createElement("a");
    anchor.download = "Cumulus.json";
    anchor.href = url;
    anchor.rel = "noopener noreferrer";
    document.body.append(anchor);
    try { anchor.click(); } finally { anchor.remove(); }
    clearData();
    show("saved");
  } catch {
    agree.checked = false;
    show("ready", "download");
  } finally {
    if (url) setTimeout(() => URL.revokeObjectURL(url), 1200);
  }
}

document.querySelectorAll("[data-lang]").forEach((button) => {
  button.addEventListener("click", () => { lang = button.dataset.lang; render(); });
});
if (local) {
  const browsing = () => view === "choose" || view === "saved";
  by("choose").addEventListener("click", () => {
    if (browsing()) fileInput.click();
  });
  fileInput.addEventListener("change", () => chooseFile(Array.from(fileInput.files)));
  by("unlock").addEventListener("click", unlock);
  keyInput.addEventListener("keydown", (e) => {
    if (e.key === "Enter" && !e.isComposing) { e.preventDefault(); unlock(); }
  });
  keyInput.addEventListener("input", () => {
    if (notice) {
      notice = "";
      by("message").textContent = "";
      keyInput.setAttribute("aria-invalid", "false");
    }
  });
  agree.addEventListener("change", () => {
    by("save").disabled = !agree.checked || !result;
  });
  by("save").addEventListener("click", save);
  by("reset").addEventListener("click", () => reset());
  window.addEventListener("dragover", (e) => {
    e.preventDefault();
    if (browsing() && e.dataTransfer?.types.includes("Files")) {
      e.dataTransfer.dropEffect = "copy";
      by("surface").classList.add("target");
    }
  });
  window.addEventListener("dragleave", (e) => {
    if (!e.relatedTarget) by("surface").classList.remove("target");
  });
  window.addEventListener("drop", (e) => {
    e.preventDefault();
    by("surface").classList.remove("target");
    if (e.dataTransfer?.files.length) chooseFile(Array.from(e.dataTransfer.files));
  });
  document.addEventListener("visibilitychange", () => {
    if (!document.hidden) return;
    keyInput.value = "";
    if (result || view === "waiting") reset("closed", false);
  });
  window.addEventListener("pagehide", () => reset("", false));
  window.addEventListener("pageshow", (e) => { if (e.persisted) reset("", false); });
}
clearData();
render();
