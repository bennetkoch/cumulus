'use strict';
// Prices and goals use integer cents. Only the bundled fictional dataset is
// accepted by this preview. The Mac calculation remains the reference.
(() => {
  const sum = xs => xs.reduce((a,b) => a+b, 0);
  const less = (a,b) => { const i = a.findIndex((x,i) => x!==b[i]); return i>=0 && a[i]<b[i] };
  const rows = (a,b) => a.key === b.key ? 0 : a.key<b.key ? -1 : 1;
  function plan(data,target,pace,protect=['sport','travel']) {
    const choices = data.categories.filter(c=>c.eligible && !protect.includes(c.key)).sort(rows).map(c=>{
      const baseline = c.net.slice(0,3).sort((a,b)=>a-b)[1];
      return Array.from({length:pace},(_,i)=>{
        const percent = (i+1)*15;
        const reduction = Math.trunc(baseline*percent/10000)*100;
        const cap = baseline-reduction;
        const replay = c.net.slice(3).map(n=>Math.min(Math.max(0,n-cap),Math.floor(Math.max(n,0)*percent/100)));
        return {key:c.key,baseline,percent,cap,reduction,replay,cost:4+(i+1)**2};
      }).filter(x=>x.reduction>0);
    });
    let best=[target,0,0], steps=[];
    const selected=[];
    function visit(i,total,cost) {
      if (i===choices.length || total>=target) {
        const score=[Math.max(0,target-total),cost,Math.max(0,total-target)];
        if (less(score,best)) { best=score; steps=selected.slice() }
        return;
      }
      visit(i+1,total,cost);
      for (const x of choices[i]) {
        selected.push(x); visit(i+1,total+x.reduction,cost+x.cost); selected.pop();
      }
    }
    visit(0,0,0);
    steps.sort((a,b)=>b.reduction-a.reduction||rows(a,b));
    const replay=[0,1,2].map(i=>sum(steps.map(s=>s.replay[i])));
    return {steps,planned:sum(steps.map(s=>s.reduction)),replay};
  }

  function optimize(data,target,protect=['sport','travel'],limit=10) {
    const choices = data.options.filter(x=>!protect.includes(x.key)).sort(rows).map(option=>{
      const row=data.categories.find(c=>c.key===option.key);
      if (!row?.eligible) return [];
      return Array.from({length:Math.min(option.max,...row.purchases.slice(0,3))},(_,i)=>{
        const count=i+1;
        const effect=row.purchases.map((n,i)=>{
          if (!n) return 0;
          const r=Math.min(count,n);
          return Math.min(Math.max(0,row.net[i]),Math.floor(row.gross[i]*r/n))-option.cost*r;
        });
        return {...option,count,effect};
      });
    });
    const picked=[];
    let best=[target,0,0,0], changes=[],minimum=0;
    function visit(i,n,a,b,c) {
      if (i===choices.length || n===limit) {
        const low=Math.min(a,b,c);
        const score=[Math.max(0,target-low),n,picked.length,-low];
        if (less(score,best)) { best=score; changes=picked.slice(); minimum=low }
        return;
      }
      visit(i+1,n,a,b,c);
      for (const x of choices[i]) if (x.count+n<=limit) {
        picked.push(x);
        visit(i+1,n+x.count,a+x.effect[0],b+x.effect[1],c+x.effect[2]);
        picked.pop();
      }
    }
    visit(0,0,0,0,0);
    const net=[3,4,5].map(i=>sum(changes.map(c=>c.effect[i])));
    return {changes,count:sum(changes.map(c=>c.count)),minimum,net};
  }
  // Fixed hold-out month. Re-optimizing the plan must not alter this decision.
  function remember(data,plan,target) {
    const lines=plan.steps.map(s=>({...s,spent:data.followUp[s.key]}));
    if (!lines.length||!lines.every(x=>Number.isSafeInteger(x.spent))) return null;
    return {target,lines,planned:plan.planned,difference:sum(lines.map(s=>s.baseline-s.spent))};
  }
  globalThis.KonturModel=Object.freeze({plan,optimize,remember});
})();
