// Hangneigung und Ausrichtung fuer alle Warnregionen, in Kacheln zu 0,02 Grad.
//   g/<lat*50>/<lon*50>.json  {s: 64x64 Zeichen (Sued->Nord, West->Ost), h: 8x8 Hoehen}
//   Zeichen = 48 + Neigungsklasse*8 + Ausrichtung(0=N,1=NO..)
//   Klassen: 0 <25, 1 25-30, 2 30-35, 3 35-40, 4 40-45, 5 >45 Grad
import fs from 'node:fs';
import zlib from 'node:zlib';
export const N=64, SIZE=0.02, Z=12;

export function decodePng(buf){let p=8,w,h,ch;const idat=[];
 while(p<buf.length){const len=buf.readUInt32BE(p),type=buf.toString('ascii',p+4,p+8),d=buf.subarray(p+8,p+8+len);
  if(type==='IHDR'){w=d.readUInt32BE(0);h=d.readUInt32BE(4);if(d[8]!==8||d[12]!==0)throw new Error('PNG-Format');ch=d[9]===2?3:d[9]===6?4:0;if(!ch)throw new Error('PNG-Farbtyp');}
  if(type==='IDAT')idat.push(d);p+=12+len;}
 const raw=zlib.inflateSync(Buffer.concat(idat)),line=w*ch,out=Buffer.alloc(line*h);
 for(let y=0;y<h;y++){const f=raw[y*(line+1)];for(let x=0;x<line;x++){const v=raw[y*(line+1)+1+x],a=x>=ch?out[y*line+x-ch]:0,b=y?out[(y-1)*line+x]:0,c=x>=ch&&y?out[(y-1)*line+x-ch]:0;
   let pr=0;if(f===1)pr=a;else if(f===2)pr=b;else if(f===3)pr=(a+b)>>1;else if(f===4){const q=a+b-c,pa=Math.abs(q-a),pb=Math.abs(q-b),pc=Math.abs(q-c);pr=pa<=pb&&pa<=pc?a:pb<=pc?b:c;}
   out[y*line+x]=(v+pr)&255;}}
 const e=new Float32Array(w*h);for(let i=0;i<w*h;i++)e[i]=out[i*ch]*256+out[i*ch+1]+out[i*ch+2]/256-32768;return e;}

export const world=(lat,lon)=>{const n=256*2**Z,s=Math.sin(lat*Math.PI/180);return[(lon+180)/360*n,(.5-Math.log((1+s)/(1-s))/(4*Math.PI))*n];};

// ele(lat,lon) -> Hoehe
export function cell(a,o,ele){const dLat=SIZE/N,lat0=a*SIZE,lon0=o*SIZE,dy=dLat*111320,dx=dLat*111320*Math.cos((lat0+SIZE/2)*Math.PI/180),M=N+2,g=new Float32Array(M*M);
 for(let r=0;r<M;r++)for(let c=0;c<M;c++)g[r*M+c]=ele(lat0+(r-.5)*dLat,lon0+(c-.5)*dLat);
 let s='';for(let r=1;r<=N;r++)for(let c=1;c<=N;c++){const at=(i,j)=>g[(r+j)*M+c+i];
  const ex=((at(1,1)+2*at(1,0)+at(1,-1))-(at(-1,1)+2*at(-1,0)+at(-1,-1)))/(8*dx), ny=((at(-1,1)+2*at(0,1)+at(1,1))-(at(-1,-1)+2*at(0,-1)+at(1,-1)))/(8*dy);
  const deg=Math.atan(Math.hypot(ex,ny))*180/Math.PI,asp=(Math.atan2(-ex,-ny)*180/Math.PI+360)%360;
  const k=deg<25?0:Math.min(5,Math.floor((deg-20)/5));s+=String.fromCharCode(48+k*8+Math.round(asp/45)%8);}
 const h=[];for(let r=0;r<8;r++)for(let c=0;c<8;c++)h.push(Math.round(g[(r*8+5)*M+c*8+5]));return{s,h};}

