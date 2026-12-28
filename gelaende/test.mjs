import assert from 'node:assert';
import zlib from 'node:zlib';
import {cell,decodePng,N} from './build.mjs';
// 33-Grad-Hang, faellt nach Norden
const c=cell(2350,635,(lat)=>3000-(lat-47)*111320*Math.tan(33*Math.PI/180));
assert.equal(c.s.length,N*N);assert.equal(c.h.length,64);
const v=c.s.charCodeAt(2000)-48;assert.equal(Math.floor(v/8),2);assert.equal(v%8,0);
// PNG mit den Filtern 0..4
const chunk=(t,d)=>{const b=Buffer.alloc(12+d.length);b.writeUInt32BE(d.length,0);b.write(t,4);d.copy(b,8);return b;};
const hdr=Buffer.alloc(13);hdr.writeUInt32BE(2,0);hdr.writeUInt32BE(5,4);hdr[8]=8;hdr[9]=2;
const rows=Buffer.from([0,128,100,0,128,100,0, 1,128,100,0,0,0,0, 2,0,0,0,0,0,0, 3,64,50,0,0,0,0, 4,0,0,0,0,0,0]);
const e=decodePng(Buffer.concat([Buffer.alloc(8),chunk('IHDR',hdr),chunk('IDAT',zlib.deflateSync(rows))]));
assert.deepEqual([...e],Array(10).fill(100));
console.log('ok');
