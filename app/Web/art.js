'use strict';
// Original vector work for the private front end. No transaction values,
// bank names or other owner data enter an illustration or an asset request.
(() => {
  const svg=(tag,attributes={})=>{
    const s=document.createElementNS('http://www.w3.org/2000/svg',tag);
    for(const [k,v] of Object.entries(attributes))s.setAttribute(k,String(v));
    return s;
  };
  let counter=0;
  const add=(p,t,a)=>{const s=svg(t,a);p.append(s);return s};
  // Decorative only. All geometry is local and independent of account values.
  function folio(){
    const root=svg('svg',{viewBox:'0 -9 428 344',class:'k-art kt-illustration',fill:'none','aria-hidden':'true',focusable:'false'});
    const id='folio'+(++counter)+'-';
    const g=add(root,'g',{class:'k-folio','aria-hidden':'true'});
    const defs=add(g,'defs');
    const paint=(key,colors,axis={x1:0,y1:0,x2:1,y2:1})=>{
      const grad=add(defs,'linearGradient',{id:id+key,...axis});
      for(const [offset,c,opacity=1] of colors)add(grad,'stop',{offset,'stop-color':c,'stop-opacity':opacity}).style.stopColor=c;
      return 'url(#'+id+key+')';
    };
    const metal=paint('foil',[[0,'#95bffc'],[.17,'#f9fbff'],[.31,'#899bc6'],[.47,'#e4ecff'],[.66,'#fff6ec'],[.82,'#95b4e0'],[1,'#ecddff']]);
    const light=paint('light',[[0,'#ffffff',.12],[.16,'#ffffff',.93],[.33,'#ffffff',.06],[.71,'#ffffff',.04],[.9,'#ffffff',.83],[1,'#ffffff',.08]],{x1:0,y1:0,x2:1,y2:0});
    const peach=paint('peach',[[0,'#27173d'],[.31,'#6f5cea'],[.6,'#a587fa'],[.77,'#fc9fba'],[.92,'#ffc88b'],[1,'#f27f70']]);
    const blue=paint('blue',[[0,'#783cc4'],[.28,'#8386ff'],[.55,'#3726ba'],[.78,'#7584fe'],[.9,'#a9deff'],[1,'#7e87ed']]);
    const shadow=paint('shade',[[.39,'#08092b',.88],[.75,'#0e101b',.26],[1,'#171b52',0]],{x1:0,y1:0,x2:.38,y2:1});
    const face=paint('face',[[0,'#72beff'],[.42,'#c1e1ff'],[.75,'#e9e7fb'],[1,'#fff4e4']],{x1:0,y1:0,x2:0,y2:1});
    const inks=paint('ink',[[0,'#575aff'],[.22,'#6aeaff'],[.41,'#d1ebff'],[.59,'#a1a3ff'],[.74,'#c58bff'],[.9,'#ff89b4'],[1,'#ffcca4']],{x1:0,y1:0,x2:1,y2:.28});
    const panel={width:310,height:187,rx:18};
    const clip=add(defs,'clipPath',{id:id+'mask'});add(clip,'rect',panel);
    for(const [matrix,fill,step] of [
      ['.99 -.035 .15 .91 46 128',peach,0],
      ['.965 -.215 .37 .82 29 131',blue,1],
      ['.90 -.37 .57 .73 19 130',face,2]
    ]){
      const card=add(g,'g',{transform:'matrix('+matrix+')'});
      add(card,'rect',{...panel,y:6,fill:'#080921',opacity:.46});
      add(card,'rect',{...panel,y:3,fill:step===2?inks:fill,stroke:'#0b1235','stroke-opacity':.5});
      add(card,'rect',{...panel,y:2,fill,stroke:light});
      add(card,'rect',{...panel,fill});
      if(step<2){
        add(card,'rect',{...panel,fill:shadow});
        add(card,'rect',{...panel,fill:'none',stroke:light,'stroke-width':1.6});
        continue;
      }
      const clipping=add(card,'g',{'clip-path':'url(#'+id+'mask)'});
      // Cumulus cover. Keep the chip to the left of the primary mark.
      add(clipping,'image',{href:'./horizon.webp',width:310,height:187,opacity:.51,preserveAspectRatio:'none'});
      const mist=add(defs,'radialGradient',{id:id+'mist',gradientUnits:'userSpaceOnUse',cx:74,cy:93,r:172});
      for(const [offset,c,opacity] of [[0,'#8ef6ff',.52],[.55,'#fff',.20],[1,'#fff',0]]){
        add(mist,'stop',{offset,'stop-color':c,'stop-opacity':opacity}).style.stopColor=c;
      }
      add(clipping,'rect',{...panel,fill:'url(#'+id+'mist)'});
      const reflection=paint('gloss',[[0,'#fff',.12],[.42,'#fff',0],[.82,'#fff',.08],[1,'#fff',0]],{gradientUnits:'userSpaceOnUse',x1:0,y1:0,x2:290,y2:90});
      add(clipping,'rect',{...panel,fill:reflection});
      add(card,'rect',{...panel,fill:'none',stroke:metal,'stroke-width':1.2,opacity:.72});
      add(card,'rect',{x:2,y:2,width:306,height:183,rx:16,stroke:light,'stroke-width':.75,opacity:.46,fill:'none'});
      add(card,'text',{x:23,y:37,'text-anchor':'start','font-family':'Inter, system-ui, sans-serif',
        'font-weight':600,'font-size':24,'letter-spacing':-1.2,fill:'#0f1b2a',
        textLength:98,lengthAdjust:'spacingAndGlyphs'}).textContent='Cumulus';
      // Match the navigation mark, including in the offline single-file build.
      const logo=document.querySelector('img.mark[data-cloud="cumulus"]')?.getAttribute('src');
      if(logo==='./mark.svg'||logo?.startsWith('data:image/webp;base64,'))
        add(card,'image',{x:126,y:13,width:164,height:164,href:logo,'data-brand':'cumulus'}).style.filter='drop-shadow(0 5px 6px #35498638)';

      const chip=add(card,'g',{transform:'translate(26 100) scale(.87)'});
      add(chip,'rect',{width:42,height:32,rx:6,fill:metal,stroke:'#4e69a1','stroke-width':.8});
      add(chip,'path',{d:'M14 0v6l-4 4H0m0 12h10l4 4v6m14 0v-6l4-4h10M42 10H32l-4-4V0M0 16h10m22 0h10M14 6h14m0 20H14m-4-16v12m22 0V10',stroke:'#383f65','stroke-width':.9,opacity:.86});
      add(card,'path',{transform:'translate(-9 20)',d:'M78 91q2 3 0 6m4-9q4 6 0 12m4-15q6 9 0 18m4-21q8 12 0 24',stroke:'#415676','stroke-width':1.6,'stroke-linecap':'round'});
    }
    return root;
  }
  // Three stable resource URLs. Slots display cirrus, stratus and nimbus in that order.
  const clouds={journal:'./cloud-morning.webp',documents:'./cloud-breeze.webp',planning:'./cloud-dusk.webp'};
  window.konturDrawing=name=>{
    if(name==='notes'||name==='cards')return folio();
    const image=document.createElement('img');
    image.alt='';image.setAttribute('aria-hidden','true');image.className='k-seal kt-illustration';
    image.dataset.cloud=name==='journal'?'cirrus':name==='documents'?'stratus':'nimbus';
    image.src=name==='journal'?clouds.journal:name==='documents'?clouds.documents:clouds.planning;
    return image;
  };
})();