function inRing(x,y,ring){let c=false;for(let i=0,j=ring.length-1;i<ring.length;j=i++){const[xi,yi]=ring[i],[xj,yj]=ring[j];if((yi>y)!==(yj>y)&&x<(xj-xi)*(y-yi)/(yj-yi)+xi)c=!c;}return c;}
const PREFIX=['AT-02','AT-03','AT-04','AT-05','AT-06','AT-07','AT-08','DE-BY','CH','SI','IT-21','IT-23','IT-25','IT-32-BZ','IT-32-TN','IT-34','IT-36','IT-57'];
async function get(url){for(let i=0;i<4;i++){try{const r=await fetch(url,{signal:AbortSignal.timeout(30000)});if(r.ok)return Buffer.from(await r.arrayBuffer());}catch(e){}await new Promise(f=>setTimeout(f,1000*(i+1)));}throw new Error('nicht geladen: '+url);}

async function main(){const out=process.argv[2],cells=new Set();
 for(const p of PREFIX){const g=JSON.parse(await get(`https://regions.avalanches.org/micro-regions/${p}_micro-regions.geojson.json`));
  for(const f of g.features){if(f.properties.end_date&&f.properties.end_date<new Date().toISOString().slice(0,10))continue;
   for(const rings of(f.geometry.type==='Polygon'?[f.geometry.coordinates]:f.geometry.coordinates)){const xs=rings[0].map(q=>q[0]),ys=rings[0].map(q=>q[1]);
    for(let a=Math.floor(Math.min(...ys)/SIZE);a<=Math.floor(Math.max(...ys)/SIZE);a++)for(let o=Math.floor(Math.min(...xs)/SIZE);o<=Math.floor(Math.max(...xs)/SIZE);o++)
     if([[.5,.5],[.1,.1],[.9,.1],[.1,.9],[.9,.9]].some(([u,v])=>inRing((o+u)*SIZE,(a+v)*SIZE,rings[0])))cells.add(a+','+o);}}}
 const list=[...cells].map(k=>k.split(',').map(Number)).sort((p,q)=>p[1]-q[1]||p[0]-q[0]);console.log('Kacheln:',list.length);
 const tiles=new Map();
 async function need(x,y){const k=x+'/'+y;let t=tiles.get(k);if(t)tiles.delete(k);else t=get(`https://s3.amazonaws.com/elevation-tiles-prod/terrarium/${Z}/${k}.png`).then(decodePng);tiles.set(k,t);if(tiles.size>300)tiles.delete(tiles.keys().next().value);return[k,await t];}
 let n=0;for(const[a,o]of list){const m=.002,[x0,y1]=world(a*SIZE-m,o*SIZE-m),[x1,y0]=world((a+1)*SIZE+m,(o+1)*SIZE+m),want=[];
  for(let x=Math.floor((x0-1)/256);x<=Math.floor((x1+1)/256);x++)for(let y=Math.floor((y0-1)/256);y<=Math.floor((y1+1)/256);y++)want.push(need(x,y));
  const have=new Map(await Promise.all(want));
  const px=(x,y)=>have.get(Math.floor(x/256)+'/'+Math.floor(y/256))[(y&255)*256+(x&255)];
  const ele=(lat,lon)=>{const[wx,wy]=world(lat,lon),x=wx-.5,y=wy-.5,i=Math.floor(x),j=Math.floor(y),u=x-i,v=y-j;return(px(i,j)*(1-u)+px(i+1,j)*u)*(1-v)+(px(i,j+1)*(1-u)+px(i+1,j+1)*u)*v;};
  fs.mkdirSync(`${out}/g/${a}`,{recursive:true});fs.writeFileSync(`${out}/g/${a}/${o}.json`,JSON.stringify(cell(a,o,ele)));
  if(++n%2000===0)console.log(n,'/',list.length);}
 fs.writeFileSync(out+'/status.json',JSON.stringify({kacheln:n,stand:new Date().toISOString()}));}
if(process.argv[2])await main();
