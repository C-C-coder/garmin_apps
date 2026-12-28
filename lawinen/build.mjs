// Holt Regionen und Lawinenberichte und schreibt kleine Dateien fuer die Uhr.
//   r/<Region>.json          Bericht einer Region
//   t/<lat*5>_<lon*5>.json   welche Region liegt in welcher 0,01-Grad-Zelle
import fs from 'node:fs';
const PREFIX=['AT-02','AT-03','AT-04','AT-05','AT-06','AT-07','AT-08','DE-BY','CH','SI','IT-21','IT-23','IT-25','IT-32-BZ','IT-32-TN','IT-34','IT-36','IT-57'];
const now=new Date(), day=o=>new Date(+now+o*864e5).toLocaleDateString('sv',{timeZone:'Europe/Vienna'});
const stamp=d=>new Date(d).toLocaleString('de-AT',{timeZone:'Europe/Vienna',day:'2-digit',month:'2-digit',hour:'2-digit',minute:'2-digit'});
async function get(url){try{const r=await fetch(url,{signal:AbortSignal.timeout(30000)});if(!r.ok)return null;return await r.json();}catch(e){console.log('Fehler',url,e.message);return null;}}

export function inRing(x,y,ring){let c=false;for(let i=0,j=ring.length-1;i<ring.length;j=i++){const[xi,yi]=ring[i],[xj,yj]=ring[j];if((yi>y)!==(yj>y)&&x<(xj-xi)*(y-yi)/(yj-yi)+xi)c=!c;}return c;}
export function tiles(regions){const cells=new Map();
 for(const{id,geometry:g}of regions){for(const rings of(g.type==='Polygon'?[g.coordinates]:g.coordinates)){
  const xs=rings[0].map(p=>p[0]),ys=rings[0].map(p=>p[1]);
  for(let a=Math.floor(Math.min(...ys)*100);a<=Math.floor(Math.max(...ys)*100);a++)for(let o=Math.floor(Math.min(...xs)*100);o<=Math.floor(Math.max(...xs)*100);o++){
   const x=(o+.5)/100,y=(a+.5)/100;if(inRing(x,y,rings[0])&&!rings.slice(1).some(h=>inRing(x,y,h)))cells.set(a+','+o,id);}}}
 const out={};for(const[k,id]of cells){const[a,o]=k.split(',').map(Number),name=Math.floor(a/20)+'_'+Math.floor(o/20);
  const t=out[name]??={r:[],c:Array(400).fill('0')};let i=t.r.indexOf(id);if(i<0)i=t.r.push(id)-1;t.c[(a-Math.floor(a/20)*20)*20+(o-Math.floor(o/20)*20)]=String.fromCharCode(49+i);}
 for(const t of Object.values(out))t.c=t.c.join('');return out;}

