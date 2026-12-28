import assert from 'node:assert';
import {tiles,compact,choose} from './build.mjs';
const t=tiles([{id:'X',geometry:{type:'Polygon',coordinates:[[[13,47],[13.3,47],[13.3,47.3],[13,47.3],[13,47]]]}}]);
const k=Math.floor(4710/20)+'_'+Math.floor(1310/20);
assert.equal(t[k].r[0],'X');assert.equal(t[k].c.length,400);assert.equal(t[k].c[(4710%20)*20+1310%20],'1');
const c=compact('X',{dangerRatings:[{mainValue:'considerable',elevation:{lowerBound:'treeline'}}],avalancheProblems:[{problemType:'wind_slab',aspects:['N','S']}],avalancheActivity:{highlights:'Vorsicht<br/>Triebschnee'}});
assert.deepEqual(c.lv,[[3,-1,0]]);assert.equal(c.pr[0][1],'10001000');assert(c.tx.includes('Vorsicht\nTriebschnee'));
assert.equal(choose([{validTime:{startTime:'2000-01-01',endTime:'2001-01-01'},x:1},{validTime:{startTime:'2000-01-01',endTime:'2999-01-01'},x:2}]).x,2);
console.log('ok');
