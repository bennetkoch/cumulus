/* Local visual preferences. Never read a ledger, send a request or use the clipboard without a click. */
'use strict';
var ktUIText=globalThis.KonturText || String;
(() => {
  const presets = [
    [ktUIText('Horizont'), 'KT1-light-2056DC-7455B7-76BAFF-72-0'],
    [ktUIText('Spektrum'), 'KT1-dark-9FC6FE-B5A1FF-1D3450-72-0'],
    [ktUIText('Ozean'), 'KT1-dark-93DAFF-80EDDB-065BFF-96-0'],
    [ktUIText('Moos'), 'KT1-light-47BC8A-D1F88F-106249-51-0'],
    [ktUIText('Graphit'), 'KT1-dark-F2F2F7-9CACF7-434961-32-1']
  ];
  const store = 'kontur.display.v1';
  const standard = presets[0][1];
  const root = document.documentElement;
  const darkSystem = matchMedia('(prefers-color-scheme:dark)');
  const highSystem = matchMedia('(prefers-contrast:more)');
  const flatSystem = matchMedia('(prefers-reduced-transparency:reduce)');
  const valid = code => typeof code === 'string' && code.length <= 54 &&
    /^KT1-(?:dark|light|system)-[0-9A-F]{6}-[0-9A-F]{6}-[0-9A-F]{6}-(?:0|[1-9]\d?|100)-[01]$/.test(code) && !/\s/.test(code);
  let design = standard;
  try { const value = localStorage.getItem(store); if (valid(value)) design = value } catch {}
  const rgb = n => [n >> 16, (n >> 8) & 255, n & 255];
  const hex = n => '#' + n.toString(16).padStart(6,'0');
  function blend(a,b,k) {
    return rgb(a).reduce((out,v,i) => out * 256 + Math.round(v + (rgb(b)[i] - v) * k),0)
  }
  function luminance(x) {
    return rgb(x).reduce((l,v,i) => {
      const u=v/255;
      return l+[0.2126,0.7152,0.0722][i]*(u<=0.04045 ? u/12.92 : ((u+0.055)/1.055)**2.4)
    },0);
  }
  function ratio(a,b) {
    const x=luminance(a)+0.05, y=luminance(b)+0.05;
    return Math.max(x,y)/Math.min(x,y)
  }
  function legible(a,b,goal) {
    if (ratio(a,b)>=goal) return a;
    const end=ratio(0,b)>ratio(0xffffff,b) ? 0 : 0xffffff;
    let low=0,high=1;
    for (let i=0;i<12;i++) {
      const mid=(low+high)/2;
      if (ratio(blend(a,end,mid),b)>=goal) high=mid;
      else low=mid;
    }
    return blend(a,end,high)
  }
  function colors(code,systemDark,more,flat) {
    const [,mode,one,two,back,d,boost]=code.split('-');
    const dark=mode==='dark'||(mode==='system' && systemDark);
    const strong=more||boost==='1';
    const depth=flat ? 0 : Number(d)/100;
    const tint=parseInt(back,16), goal=strong?7:4.7;
    const ink=dark?0xf9fafc:0x141c2c;
    const paper=dark?(strong?0:0x090e16):(strong?0xffffff:0xf9fafc);
    const surface=blend(dark?0x101216:0xffffff,tint,strong?0:0.026*depth);
    const raised=blend(dark?0x20242b:0xe9ebef,tint,strong?0:0.060*depth);
    const hero=blend(0x0b0e16,tint,(strong?0.065:0.23)*depth);
    const muted=legible(dark?0xadb2bf:0x405068,raised,goal);
    const accent=legible(parseInt(one,16),raised,goal);
    const counter=legible(parseInt(two,16),raised,goal);
    const onHero=legible(parseInt(one,16),hero,goal);
    const altHero=legible(parseInt(two,16),hero,goal);
    const warning=legible(dark?0xfcc58b:0x974218,raised,goal);
    const onFill=ratio(0,accent)>=ratio(0xffffff,accent)?0:0xffffff;
    return {dark,strong,depth,tint,ink,paper,surface,raised,hero,muted,accent,counter,onHero,altHero,warning,onFill}
  }
  const rgba = (n,a) => 'rgba('+rgb(n).join(',')+','+a+')';
  let mounted;
  function apply() {
    const p = colors(design,darkSystem.matches,highSystem.matches,flatSystem.matches);
    const {ink,depth,dark,strong,tint,surface,paper}=p;
    root.setAttribute('data-kt-mode',dark?'dark':'light');
    root.setAttribute('data-kt-contrast',strong?'high':'normal');
    const tokens = {};
    for (const [k,v] of Object.entries(p)) if (Number.isInteger(v) && k!=='depth') tokens[k]=hex(v);
    root.setAttribute('data-kt-horizon',!strong && depth>0 && design.split('-').slice(2,5).join('-')===standard.split('-').slice(2,5).join('-')?'yes':'no');
    const familiar=design.split('-').slice(2,5).join('-')===standard.split('-').slice(2,5).join('-');
    // Same six stops as the native drawing. The brand and bank marks
    // keep their own palettes, even when their parent's appearance changes.
    const raw=design.split('-').slice(2,5).map(c=>parseInt(c,16));
    const spectrum=familiar?[0x3439ff,0x50e9ff,0xc6bfff,0x8846ff,0xff358f,0xff9a48]:
      [raw[2],raw[0],p.accent,p.counter,raw[1],blend(raw[1],raw[0],0.38)];
    spectrum.forEach((color,i)=>{tokens['art'+i]=hex(color)});
    tokens.action=hex(p.accent);
    tokens.onAction=hex(p.onFill);
    tokens.float=rgba(p.surface,flatSystem.matches?1:0.92);
    tokens.depth=String(depth);
    tokens.iconShadow='drop-shadow(0 '+(6*depth)+'px '+(7*depth)+'px '+rgba(0,depth*(dark?0.72:0.23))+')';
    tokens.line=rgba(ink,strong?0.38:0.14);
    tokens.glass=rgba(paper,0.9);
    tokens.soft=rgba(ink,dark?0.065:0.05);
    tokens.hover=rgba(ink,0.09);
    tokens.wash=hex(blend(surface,p.accent,strong?0.045:0.095));
    tokens.shadow='0 '+12*depth+'px '+30*depth+'px '+rgba(0,depth*(dark?0.50:0.12))+
      ',0 '+2*depth+'px '+5*depth+'px '+rgba(0,depth*(dark?0.4:0.08))+
      ',inset 0 1px '+rgba(0xffffff,depth*(dark?0.11:0.94));
    tokens.shine='linear-gradient(147deg,'+rgba(0xffffff,depth*(dark?0.038:0.12))+',transparent 58%,'+rgba(0,depth*(dark?0.085:0.015))+')';
    const power=depth*depth*(strong?0.12:dark?(familiar?0.96:0.55):0.19);
    tokens.sky='radial-gradient(ellipse 76% 590px at 84% -145px,'+rgba(tint,power)+',transparent 98%),'+
      'radial-gradient(ellipse 92% 1120px at -14% 93%,'+rgba(p.accent,0.08*power)+',transparent 52%),'+
      'radial-gradient(ellipse 110% 1350px at -57% 1050px,'+rgba(tint,power*0.18)+' 71%,transparent 71.1%),'+
      'radial-gradient(ellipse 129% 1400px at -56% 1090px,'+rgba(tint,power*0.10)+' 70.9%,transparent 71%)';
    for (const [k,v] of Object.entries(tokens)) root.style.setProperty('--kt-'+k,v);
    const theme=document.querySelector('meta[name="theme-color"]');
    if (theme) theme.content=hex(paper);
    if (mounted?.el.isConnected) mounted.refresh();
    else mounted=undefined;
  }
  function change(code) {
    if (!valid(code)) return false;
    design=code;
    apply();
    try {
      if (code===standard) localStorage.removeItem(store);
      else localStorage.setItem(store,code)
    } catch { if (mounted) mounted.note(ktUIText('Design gilt in diesem Tab. Der Browser erlaubt kein Speichern.')) }
    return true
  }
  function part(i,value) {
    const fields=design.split('-');
    fields[i]=value;
    return change(fields.join('-'))
  }
  function mount(el) {
    el.replaceChildren();
    const make=(parent,tag,cls,text)=>{
      const item=document.createElement(tag);
      if(cls) item.className=cls;
      if(text!==undefined) item.textContent=text;
      parent.append(item);
      return item
    };
    const action=(parent,text,fn)=>{
      const b=make(parent,'button','',text);
      b.type='button'; b.addEventListener('click',fn); return b
    };
    const grid=make(el,'div','kt-settings');
    const pane=make(grid,'section','kt-choices');
    const intro=make(pane,'div','kt-sample');
    const demo=make(intro,'div','kt-raised');
    const heading=make(demo,'div');
    make(heading,'strong','', ktUIText('Design'));
    make(heading,'span','', ktUIText('Live-Vorschau'));
    const bars=make(demo,'div','kt-columns');
    bars.setAttribute('aria-hidden','true');
    for (let i=0;i<6;i++) make(bars,'i');
    const modes=make(pane,'div','kt-modes');
    modes.setAttribute('role','group'); modes.setAttribute('aria-label',ktUIText('Darstellung'));
    const choices=[['dark',ktUIText('Dunkel')],['light',ktUIText('Hell')],['system','System']].map(([mode,title])=>[mode,action(modes,title,()=>part(1,mode))]);
    const list=make(pane,'div','kt-palettes');
    const tiles=presets.map(([title,code])=>{
      const b=action(list,'',()=>change(code));
      const palette=make(b,'div','kt-swatches');
      for(const n of [4,3,2]) make(palette,'i').style.backgroundColor='#'+code.split('-')[n];
      make(b,'span','',ktUIText(title));
      return [code,b]
    });
    const prefs=make(grid,'section','kt-values');
    const controls=make(prefs,'div','kt-inputs');
    const swatches=[ktUIText('Akzentfarbe'),ktUIText('Kontrastfarbe'),ktUIText('Hintergrund')].map((label,i)=>{
      const line=make(controls,'div','kt-row');
      const caption=make(line,'label','',label);
      const edit=make(line,'input','kt-hex');
      edit.type='text'; edit.maxLength=7; edit.autocomplete='off'; edit.spellcheck=false;
      edit.setAttribute('aria-label',label+ktUIText(' als Hexwert'));
      const picker=make(line,'input','kt-color');
      picker.type='color'; picker.id=caption.htmlFor='kt-pick-'+i;
      picker.addEventListener('input',()=>part(i+2,picker.value.slice(1).toUpperCase()));
      edit.addEventListener('change',()=>{
        const candidate=edit.value.trim().replace(/^#/,'').toUpperCase();
        if (!/^[0-9A-F]{6}$/.test(candidate) || !part(i+2,candidate)) {
          edit.value='#'+design.split('-')[i+2]; note(ktUIText('Bitte sechs Hexziffern eingeben.'))
        } else { edit.value='#'+candidate; note('') }
      });
      edit.addEventListener('keydown',e=>{ if(e.key==='Enter') {e.preventDefault();edit.blur()} });
      return [edit,picker]
    });
    const sliders=make(controls,'label','kt-row kt-depth',ktUIText('Tiefe'));
    const slider=make(sliders,'input');
    slider.type='range'; slider.min='0';slider.max='100';slider.setAttribute('aria-label',ktUIText('Schatten und Hintergrundtiefe'));
    const percent=make(sliders,'span');
    slider.addEventListener('input',()=>part(5,slider.value));
    const boost=make(controls,'label','kt-row',ktUIText('Kontrast erhöhen'));
    const box=make(boost,'input');box.type='checkbox';
    box.addEventListener('change',()=>part(6,box.checked?'1':'0'));
    const status=make(prefs,'div','kt-note');status.setAttribute('role','status');
    const note=text=>{status.textContent=text};
    make(prefs,'p','kt-hint',ktUIText('Die Textfarben passen sich der Lesbarkeit an. Das Design bleibt in diesem Browser.'));
    const share=make(prefs,'details','kt-transfer');
    make(share,'summary','',ktUIText('Design übertragen'));
    make(share,'p','',ktUIText('Der Code enthält nur die Darstellung. Übernimm ihn in der App oder in einem anderen Browser.'));
    const codeLine=make(share,'code');
    action(share,ktUIText('Designcode kopieren'),async()=>{
      try{await navigator.clipboard.writeText(design);note(ktUIText('Designcode kopiert.'))}
      catch{note(ktUIText('Markiere und kopiere den Code direkt.'))}
    });
    const input=make(share,'input');input.placeholder=ktUIText('Designcode einfügen');input.setAttribute('aria-label',ktUIText('Designcode einfügen'));
    input.maxLength=54;input.autocomplete='off';input.spellcheck=false;
    action(share,ktUIText('Übernehmen'),()=>{
      if(change(input.value.trim())){input.value='';note(ktUIText('Design übernommen.'))}
      else note(ktUIText('Ungültiger Designcode.'))
    });
    action(prefs,ktUIText('Standard wiederherstellen'),()=>{note('');change(standard);input.value=''}).className='kt-reset';
    const refresh=()=>{
      const fields=design.split('-');
      for (const [name,btn] of choices) btn.setAttribute('aria-pressed',String(fields[1]===name));
      for (const [code,btn] of tiles) btn.setAttribute('aria-pressed',String(design===code));
      swatches.forEach(([edit,picker],i)=>{
        const v='#'+fields[i+2]; picker.value=v;
        if(document.activeElement!==edit)edit.value=v;
      });
      slider.value=fields[5];percent.textContent=fields[5]+' %';box.checked=fields[6]==='1';
      codeLine.textContent=design;
    };
    mounted={el,refresh,note};refresh()
  }
  for (const media of [darkSystem,highSystem,flatSystem]) media.addEventListener('change',apply);
  window.addEventListener('storage',e=>{
    if(e.key===store||e.key===null) { design=valid(e.newValue)?e.newValue:standard;apply() }
  });
  window.KonturDesign=Object.freeze({mount});
  apply();
})();