const LEVEL={low:1,moderate:2,considerable:3,high:4,very_high:5};
const NAME={low:'gering',moderate:'mäßig',considerable:'erheblich',high:'groß',very_high:'sehr groß'};
const LETTER={new_snow:'N',wind_slab:'T',persistent_weak_layers:'A',wet_snow:'W',gliding_snow:'G',cornices:'C'};
const LONG={new_snow:'Neuschnee',wind_slab:'Triebschnee',persistent_weak_layers:'Altschnee',wet_snow:'Nassschnee',gliding_snow:'Gleitschnee',cornices:'Wechten',favourable_situation:'Günstige Situation',no_distinct_avalanche_problem:'Kein ausgeprägtes Problem'};
const DIRS=['N','NE','E','SE','S','SW','W','NW'], DE=['N','NO','O','SO','S','SW','W','NW'];
const height=v=>v===undefined?0:v==='treeline'?-1:parseInt(v)||0;
const range=e=>!e?'':[e.lowerBound&&'ab '+(e.lowerBound==='treeline'?'Waldgrenze':e.lowerBound+' m'),e.upperBound&&'bis '+(e.upperBound==='treeline'?'Waldgrenze':e.upperBound+' m')].filter(Boolean).join(' ');
const clean=s=>String(s??'').replace(/<br\s*\/?>|<\/(p|h\d|li|div|tr)>/gi,'\n').replace(/<[^>]+>/g,'').replace(/&nbsp;/g,' ').trim();
export function compact(id,b){const from=b.validTime?.startTime,to=b.validTime?.endTime,T=[];
 const add=(title,...s)=>{const t=[...new Set(s.map(clean).filter(Boolean))].join('\n');if(t)T.push(title.toUpperCase()+'\n'+t);};
 add('Gefahrenstufe',(b.dangerRatings||[]).map(r=>`${LEVEL[r.mainValue]??'-'} ${NAME[r.mainValue]??'keine Einstufung'} ${range(r.elevation)}${r.validTimePeriod==='later'?' (später)':r.validTimePeriod==='earlier'?' (früher)':''}`).join('\n'));
 add('Lawinenprobleme',(b.avalancheProblems||[]).map(p=>`${LONG[p.problemType]??p.problemType}: ${(p.aspects||[]).map(a=>DE[DIRS.indexOf(a)]).join(' ')} ${range(p.elevation)}`).join('\n'));
 add('Kurz gesagt',b.highlights,b.avalancheActivity?.highlights);
 add('Lawinengefahr',b.avalancheActivity?.comment);
 add('Schneedecke',b.snowpackStructure?.highlights,b.snowpackStructure?.comment);
 add('Empfehlung',b.travelAdvisory?.highlights,b.travelAdvisory?.comment);
 add('Wetter',b.weatherForecast?.highlights,b.weatherForecast?.comment,b.weatherReview?.comment);
 add('Tendenz',...[].concat(b.tendency||[]).flatMap(t=>[t.highlights,t.comment]));
 let tx=T.join('\n\n');if(tx.length>12000)tx=tx.slice(0,12000)+'\n… GEKÜRZT, Rest beim Warndienst lesen.';
 return{n:id,ps:b.publicationTime?stamp(b.publicationTime):'unbekannt',from:from?Math.floor(Date.parse(from)/1000):0,to:to?Math.floor(Date.parse(to)/1000):0,ts:to?stamp(to):'unbekannt',
  lv:(b.dangerRatings||[]).filter(r=>LEVEL[r.mainValue]).map(r=>[LEVEL[r.mainValue],height(r.elevation?.lowerBound),height(r.elevation?.upperBound)]),
  pr:(b.avalancheProblems||[]).filter(p=>LETTER[p.problemType]).map(p=>[LETTER[p.problemType],DIRS.map(d=>!p.aspects?.length||p.aspects.includes(d)?'1':'0').join(''),height(p.elevation?.lowerBound),height(p.elevation?.upperBound)]),tx};}
// der jetzt gueltige Bericht, sonst der naechste kommende, sonst der juengste
export function choose(list){const end=b=>Date.parse(b.validTime?.endTime??0),start=b=>Date.parse(b.validTime?.startTime??0);
 return list.find(b=>start(b)<=now&&now<=end(b))??list.filter(b=>start(b)>now).sort((a,b)=>start(a)-start(b))[0]??list.sort((a,b)=>end(b)-end(a))[0];}

async function bulletins(p){if(p==='CH')return(await get('https://aws.slf.ch/api/bulletin/caaml/de/json'))?.bulletins??[];
 const out=[];for(const u of[...[1,0,-1].map(o=>`https://avalanche.report/eaws_bulletins/${day(o)}/${day(o)}-${p}.de.json`),
  `https://avalanche.report/bulletins/latest/${p}_de_CAAMLv6.json`,`https://static.lawinen-warnung.eu/bulletins/latest/${p}_de_CAAMLv6.json`,`https://bollettini.aineva.it/albina_files/latest/${p}_de_CAAMLv6.json`,`https://avalanche.report/bulletins/latest/${p}_en_CAAMLv6.json`]){
  const j=await get(u);if(j?.bulletins)out.push(...j.bulletins);}return out;}
async function main(){const out=process.argv[2];fs.mkdirSync(out+'/r',{recursive:true});fs.mkdirSync(out+'/t',{recursive:true});
 const regions=[],status={stand:stamp(now),regionen:{}};const today=day(0);
 for(const p of PREFIX){const g=await get(`https://regions.avalanches.org/micro-regions/${p}_micro-regions.geojson.json`);
  const mine=(g?.features??[]).filter(f=>!(f.properties.end_date&&f.properties.end_date<today)&&!(f.properties.start_date&&f.properties.start_date>today));
  const list=await bulletins(p);let n=0;
  for(const f of mine){const id=f.properties.id;regions.push({id,geometry:f.geometry});const b=choose(list.filter(b=>b.regions?.some(r=>r.regionID===id)));
   if(b){fs.writeFileSync(`${out}/r/${id}.json`,JSON.stringify(compact(id,b)));n++;}}
  status.regionen[p]=`${n}/${mine.length}`;console.log(p,status.regionen[p]);}
 if(regions.length<100)throw new Error('zu wenige Regionen geladen');
 for(const[k,t]of Object.entries(tiles(regions)))fs.writeFileSync(`${out}/t/${k}.json`,JSON.stringify(t));
 fs.writeFileSync(out+'/status.json',JSON.stringify(status,null,1));}
if(process.argv[2])await main();
