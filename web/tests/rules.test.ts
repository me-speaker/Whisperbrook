import test from 'node:test';
import assert from 'node:assert/strict';
import { newGame, readSave, restore, save } from '../state';
import { answerVisit, attend, deposit, dispatch, later, night, propose, season, siteWork, validateRule } from '../game';
import { activeErrand, advanceErrand, assign, contextFor, defaultPlan, errandOffer, inspect, knows, record, showTo, story, testimony } from '../story';
import { clearLine, mapWalkable, route } from '../map';

test('序章在冬末开场，搬开竹筐后两条调查路线均可追溯',()=>{
  const s=newGame();
  assert.equal(season(s),3);
  assert.equal(inspect(s,'player','round_table','storage',[508,308]).status,'unreachable');
  assert.equal(inspect(s,'player','bamboo_basket','storage',[353,291]).status,'cleared');
  assert.equal(inspect(s,'player','round_table','storage',[508,308]).status,'found');
  assert.ok(knows(s,'player','note'));
  assert.equal(errandOffer(s,'fisher'),undefined);
  assert.equal(showTo(s,'fisher','note'),true);
  assert.ok(errandOffer(s,'fisher'));
  const direct=structuredClone(s);
  assert.equal(inspect(direct,'player','ferry_ledger','market',[840,358]).status,'found');
  assert.equal(contextFor(direct,'mother').evidence.crossing,undefined);
  showTo(direct,'mother','crossing');
  assert.equal(testimony(direct).some(r=>r.clue==='crossing'),true);
  assign(s,'fisher',defaultPlan());
  s.zone='market';s.minutes=735;
  advanceErrand(s,[840,358]);advanceErrand(s,[840,358]);advanceErrand(s,[840,358]);
  assert.equal(activeErrand(s)?.status,'waiting');
  assert.equal(activeErrand(s)?.minute,900);
  const restored=readSave(JSON.stringify(s));
  restored.minutes=900;
  for(let i=0;i<4;i++)advanceErrand(restored,[840,358]);
  assert.equal(restored.chapter.knowledge.player.crossing.from,'fisher');
  assert.equal(activeErrand(restored),undefined);
});

test('开畦、种植、出货规则、修船和晚船结算',()=>{
  const s=newGame();
  assert.match(siteWork(s,0,'hoe'),/开好/);
  assert.match(siteWork(s,0,'seed'),/种下/);
  for(let i=0;i<2;i++){siteWork(s,0,'can');night(s);}
  assert.match(siteWork(s,0,'hand'),/收下/);
  s.boat_agreed=true;s.bag.wood=5;
  s.rules.wood=validateRule(s,{selector:'wood',action:'workshop',count:2});
  s.rules.vegetable=validateRule(s,{selector:'vegetable',action:'keep',count:1});
  deposit(s);
  assert.equal(dispatch(s).sent.wood,2);
  assert.equal(dispatch(s).kept.turnip,1);
  const before=s.coins,bill=night(s);
  assert.equal(s.coins-before,bill.coins);
  assert.equal(s.pantry.turnip,1);
  assert.equal(season(s),0);
});

test('只登记可执行邀约，赴约奖励只结算一次',()=>{
  const s=newGame();
  const invite={title:'吃一碗面',venue:'dock',kind:'meal',after_days:0,hour:7,minute:15,companions:['daughter']};
  assert.throws(()=>propose(s,'shop',invite));
  propose(s,'fisher',invite);
  const v=s.visits[0];
  assert.equal(answerVisit(s,v,true),'');
  later(s,15);s.zone='market';
  assert.equal(v.state,'候你');
  attend(s,v);attend(s,v);
  assert.equal(s.friendship.daughter,1);
  assert.equal(v.state,'赴约');
});

test('导入 v1 田格存档、导出后线索仍有效并可回退损坏主档',()=>{
  const legacy={...newGame(),version:1,plots:Array.from({length:6},()=>({item:'',age:0,wet:false}))};
  const migrated=readSave(JSON.stringify(legacy));
  assert.equal(migrated.plots[0].site,2);
  assert.equal(migrated.legacy_box,true);
  const data=new Map<string,string>();
  const storage={getItem:(k:string)=>data.get(k)??null,setItem:(k:string,v:string)=>{data.set(k,v);}};
  record(migrated,'player','note',story.sources.round_table.name);
  save(storage,migrated);migrated.coins+=10;save(storage,migrated);
  data.set('whisperbrook.farm.v3','{');
  assert.match(restore(storage).notice,/备份/);
  assert.ok(knows(restore(storage).state,'player','note'));
});

test('场景寻路绕开井并保持移动点可通行',()=>{
  const s=newGame();s.zone='farm';
  const walk=mapWalkable(s), from:[number,number]=[479,217],to:[number,number]=[548,207];
  assert.equal(clearLine(from,to,walk),false);
  const path=route(from,to,walk);
  assert.ok(path.length>1);
  assert.ok(path.every((p,i)=>clearLine(i?path[i-1]:from,p,walk)));
});
