import { assert, digest, feed, type State } from "./engine.ts";
import { buildOffice, type Desk, editOffice, forReaders, freshOffice, type Seed } from "./office.ts";
import { forgetBinding, modifyControl } from "./control.ts";
import { requireCurrent } from "./office.ts";
import { review } from "./review.ts";
import { issueView, verifyOffice } from "./phone_view.mjs";
import { fields, requireOK } from "./planning.ts";

const challengeFor = (owner: string, grant: string) => digest("pf/desk/1/" + owner + "/" + grant);
export async function startDesk(key: string, ownerHash: string, sessionEnd: number) {
  assert(/^[a-f0-9]{64}$/.test(ownerHash), "access");
  const viewGrant = await issueView(key, sessionEnd);
  return { viewGrant, challenge: await challengeFor(ownerHash, viewGrant) };
}
export async function authorized(key: string, ownerHash: string, body: Record<string, unknown>) {
  const { grant, proof } = body;
  assert(
    /^[a-f0-9]{64}$/.test(ownerHash) && typeof grant === "string" && grant.length === 111 &&
      typeof proof === "string" &&
      await verifyOffice(key, grant, await challengeFor(ownerHash, grant), proof),
    "access",
  );
}
export async function compose(s: State, seq: number, p: Seed | undefined, strict = false) {
  const f = feed(s, seq);
  let decisions: Awaited<ReturnType<typeof review>> | null = null;
  let desk: Desk | undefined;
  const current = s.office ?? freshOffice();
  if (current.paused === undefined) current.paused = p?.enabled === false;
  try {
    if (!p?.mobile && (strict || s.office)) throw Error("desk_source");
    decisions = await review(
      { ...f, paypalProof: s.paypal && !s.paypalIssue ? s.paypalProof : [] },
      p?.mobile ? { ...p, enabled: true } : p,
      s.questions ??= {},
    );
    if (p?.mobile) {
      desk = buildOffice(p, f, decisions, current);
      if (current.paused) decisions = null;
    }
  } catch (error) {
    // Keep the collector running. Never silently publish a stale Mac fallback
    // over an existing owner edit or claim that a broken review is complete.
    if (strict) throw error;
    decisions = null;
  }
  const book = desk ? forReaders(desk) : undefined;
  const payload = {
    ...f,
    review: decisions,
    ...(book ? { book } : s.office || p?.mobile ? { bookUnavailable: true } : {}),
  };
  return { payload, desk };
}
export async function inspectDesk(s: State, seq: number, p: Seed | undefined) {
  const { desk } = await compose(s, seq, p, true);
  requireOK(desk, "desk_source");
  return desk;
}
export async function applyEdit(s: State, d: Desk, body: Record<string, unknown>, preview = false) {
  fields(body, "action grant proof version command" + (preview ? "" : " confirmed"));
  requireOK(preview ? body.action === "preview" : body.action === "adjust" && body.confirmed === true);
  return applyCommand(s,d,body.version,body.command);
}
export async function applyCommand(s:State,d:Desk,version:unknown,command:unknown) {
  if((command as Record<string,unknown>)?.op==="control"){
    requireCurrent(d,version);
    const change=command as Record<string,unknown>;
    if(change.task!=="automation")return await modifyControl(s,d,command);
    fields(change,"op task paused");
    command={op:"pause",paused:change.paused};
  }
  const after = await editOffice(
    s.office ?? { ...freshOffice(), paused: d.paused },
    d,
    version,
    command,
  );
  const extra = after.office.accounts.slice(s.office?.accounts.length ?? 0);
  for (const a of extra) {
    requireOK(s.aliases.length < 50 && !s.aliases.some((x) => x.alias === a.account), "desk_duplicate");
    s.aliases.push({ alias: a.account, currency: a.currency, kind: a.kind, custom: true });
  }
  for (const old of s.office?.accounts ?? []) {
    if (after.office.accounts.some((x) => x.account === old.account)) continue;
    const name = old.account;
    requireOK(
      !s.connections[name] && !s.identities[name] && !s.sources[name] &&
        s.aliases.some((a) => a.alias === name && a.custom === true),
      "desk_account",
    );
    forgetBinding(s,name);
    s.aliases = s.aliases.filter((a) => a.alias !== name);
    if (s.preferences?.accounts.some((a) => a.alias === name)) {
      s.preferences.accounts = s.preferences.accounts.filter((a) => a.alias !== name);
      s.preferences.revision++;
    }
  }
  s.office = after.office;
  return { file: after.file, focus: after.focus };
}
export function difference(a: Desk, b: Desk) {
  const byKey = new Map(a.rows.map((t) => [t.id, t]));
  const changes = b.rows.flatMap((t) => {
    const before = byKey.get(t.id);
    if (
      before && before.category === t.category && before.status === t.status && before.kind === t.kind
    ) return [];
    return [{ id: t.id, category: t.category, kind: t.kind, status: t.status }];
  });
  return { changes, count: changes.length };
}
