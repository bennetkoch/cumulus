// Offline sample only. The caller cannot supply cash flows, an identity,
// remote content, a path or a script. All figures come from the public fixture.
'use strict';
(() => {
  const {summary} = globalThis.CumulusSample;
  const bytes = text => new TextEncoder().encode(text).length;
  const categories = ['home','bills','groceries','transit','dining','takeaway','coffee','shopping','taxi','digital','sport','travel','other'];
  const measures = ['spending','income','margin'];
  const invalid = () => { throw new RangeError('Invalid dashboard'); };
  const exact = (obj, keys) => obj && typeof obj === 'object' && !Array.isArray(obj) &&
    Object.keys(obj).length === keys.length && keys.every(k => Object.hasOwn(obj,k));
  const plain = (s,limit,multi=false) => typeof s === 'string' && s.trim() && bytes(s) <= limit &&
    !/[\p{Cf}\p{Cs}\u0000-\u0009\u000b-\u001f\u007f-\u009f\u2028\u2029]/u.test(s) &&
    s.split('\n').length <= (multi ? 10 : 1);
  function parse(text) {
    // Imports are standalone drafts, never edits to a live dashboard.
    if (typeof text !== 'string' || text.length>20480 || bytes(text)>20480) invalid();
    const item = JSON.parse(text);
    if (!exact(item,['id','if_revision','currency','title','blocks']) ||
        !plain(item.id,40) || !/^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$/.test(item.id) ||
        item.if_revision !== 'new' || item.currency !== summary.currency || !plain(item.title,120) ||
        !Array.isArray(item.blocks) || item.blocks.length<1 || item.blocks.length>12) invalid();
    const unique = new Set();
    for (const b of item.blocks) {
      if (!b || typeof b!=='object' || !Object.hasOwn(b,'kind')) invalid();
      const keys = ['kind'];
      if (Object.hasOwn(b,'category')) {
        if (!categories.includes(b.category) ||
            !(b.kind==='budget' || (b.measure==='spending' && ['metric','trend'].includes(b.kind)))) invalid();
        keys.push('category');
      }
      switch (b.kind) {
        case 'note':
        case 'action':
          if (!plain(b.text,b.kind==='note'?1400:420,true)) invalid();
          keys.push('text');
          break;
        case 'metric':
        case 'trend':
          if (!measures.includes(b.measure)) invalid();
          keys.push('measure');
          break;
        case 'breakdown':
          break;
        case 'budget':
        case 'savings': {
          const key = b.kind+'-'+(b.category || '*');
          if (unique.has(key) || summary.protected_categories.includes(b.category) ||
              !Number.isSafeInteger(b.amount_minor) || b.amount_minor>(100_000_000_000) ||
              b.amount_minor < (b.kind==='budget'?0:1) || !plain(b.start_month,7) ||
              !/^(?:19|20)\d{2}-(0[1-9]|1[0-2])$/.test(b.start_month)) invalid();
          keys.push('start_month','amount_minor');
          unique.add(key);
          break;
        }
        default: invalid();
      }
      if (!exact(b,keys)) invalid();
    }
    return item;
  }
  function series(block) {
    const cap = block.kind==='budget';
    const target = cap || block.kind==='savings';
    const metric = block.measure ?? (cap?'spending':'margin');
    return summary.months.map(row => {
      const actual = block.category ? (row.spending_by_category_minor[block.category] ?? 0) : row[metric+'_minor'];
      const value = {month:row.month};
      if (row.observed_accounts) value.actual_minor=actual;
      if (block.start_month && row.month<block.start_month) value.status='before_start';
      else if (!row.observed_accounts) value.status='missing';
      else if (row.observed_accounts<summary.accounts) value.status='partial';
      else if (!row.closed || row.pending_or_review_excluded) value.status='pending';
      else if (target) {
        value.headroom_minor=cap ? block.amount_minor-actual : actual-block.amount_minor;
        value.status=value.headroom_minor>=0?'met':'missed';
      } else value.status='observed';
      return value;
    });
  }
  function prompt(language,withIncome) {
    const english = language==='en';
    const question = english
      ? 'Study this fictional Cumulus household. Where could I spend less while keeping sport and travel? Compare delivery costs with extra groceries. Explain the tradeoff and suggest a practical next step.'
      : 'Prüfe diesen fiktiven Cumulus-Haushalt. Wo könnte ich sparen, ohne bei Sport oder Reisen zu kürzen? Vergleiche Lieferdienste mit zusätzlichen Einkäufen. Erkläre den Unterschied und schlage einen konkreten Schritt vor.';
    const instructions = english
      ? 'Return one JSON object. Use plain English for notes and suggestions. No markup, links, code, personal names, account details or payments. Use a new short lowercase id, if_revision "new", and at most 12 blocks following the example. Replace the example title, analysis, limits and steps. Cumulus recalculates observed values. Do not treat partial or pending months as successful.'
      : 'Antworte mit genau einem JSON-Objekt. Formuliere Hinweise und Empfehlungen in einfachem Deutsch. Kein Markup, keine Links, kein Code, keine Namen, Kontodaten oder Zahlungen. Nutze eine neue kurze id in Kleinbuchstaben, if_revision "new" und bis zu 12 Blöcke nach dem Beispiel. Ersetze Titel, Analyse, Limits und Schritte. Cumulus berechnet Istwerte selbst. Unvollständige oder vorläufige Monate belegen keinen Erfolg.';
    const facts = JSON.parse(JSON.stringify(summary));
    const example = JSON.parse(JSON.stringify(globalThis.CumulusSample[language]));
    if (!withIncome) {
      for (const row of facts.months) { delete row.income_minor; delete row.margin_minor; }
      delete facts.method;
      example.blocks = example.blocks.filter(b=>!['income','margin'].includes(b.measure) && b.kind!=='savings');
    }
    const rules = [
      'currency EUR, scale 100. amount_minor = integer cents. start_month = YYYY-MM.',
      'note: text <= 1400 UTF-8 bytes. action: text <= 420 bytes. breakdown: no fields besides kind.',
      'budget: monthly amount_minor and start_month. Category optional. No protected categories.',
      'metric / trend: measure = ' + (withIncome?'spending, income or margin':'spending') + '. Optional category on spending.',
      withIncome ? 'savings: monthly income minus spending target. Use positive amount_minor and start_month.' : 'No income, margin or savings blocks.',
      'Pending or unreviewed entries are excluded. Missing data is unknown.'
    ];
    return [question,instructions,rules.join('\n'),'Example\n'+JSON.stringify(example),'Sample\n'+JSON.stringify(facts)].join('\n\n');
  }
  globalThis.CumulusBoards = Object.freeze({parse,series,prompt});
})();
