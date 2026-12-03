import { z } from 'zod';
import { crops, emptyBag, itemNames, items, people, shippingRule, venues, type Actor, type Bag, type Crop, type Item, type Rule, type State, type Tool, type Visit } from './state';
export const price:Record<Item,number>={bean:3,turnip:2,wood:1,lotus:4,taro:5,fish:6,herb:2};
export const seasonNames=['春','夏','秋','冬'];
export const brush=[7,9,11,21,23,33,35,37];
export const clockLabel=(m:number)=>`${String(Math.floor(m/60)).padStart(2,'0')}:${String(m%60).padStart(2,'0')}`;
export const inventory=(bag:Bag)=>items.filter(i=>bag[i]>0).map(i=>`${itemNames[i]} ${bag[i]}`).join('、')||'空';
export const date=(s:State)=>s.calendar_offset===53 && s.day<=3?['腊月廿八','腊月廿九','除夕'][s.day-1]:`${seasonNames[season(s)]}${(s.day+s.calendar_offset-1)%14+1}日`;
export const season=(s:State)=>Math.floor((s.day+s.calendar_offset-1)/14)%4;
export const raining=(day:number)=>day%4===3;
export const capacity=(s:State)=>6+s.can_level*6;
const tired='有些乏了。吃些东西，或回家早些歇息。';
export function jot(s:State,line:string){s.log.push(`第${s.day}日　${line}`);s.log=s.log.slice(-60);return line;}
export function later(s:State,minutes:number) {
  s.minutes=Math.min(1320,s.minutes+minutes);
  for(const v of s.visits){
    if (!['待答','已约','候你'].includes(v.state)) continue;
    const elapsed=(s.day-v.day)*1440+s.minutes-v.minute;
    if(elapsed>=60){v.state=v.state==='待答'?'过期':'错过';jot(s,`${v.state} · ${visitLabel(v)}`);}
    else if(elapsed>=0 && v.state==='已约'){v.state='候你';jot(s,`${people[v.host]}已到${venues[v.venue]}等你。`);}
  }
}
function spend(s:State,energy:number,minutes:number){s.energy-=energy;later(s,minutes);}
export function siteWork(s:State,site:number,tool:Tool=s.tool,build?:'field'|'chest'|'reclaim') {
  const p=s.plots.find(p=>p.site===site);
  if(build==='reclaim'){
    if(p?.item) return '这一畦还有作物，收获后可以平整。';
    if(p){s.plots=s.plots.filter(x=>x!==p);return '菜畦已平整。';}
    if(s.chests.includes(site) || (site===-1 && s.legacy_box)){
      s.chests=s.chests.filter(x=>x!==site);if(site===-1)s.legacy_box=false;s.bag.wood+=2;return '已收回箱板。';
    }
    return '这里已经是草地。';
  }
  if(site<0 || site>=52 || s.chests.includes(site)) return '这里已有出货箱。';
  if(!p){
    if(!build && tool!=='hoe') return '要用短锄开畦。';
    if(brush.includes(site) && !s.cleared.includes(site)){
      if(tool!=='hoe'||build==='chest') return '这里有枯枝，先用短锄清理。';
      if(s.energy<2) return tired;
      spend(s,2,10);s.cleared.push(site);s.bag.wood++;return '理净枯枝，收得一份木料。';
    }
    const chest=build==='chest',cost=chest?30:20;
    if(s.energy<3) return tired;
    if(s.minutes+cost>1199) return '天色晚了，明早再来动工吧。';
    if(chest && s.bag.wood<2) return '要两份木料来搭出货箱。';
    spend(s,3,cost);
    if(chest){s.bag.wood-=2;s.chests.push(site);return jot(s,'田头出货箱已搭好。');}
    s.plots.push({site,item:'',age:0,wet:raining(s.day)});return jot(s,'新菜畦已开好，可以播种了。');
  }
  if(build) return '请在院内挑一块空草地。';
  if(tool==='seed'){
    if(p.item) return '这里已经种着作物了。';
    if(!crops[s.crop].seasons.includes(season(s))) return '这袋种子不适合本季播种。';
    if(!s.seeds[s.crop]) return '种袋空了，去阿禾的小铺补些种子。';
    if(s.energy<1) return tired;
    s.seeds[s.crop]--;p.item=s.crop;p.age=0;p.wet ||= raining(s.day);spend(s,1,8);return '种下了'+itemNames[s.crop]+'。';
  }
  if(tool==='can'){
    if(p.wet||raining(s.day)) return '土已经湿润了。';
    if(!s.water) return '水壶空了，去井边汲水。';
    if(s.energy<1) return tired;
    s.water--;p.wet=true;spend(s,1,5);return '浇透了，土色深了一层。';
  }
  if(tool==='hand' && p.item && p.age>=crops[p.item].growth){
    const name=itemNames[p.item];s.bag[p.item]+=3;p.item='';p.age=0;p.wet=false;later(s,9);return '收下 3 份'+name+'。';
  }
  return p.item?'还在生长，干土需要浇水。':'选种袋播种，或先用水壶润土。';
}
export function gather(s:State,id:string){
  if(s.energy<2) return tired;
  if(id==='wood'){
    if(s.wood_day===s.day) return '今日的木料都收好了。';
    s.wood_day=s.day;s.bag.wood+=2;spend(s,2,15);return '拾得 2 份木料。';
  }
  if(s.foraged.includes(id)) return '这丛已经采过，明天再来。';
  s.foraged.push(id);s.bag.herb+=2;spend(s,2,8);return '采了两把马兰头。';
}
export function buySeed(s:State,crop:Crop){
  if(s.minutes>=1080) return '菜铺已经收摊。';
  if(!crops[crop].seasons.includes(season(s))) return '小铺本季没有这包种子。';
  if(s.coins<2) return '买一包种子需要 2 文。';
  const count=(s.friendship.shop??0)>=4?4:3;s.coins-=2;s.seeds[crop]+=count;return `买下${itemNames[crop]}种子 ${count} 粒。`;
}
export function deposit(s:State){
  let count=0;
  for(const i of items){count+=s.bag[i];s.box[i]+=s.bag[i];s.bag[i]=0;}
  return count?`放入 ${count} 份货物，今晚装船。`:'背篓空着。';
}
export function cook(s:State){
  if(s.energy===40) return '精神饱满，鱼汤留到劳作后再煮。';
  const recipe=['fish','herb'] as const;
  if(recipe.some(i=>s.bag[i]+s.pantry[i]<1)) return '一碗马兰鲫鱼汤，需要一尾河鲫和一把马兰头。';
  for(const i of recipe)(s.pantry[i]?s.pantry:s.bag)[i]--;
  later(s,15);s.energy=Math.min(40,s.energy+22);return jot(s,'喝过马兰鲫鱼汤，恢复了体力。');
}
export function gift(s:State,actor:Actor,item:Item){
  if(!s.bag[item]) return '背篓里没有这份礼。';
  if(s.gifts[actor]===s.day) return '今天已经送过礼了。';
  s.bag[item]--;s.gifts[actor]=s.day;
  const favorite={shop:'bean',fisher:'herb',carpenter:'wood',daughter:'lotus'}[actor]===item;
  s.friendship[actor]=(s.friendship[actor]??0)+(favorite?2:1);
  return jot(s,people[actor]+'收下了'+itemNames[item]+(favorite?'，看得出很喜欢。':'。'));
}
export function marketOrder(s:State){
  const orders=[
    {person:'shop',item:(['bean','lotus','taro','turnip'] as Item[])[season(s)],quantity:3},
    {person:'fisher',item:'herb',quantity:2},{person:'carpenter',item:'fish',quantity:1}
  ] as const;
  const order=orders[(s.day-1)%3];return {...order,pay:order.quantity*(price[order.item]+1)+2};
}
export function deliver(s:State){
  const o=marketOrder(s);
  if(s.delivery_day===s.day || s.bag[o.item]<o.quantity) return '今日托单已结清，或货还没凑齐。';
  s.bag[o.item]-=o.quantity;s.coins+=o.pay;s.delivery_day=s.day;s.friendship[o.person]=(s.friendship[o.person]??0)+1;
  return jot(s,`替${people[o.person]}送齐${itemNames[o.item]}，收到 ${o.pay} 文。`);
}
export const ruleLabel=(r:Rule)=>`${r.selector==='vegetable'?'每种蔬菜':itemNames[r.selector]} · ${{keep:`家留 ${r.count} 份`,sell:'全部卖出',workshop:`送工坊最多 ${r.count} 份`,remove:'撤回条款'}[r.action]}`;
export function validateRule(s:State,raw:unknown):Rule {
  const r=shippingRule.parse(raw);
  if(['keep','workshop'].includes(r.action)&&r.count<1) throw new Error('每次数量须为 1 至 999 份。');
  if(r.action==='workshop'&&(r.selector!=='wood'||!s.boat_agreed||s.boat===8)) throw new Error('工坊只收约定用于修船的木料。');
  if(r.action==='remove'&&!s.rules[r.selector]) throw new Error('还没有这项单独约定。');
  return r;
}
export function dispatch(s:State){
  const b={coins:0,kept:emptyBag(),sent:emptyBag(),sold:emptyBag()};
  for(const i of items){
    const r=s.rules[i]??(i in crops?s.rules.vegetable:undefined), qty=s.box[i];
    b.kept[i]=r?.action==='keep'?Math.min(qty,r.count):0;
    b.sent[i]=i==='wood'&&r?.action==='workshop'&&s.boat_agreed?Math.min(qty,r.count,8-s.boat):0;
    b.sold[i]=qty-b.kept[i]-b.sent[i];b.coins+=b.sold[i]*price[i];
  }
  return b;
}
export const earlyMarket=(s:State)=>s.ferry&&s.day%2===0&&s.minutes<720;
export function night(s:State){
  const b=dispatch(s),wet=raining(s.day);
  s.last_shipment={...b,day:s.day};s.coins+=b.coins;
  for(const i of items){s.pantry[i]+=b.kept[i];s.box[i]=0;if(i in crops)s.sold_veg+=b.sold[i];}
  const previous=s.boat;s.boat=Math.min(8,s.boat+b.sent.wood+(wet?0:1));
  if(s.boat===8&&s.rules.wood?.action==='workshop') delete s.rules.wood;
  jot(s,`出货 ${b.coins} 文，留存${inventory(b.kept)}，送工坊${inventory(b.sent)}。`);
  s.day++;s.minutes=420;s.energy=40;s.foraged=[];s.zone='farm';s.location=[235,220];later(s,0);
  for(const p of s.plots){if(p.item&&(p.wet||wet))p.age=Math.min(crops[p.item].growth,p.age+1);p.wet=Boolean(p.item)&&raining(s.day);}
  if(previous<8&&s.boat===8)jot(s,'河岸的旧渡船修好了。');
  if(s.boat===8&&s.day%2===0){s.ferry=true;jot(s,'周叔系上铜铃，今晨开渡。');}
  return b;
}
export const pendingVisit=(s:State,id:Actor)=>s.visits.find(v=>v.host===id&&['待答','已约','候你'].includes(v.state));
export const companions=(v:Visit)=>v.companions??(v.family&&v.host==='fisher'?['daughter'] as const:[]);
export const meetingFor=(s:State,id:Actor)=>s.visits.find(v=>v.state==='候你'&&(v.host===id||companions(v).includes(id)));
export const visitLabel=(v:Visit)=>`第 ${v.day} 日 ${clockLabel(v.minute)} · ${venues[v.venue]} · ${v.title} · ${[v.host,...companions(v)].map(id=>people[id]).join('、')}`;
const invite=z.object({after_days:z.number().int().min(0).max(14),hour:z.number().int().min(7).max(20),minute:z.number().int().min(0).max(59),title:z.string().trim().min(1).max(45),kind:z.enum(['meal','visit']),venue:z.enum(['dock','square','shed']),companions:z.array(z.literal('daughter')).max(1).default([])});
export function propose(s:State,host:Actor,value:unknown){
  if(pendingVisit(s,host)) throw new Error('手记里已有这位居民的邀约。');
  const r=invite.parse(value),v:Visit={host,title:r.title,kind:r.kind,venue:r.venue,day:s.day+r.after_days,minute:r.hour*60+r.minute,companions:r.companions,state:'待答'};
  if((host!=='fisher'&&r.companions.length)||v.minute>1200||(!r.after_days&&v.minute+60<=s.minutes)) throw new Error('这个时辰或同行者需要重新商量。');
  if(s.visits.some(x=>x.host===host&&x.day===v.day&&x.minute===v.minute&&x.venue===v.venue)) throw new Error('手记里已经记过这次见面。');
  s.visits.push(v);
}
export function answerVisit(s:State,v:Visit,accept:boolean){
  if(v.state!=='待答') return '这份邀约已有答复。';
  if(accept&&s.visits.some(x=>['已约','候你'].includes(x.state)&&x.day===v.day&&Math.abs(x.minute-v.minute)<60)) return '这个时辰已有约。';
  v.state=accept?'已约':'婉拒';jot(s,v.state+' · '+visitLabel(v));later(s,0);return '';
}
export function attend(s:State,v:Visit){
  if(v.state!=='候你'||s.zone!=='market')return '赴约时间或地点不对。';
  v.state='赴约';for(const id of [v.host,...companions(v)])s.friendship[id]=(s.friendship[id]??0)+1;
  if(v.kind==='meal')s.energy=Math.min(40,s.energy+8);later(s,20);return jot(s,'赴约 · '+visitLabel(v));
}
