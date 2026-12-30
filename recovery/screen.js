// The only allowed inputs are a file explicitly selected here and its
// matching user-held key. There is no sync, storage or remote path.
const text = {
  en: {
    title: "Open a backup · Cumulus",
    chooseTitle: "Open your backup.",
    chooseLead: "Get a readable copy of your Cumulus data on this device. No app or sign-in required.",
    choose: "Choose backup",
    drop: "or drop an encrypted backup or rescue file here",
    readingTitle: "Checking your file…",
    readingLead: "The original stays unchanged.",
    unlockTitle: "Enter your backup key.",
    unlockLead: "Use the key you saved when you created this particular backup.",
    keyLabel: "Backup key",
    rescueTitle: "Open a server copy.",
    rescueLead: "Use the sync recovery key for this workspace. Keep it private, even from your host.",
    rescueLabel: "Sync recovery key",
    earlier: "This copy may be older than your current data. Check the counts before saving. Switching tabs closes the preview.",
    hint: "48 characters, starting with CMK1-. Never share this key.",
    unlock: "Open backup",
    waitingTitle: "Opening your backup…",
    waitingLead: "The check runs on this device.",
    readyTitle: "Your backup is open.",
    readyLead: "Check the counts before saving. This preview closes when you switch tabs.",
    accounts: "Accounts", entries: "Entries",
    consent: "I understand that anyone with the JSON file can read its contents, including names, amounts and notes.",
    scope: "What do you want to save?",
    single: "One account", full: "Full workspace",
    account: "Account", select: "Choose an account",
    reveal: "Show names", mask: "Hide names", row: "entry", rows: "entries",
    noRows: "No account in this view is available for a journal. Only the complete workspace can be saved here.",
    journalNote: "The journal leaves out account and merchant names, IDs, notes and plans. You can open it in Cumulus Journal.",
    journalConsent: "I understand that anyone with this file can read dates, amounts and categories for the selected account.",
    journal: "This account needs the Cumulus app to apply its rules. No file was saved.",
    save: "Save workspace JSON", saveJournal: "Save journal JSON", chooseFormat: "Save JSON",
    savedJournal: "Look for Cumulus-Journal.json. It contains one account. Keep the original encrypted backup to restore your workspace.",
    reset: "Choose another file", lock: "Close without saving", cancel: "Cancel",
    savedTitle: "Check your downloads.",
    savedLead: "Look for Cumulus.json. Keep it private and keep your original backup until you’ve checked the copy.",
    privacy: "Runs locally. No upload or analytics.",
    unavailableTitle: "Open the file locally.",
    unavailableLead: "Open the downloaded HTML file directly in an up-to-date browser. This tool cannot unlock backups on a website or inside a preview.",
    q1: "Which file do I need?",
    a1: "Choose your encrypted .cumulus export from the Mac or iPhone app, or a rescue file for your own workspace from your host. A full server snapshot, statement or setup file won’t work here.",
    q2: "Where do I find my key?",
    a2: "For a personal backup, use the key you saved when you exported that file. For a rescue file, use your original sync recovery key. An email sign-in code can’t open either file. If you can still open the app, make a new backup and save its key separately.",
    q3: "What happens to my data?",
    a3: "The file opens in this tab. You see counts first. Account names are hidden until you ask. Both downloads are unencrypted. Only the full workspace includes your plan. Pick a private destination outside shared folders. Browser extensions, your clipboard, downloads and device backups are outside this tool’s control. Use a trusted device.",
    key: "Enter all 48 characters, starting with CMK1-.",
    pair: "This backup could not be opened. Check that the key belongs to this file and the file is intact.",
    file: "Choose a complete personal backup or a single encrypted rescue file for your workspace.",
    rescue: "Choose an encrypted rescue file for a single workspace.",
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
    drop: "oder Backup oder Rettungsdatei hier ablegen",
    readingTitle: "Datei wird geprüft …",
    readingLead: "Das Original bleibt unverändert.",
    unlockTitle: "Backup-Schlüssel eingeben.",
    unlockLead: "Verwende den Schlüssel, den du beim Erstellen dieses Backups gesichert hast.",
    keyLabel: "Backup-Schlüssel",
    rescueTitle: "Serverkopie öffnen.",
    rescueLead: "Nutze den ursprünglichen Schlüssel für die Synchronisierung. Gib ihn auch deinem Anbieter nicht weiter.",
    rescueLabel: "Wiederherstellungsschlüssel",
    earlier: "Diese Kopie kann älter als dein aktueller Stand sein. Prüfe die Anzahl vor dem Speichern. Ein Tabwechsel schließt die Vorschau.",
    hint: "48 Zeichen, beginnend mit CMK1-. Gib den Schlüssel nie weiter.",
    unlock: "Backup öffnen",
    waitingTitle: "Backup wird geöffnet …",
    waitingLead: "Die Prüfung läuft auf diesem Gerät.",
    readyTitle: "Dein Backup ist offen.",
    readyLead: "Prüfe die Anzahl vor dem Speichern. Beim Tabwechsel schließt sich die Vorschau.",
    accounts: "Konten", entries: "Buchungen",
    consent: "Mir ist klar, dass jeder mit der JSON-Datei alle Inhalte lesen kann, auch Namen, Beträge und Notizen.",
    scope: "Was möchtest du sichern?",
    single: "Ein Konto", full: "Alles",
    account: "Konto", select: "Konto auswählen",
    reveal: "Namen anzeigen", mask: "Namen ausblenden", row: "Buchung", rows: "Buchungen",
    noRows: "In dieser Ansicht ist kein Konto für ein Journal verfügbar. Hier kannst du nur den gesamten Arbeitsbereich sichern.",
    journalNote: "Das Journal enthält keine Konto- oder Händlernamen, Kennungen, Notizen oder Pläne. Du kannst es in Cumulus Journal öffnen.",
    journalConsent: "Mir ist klar, dass jeder mit der Datei Datum, Beträge und Kategorien des gewählten Kontos lesen kann.",
    journal: "Öffne dieses Konto in Cumulus, damit alle Regeln korrekt angewendet werden. Es wurde nichts gespeichert.",
    save: "Gesamten Arbeitsbereich sichern", saveJournal: "Journal als JSON sichern", chooseFormat: "JSON sichern",
    savedJournal: "Suche nach Cumulus-Journal.json. Das Journal enthält ein Konto. Behalte das verschlüsselte Backup für die Wiederherstellung.",
    reset: "Andere Datei auswählen", lock: "Ohne Speichern schließen", cancel: "Abbrechen",
    savedTitle: "Schau in die Downloads.",
    savedLead: "Suche nach Cumulus.json und schütze die Datei vor fremdem Zugriff. Behalte das Original, bis du die Kopie geprüft hast.",
    privacy: "Läuft lokal. Kein Upload und kein Tracking.",
    unavailableTitle: "Datei lokal öffnen.",
    unavailableLead: "Öffne die heruntergeladene HTML-Datei direkt in einem aktuellen Browser. Auf Webseiten und in Vorschaufenstern bleibt dein Backup gesperrt.",
    q1: "Welche Datei brauche ich?",
    a1: "Wähle dein verschlüsseltes .cumulus-Backup vom Mac oder iPhone oder die Rettungsdatei deines Anbieters für deinen Arbeitsbereich. Auszüge, Einrichtungsdateien und vollständige Serversicherungen lassen sich hier nicht öffnen.",
    q2: "Wo finde ich meinen Schlüssel?",
    a2: "Bei einem persönlichen Backup brauchst du den Schlüssel, den du beim Export gesichert hast. Bei einer Rettungsdatei brauchst du deinen ursprünglichen Schlüssel für die Synchronisierung. Ein Anmeldecode öffnet keine der beiden Dateien. Wenn sich die App noch öffnen lässt, erstelle ein neues Backup und sichere den Schlüssel separat.",
    q3: "Was passiert mit meinen Daten?",
    a3: "Die Datei öffnet sich in diesem Tab. Zuerst siehst du nur die Anzahl der Konten und Buchungen. Kontonamen kannst du einblenden. Beide Downloads sind unverschlüsselt. Nur der gesamte Arbeitsbereich enthält deine Planung. Wähle einen geschützten Speicherort außerhalb geteilter Ordner. Das Werkzeug hat keinen Einfluss auf Browser-Erweiterungen, Zwischenablage, Downloads oder Gerätesicherungen. Nutze ein vertrauenswürdiges Gerät.",
    key: "Gib alle 48 Zeichen ein. Der Schlüssel beginnt mit CMK1-.",
    pair: "Öffnen fehlgeschlagen. Prüfe, ob der Schlüssel zu genau diesem Backup gehört und die Datei vollständig ist.",
    file: "Wähle ein vollständiges persönliches Backup oder eine verschlüsselte Rettungsdatei für deinen Arbeitsbereich.",
    rescue: "Wähle eine verschlüsselte Rettungsdatei für einen einzelnen Arbeitsbereich.",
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
const accountSelect = by("account"), single = by("one"), full = by("full");
let revealing = false, journalSaved = false;
let lang = "en", view = local ? "choose" : "unavailable", notice = "";
let fileBytes = null, result = null, variant = null, serial = 0;

function clearData() {
  serial++;
  fileBytes?.fill(0);
  fileBytes = null;
  result?.bytes.fill(0);
  result = null;
  variant = null;
  revealing = journalSaved = false;
  single.checked = full.checked = false;
  accountSelect.replaceChildren();
  fileInput.value = "";
  keyInput.value = "";
  agree.checked = false;
  by("accounts").textContent = "";
  by("entries").textContent = "";
  by("surface").classList.remove("target");
}

function selection() {
  if (!result || view !== "ready") return "";
  if (full.checked && !single.checked) return "full";
  if (single.checked && !single.disabled && !full.checked && accountSelect.value !== "") return "one";
  return "";
}

function formats(copy, ready) {
  let accounts = [];
  if (ready) {
    try { accounts = journalAccounts(result.bytes, revealing); } catch { /* full export only */ }
  }
  by("scope").disabled = !ready;
  single.disabled = !ready || !accounts.length;
  const one = single.checked && !single.disabled;
  by("noRows").hidden = !ready || !!accounts.length;
  by("pick").hidden = accountSelect.disabled = !one;
  by("reveal").textContent = revealing ? copy.mask : copy.reveal;
  by("reveal").setAttribute("aria-pressed", String(revealing));
  const position = accountSelect.value;
  accountSelect.replaceChildren();
  if (one) {
    accountSelect.add(new Option(copy.select, ""));
    accounts.forEach((card, i) => {
      const prefix = copy.account + " " + (i + 1);
      const name = card.label ? prefix + " · " + card.label : prefix;
      const count = card.entries + " " + (card.entries === 1 ? copy.row : copy.rows);
      accountSelect.add(new Option(name + " · " + card.currency + " · " + count, String(i)));
    });
    accountSelect.value = position;
  }
  by("risk").hidden = agree.disabled = !selection();
  by("warning").textContent = one ? copy.journalConsent : copy.consent;
  by("saveLabel").textContent = one ? copy.saveJournal : full.checked ? copy.save : copy.chooseFormat;
  by("save").disabled = !selection() || !agree.checked;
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
  const restoring = variant === "rescue";
  const stage = restoring && view === "unlock" ? "rescue" : view;
  if (restoring) document.querySelector('[data-copy="keyLabel"]').textContent = copy.rescueLabel;
  by("title").textContent = copy[stage + "Title"];
  by("lead").textContent = restoring && ready ? copy.earlier : copy[stage + "Lead"];
  by("chooser").hidden = !choosing;
  by("entry").hidden = view !== "unlock";
  by("review").hidden = !ready;
  by("choose").disabled = fileInput.disabled = !choosing;
  keyInput.disabled = by("unlock").disabled = view !== "unlock";
  keyInput.setAttribute("aria-invalid", String(notice === "key" || notice === "pair"));
  formats(copy, ready);
  if (view === "saved" && journalSaved) by("lead").textContent = copy.savedJournal;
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
  if (!file || file.size <= 36 || file.size > maxPortableBytes) return reset("file");
  const token = serial;
  show("reading");
  let bytes;
  try {
    bytes = new Uint8Array(await file.arrayBuffer());
    if (serial !== token) return;
    variant = inspectPortableBackup(bytes);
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
  const opening = openPortableBackup(fileBytes, keyInput.value);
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
  const kind = selection();
  if (!local || !kind || !agree.checked || document.hidden) return;
  let url, subset;
  if (kind === "one") {
    try {
      subset = singleAccountJournal(result.bytes, Number(accountSelect.value), new Date().toISOString().slice(0, 10));
    } catch {
      agree.checked = false;
      show("ready", "journal", false);
      return;
    }
  }
  try {
    url = URL.createObjectURL(new Blob([subset || result.bytes], { type: "application/json" }));
    const anchor = document.createElement("a");
    anchor.download = subset ? "Cumulus-Journal.json" : "Cumulus.json";
    anchor.href = url;
    anchor.rel = "noopener noreferrer";
    document.body.append(anchor);
    try { anchor.click(); } finally { anchor.remove(); }
    clearData();
    journalSaved = kind === "one";
    show("saved");
  } catch {
    agree.checked = false;
    show("ready", "download");
  } finally {
    subset?.fill(0);
    if (url) setTimeout(() => URL.revokeObjectURL(url), 1200);
  }
}

document.querySelectorAll("[data-lang]").forEach((button) => {
  button.addEventListener("click", () => {
    if (lang !== button.dataset.lang) agree.checked = false;
    lang = button.dataset.lang;
    render();
  });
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
  for (const field of [single, full, accountSelect]) {
    field.addEventListener("change", () => {
      agree.checked = false;
      notice = "";
      if (field !== accountSelect) revealing = false;
      render();
    });
  }
  by("reveal").addEventListener("click", () => {
    if (!result || !single.checked || single.disabled) return;
    revealing = !revealing;
    agree.checked = false;
    render();
  });
  agree.addEventListener("change", () => {
    by("save").disabled = !agree.checked || !selection();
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
