import Phaser from 'phaser';
import './style.css';
import { answerVisit, attend, buySeed, capacity, clockLabel, cook, date, deliver, deposit, dispatch, earlyMarket, gather, gift, inventory, jot, later, marketOrder, meetingFor, night, pendingVisit, propose, raining, ruleLabel, season, siteWork, validateRule, visitLabel } from './game';
import { activeJob, defaultJobs, npcJobs, playerJobs, todaysPlan, transitions, zoneNames } from './map';
import { activeErrand, advanceErrand, assign, currentErrand, defaultPlan, distance, errandOffer, errandStatus, inspect, knows, memories, showTo, story, testimony, validatePlan } from './story';
import { actors, crops, itemNames, items, jobsSchema, people, readSave, restore, save, venues, type Actor, type Crop, type Job, type Rule, type State, type Tool } from './state';
import { bool, characterCards, lineContract, modelProfiles, Models, num, residentPrompt, roles, shape, str, type Role } from './ai';
import { TownScene } from './scene';

const byId=<T extends HTMLElement>(id:string)=>document.getElementById(id) as T;
const sheet=byId<HTMLDialogElement>('sheet'), title=byId('sheet-title'), body=byId('sheet-content'), world=byId('world');
const loaded=restore(localStorage);
let state:State=loaded.state;
const models=new Models(), ambient=new Models();
const toolNames:Record<Tool,string>={hand:'空手',hoe:'短锄',seed:'种袋',can:'水壶',rod:'竹竿'};
const roleNames:Record<Role,string>={default:'全镇默认',clerk:'账房先生',shop:'阿禾',carpenter:'陆木匠',fisher:'周叔',daughter:'阿菱'};
let page=0,toastTimer=0,lastTick=0,saveTimer=0,dayRequested=0;
let buildMode:'field'|'chest'|'reclaim'|undefined;
let job:{entry:Job;continuous:boolean;target:string}|undefined;
let fishing:{bite:number;end:number}|undefined;
let talking=false,spokenDay=0,lastBanter=0;
let speech:{actor:Actor;line:string;until:number}|undefined;
const heard=new Set<string>();
const pairs:[Actor,Actor,string,string][]=[
  ['fisher','daughter','别踩湿石头，站近些看。','爹，你看那只水鸟！'],
  ['carpenter','fisher','这根缆绳该换头了。','我待会儿仔细看看。'],
  ['shop','daughter','阿菱，别跑得这么急。','我刚看见水里闪了一下。'],
];
function note(text:string){
  const el=byId('toast');el.textContent=text;clearTimeout(toastTimer);toastTimer=window.setTimeout(()=>{el.textContent='';},5200);
}
function persist(){
  try{save(localStorage,state);}catch{note('这次没能保存，请从设置导出存档。');}
  updateHud();
}
function el<K extends keyof HTMLElementTagNameMap>(tag:K,text=''){const n=document.createElement(tag);n.textContent=text;return n;}
function paragraph(text:string){const p=el('p',text);body.append(p);return p;}
function heading(text:string){body.append(el('h2',text));}
function action(text:string,fn:()=>void,primary=false){
  const b=el('button',text);b.type='button';if(primary)b.className='primary';b.addEventListener('click',fn);body.append(b);return b;
}
function open(name:string){
  if(job)stopJob('');
  scene.cancel();fishing=undefined;speech=undefined;page++;body.replaceChildren();title.textContent=name;
  if(!sheet.open)sheet.showModal();
  sheet.scrollTop=0;
}
function close(){if(sheet.open)sheet.close();world.focus();}
function sayError(e:unknown){return e instanceof Error&&e.name!=='ZodError'&&e.name!=='SyntaxError'?e.message:'回信里的格式或内容还没法落实，请再试一次。';}
function form(label:string,submit:string,fn:(text:string)=>Promise<void>){
  const f=el('form'),l=el('label',label),input=el('textarea'),b=el('button',submit);
  input.required=true;input.maxLength=800;input.rows=2;l.append(input);f.append(l,b);body.append(f);
  f.addEventListener('submit',async e=>{
    e.preventDefault();const text=input.value.trim();if(!text)return;
    const current=page;b.disabled=true;const old=b.textContent;b.textContent='等回信……';
    try{await fn(text);}catch(e){if(page===current&&sheet.open)paragraph(sayError(e));}
    finally{b.disabled=false;b.textContent=old;}
  });
}
sheet.addEventListener('close',()=>{page++;world.focus();});
function updateHud(){
  byId('location').textContent=`${zoneNames[state.zone]} · ${date(state)} · ${clockLabel(state.minutes)} · ${raining(state.day)?'细雨':'晴'}`;
  byId('coins').textContent=state.coins+' 文';byId('energy').textContent='体力 '+state.energy+'/40';
  byId<HTMLMeterElement>('energy-meter').value=state.energy;byId('build').hidden=state.zone!=='farm';
  for(const button of document.querySelectorAll<HTMLButtonElement>('[data-tool]')){
    button.setAttribute('aria-pressed',String(button.dataset.tool===state.tool));
    if(button.dataset.tool==='seed')button.textContent=itemNames[state.crop];
    if(button.dataset.tool==='can')button.textContent='水壶 '+state.water+'/'+capacity(state);
  }
}
function useTool(tool:Tool){stopJob('');state.tool=tool;buildMode=undefined;world.focus();persist();}
for(const tool of Object.keys(toolNames) as Tool[]){
  const b=el('button',toolNames[tool]);b.type='button';b.dataset.tool=tool;byId('tools').append(b);
  b.addEventListener('click',()=>useTool(tool));
}
window.addEventListener('keydown',e=>{
  if(sheet.open||e.repeat||e.altKey||e.ctrlKey||e.metaKey)return;
  if(e.key==='Escape'){buildMode=undefined;stopJob('日程已暂停。');return;}
  const tool=(Object.keys(toolNames) as Tool[])[Number(e.key)-1];if(tool)useTool(tool);
});
window.addEventListener('pagehide',()=>{try{save(localStorage,state);}catch{/* Manual export remains available. */}});
function travel(zone:State['zone'],at:[number,number]){
  state.zone=zone;state.location=at;buildMode=undefined;scene.syncZone();persist();
}
function storeResult(text:string){note(text);persist();}
function doNight(){const bill=night(state);travel('farm',[235,220]);close();note(`早安。昨晚出货 ${bill.coins} 文。`);}
function interact(id:string){
  if(sheet.open)return;
  if(job&&job.target===id){jobArrival(id);return;}
  const transition=transitions[state.zone+':'+id];
  if(transition){
    travel(...transition);
    if(id==='storage_door'&&!knows(state,'player','note')){open('祖宅杂物间');paragraph(story.intro);action('从旧竹筐开始',close,true);}
    return;
  }
  if(id.startsWith('story_')){
    const result=inspect(state,'player',id.slice(6),state.zone,scene.playerPosition());
    if(result.status==='found'){
      const clue=story.clues[result.clue];persist();open(clue.title);paragraph(clue.text);paragraph(clue.source);action('翻开家事手记',family);
    }else storeResult(result.message);
    return;
  }
  if(id.startsWith('tile:')){storeResult(siteWork(state,Number(id.slice(5)),state.tool,buildMode));return;}
  if(id.startsWith('chest:')){
    if(buildMode==='reclaim')storeResult(siteWork(state,Number(id.slice(6)),state.tool,'reclaim'));
    else shippingBox();
    return;
  }
  if(actors.includes(id as Actor)){resident(id as Actor);return;}
  switch(id){
    case 'mother_phone':witness('mother');break;
    case 'well':state.water=capacity(state);storeResult('井水装满一壶。');break;
    case 'wood':case 'greens_a':case 'greens_b':storeResult(gather(state,id));break;
    case 'bed':
      open('歇息');paragraph('睡到次日清晨，今晚的货物随晚船结算。');action('收工，睡到明早',doNight,true);break;
    case 'pantry':
      open('灶边竹篮');paragraph('家里留了 '+inventory(state.pantry));
      action('把食材装进背篓',()=>{for(const i of items){state.bag[i]+=state.pantry[i];state.pantry[i]=0;}close();storeResult('食材装进了背篓。');});break;
    case 'stove':
      open('青砖灶台');paragraph('马兰鲫鱼汤　河鲫 ×1　马兰头 ×1');
      action('起火煮汤',()=>{close();storeResult(cook(state));},true);break;
    case 'dock':
      open('柳下渡口');paragraph(`船板已补 ${state.boat} / 8。逢双日清晨开渡。`);
      if(earlyMarket(state))action('搭早渡到芦湾钓台',()=>{close();later(state,1);travel('marsh',[680,347]);},true);
      break;
    case 'board':{
      const o=marketOrder(state);open('街坊托单');
      paragraph(`${people[o.person]}想收 ${itemNames[o.item]} × ${o.quantity}，酬谢 ${o.pay} 文。`);
      action('从背篓交货',()=>{close();storeResult(deliver(state));},true);break;
    }
    case 'bank':case 'angler':
      if(state.tool!=='rod'){note('换上竹竿（5）再抛竿。');break;}
      if(state.energy<3){note('体力不足。');break;}
      state.energy-=3;later(state,12);
      fishing={bite:performance.now()+1600+Math.random()*1400,end:0};fishing.end=fishing.bite+2100;
      note('浮子已落水，等它沉下去。');persist();break;
    case 'reel':
      if(!fishing)break;
      if(performance.now()>=fishing.bite&&performance.now()<fishing.end){state.bag.fish++;storeResult('竹篓里多了一尾河鲫。');}
      else note('收回了空钩。');
      fishing=undefined;break;
  }
}
function places(){
  open('附近去处');
  for(const spot of scene.menuSpots().filter(s=>!s.id.startsWith('tile:'))){
    action(spot.label,()=>{close();scene.goTo(spot.id);});
  }
}
function bag(){
  open('竹编行囊');paragraph('背篓　'+inventory(state.bag));
  heading('种子');
  for(const crop of Object.keys(crops) as Crop[]){
    action(`${itemNames[crop]}种子 × ${state.seeds[crop]}${crop===state.crop?' · 当前':''}`,()=>{state.crop=crop;state.tool='seed';persist();bag();});
  }
  for(const i of items.filter(i=>i!=='fish'&&i!=='wood'&&state.bag[i]>0)){
    action('吃一份'+itemNames[i],()=>{if(state.energy===40){paragraph('精神正好。');return;}state.bag[i]--;state.energy=Math.min(40,state.energy+5);persist();bag();});
  }
  action('生活手记',history);
}
function history(){
  open('生活手记');action('家事手记',family);action('今日日程',daily);
  for(const line of [...state.log].reverse().slice(0,25))paragraph(line);
}
function construction(){
  open('院里营造');
  for(const [id,label] of [['field','菜畦　20 分钟'],['chest','田头出货箱　木料 2 份'],['reclaim','平整空畦 / 拆收出货箱']] as const)
    action(label,()=>{close();buildMode=id;note('点院里的地格选址，Esc 结束。');});
}
function shippingBox(){
  open('出货箱');paragraph('箱中　'+inventory(state.box));paragraph('背篓　'+inventory(state.bag));
  action('将背篓货物装箱',()=>{const message=deposit(state);persist();shippingBox();paragraph(message);},true);
  action('翻开托运簿',book);
}
function bill(){
  const b=dispatch(state);open('今晚的出货单');
  paragraph('卖出　'+inventory(b.sold));paragraph('留在灶边　'+inventory(b.kept));paragraph('送工坊　'+inventory(b.sent));paragraph('预计入账　'+b.coins+' 文');
  action('回托运簿',book);
}
function applyRule(r:Rule){
  if(r.action==='remove')delete state.rules[r.selector];else state.rules[r.selector]=r;
  jot(state,'托运簿改记：'+ruleLabel(r));persist();
}
function confirmRule(input:unknown){
  const r=validateRule(state,input);
  open('核对约定');paragraph(ruleLabel(r));action('记入托运簿',()=>{applyRule(r);open('托运约定已登记');paragraph(ruleLabel(r));action('回托运簿',book);},true);
}
function select<T extends string>(options:Record<T,string>,initial?:T){
  const s=el('select');
  for(const key of Object.keys(options) as T[]){const o=el('option',options[key]);o.value=key;s.append(o);}
  if(initial)s.value=initial;
  return s;
}
function field(label:string,input:HTMLElement){const l=el('label',label);l.append(input);body.append(l);}
function manualRule(){
  open('填写托运单');
  const i=select({vegetable:'每种蔬菜',...itemNames}),mode=select({keep:'留在家里',sell:'全部卖出',workshop:'送往工坊',remove:'撤回条款'}),count=el('input');
  count.type='number';count.min='1';count.max='999';count.value='2';
  field('对象',i);field('办法',mode);field('每次数量',count);
  action('核对这项约定',()=>{try{confirmRule({selector:i.value,action:mode.value,count:Number(count.value)});}catch(e){paragraph(sayError(e));}},true);
}
function book(){
  open('渡口托运簿');paragraph('晚船按登记的规则装货。具体物品的约定优先于整类。');
  for(const rule of Object.values(state.rules))action(ruleLabel(rule)+'　×',()=>confirmRule({selector:rule.selector,action:'remove'}));
  form('给账房留一句话','请账房先生拟约',async goal=>{
    const current=page;
    const out=await models.ask('clerk','你是账房先生。拟订一条晚船规则。selector 取物品 ID 或 vegetable；action 为 keep/sell/workshop/remove，count 为正整数。信息缺失返回 question。',{goal,items:itemNames,rules:state.rules,workshop:state.boat_agreed,boat:state.boat},{selector:str,action:str,count:num,question:str});
    if(current!==page)return;
    if(typeof out.question==='string')paragraph(out.question);else confirmRule(out);
  });
  action('按项目填托运单',manualRule);action('查看今晚试算',bill);
}
function family(){
  open(story.title);
  if(!knows(state,'player','note'))paragraph('爸妈托你年前把杂物间腾出来。从祖宅正屋后墙的小门进去。');
  else{
    paragraph(knows(state,'mother','crossing')?'这一章已收录。外公那天到了渡口，却没有走进家门。':'那天外公有没有过河？可以给妈妈打电话、问周叔，或去柳下渡口东侧翻旧船簿。');
    for(const [id,entry] of Object.entries(state.chapter.knowledge.player??{})){
      const clue=story.clues[id];if(!clue)continue;
      heading(clue.title);paragraph(clue.source+' · '+(entry.from==='fisher'?'周叔代查':'实物查阅'));paragraph(clue.text);
    }
    for(const t of testimony(state)){heading(story.people[t.actor]+'的回忆');paragraph(t.line);}
  }
  const errand=currentErrand(state);if(errand)paragraph(errandStatus(errand));
}
function evidenceButtons(id:'mother'|'fisher'){
  for(const [key,clue] of Object.entries(story.clues))if(knows(state,'player',key)){
    action(clue.show_label.replace('{person}',people[id]),()=>{showTo(state,id,key);persist();witness(id);},key==='crossing');
  }
}
function witness(id:'mother'|'fisher'){
  open(id==='mother'?'给妈妈打电话':'周叔 · 说起那年');
  for(const memory of memories(state,id))paragraph(memory);
  evidenceButtons(id);
  if(id==='fisher'&&errandOffer(state,id))action('请周叔有空时帮查船簿',()=>previewErrand(id,defaultPlan()));
  conversation(id);
  action('翻开家事手记',family);
}
function previewErrand(id:Actor,value:unknown,quote?:string,agreedDay?:number,turn?:State['talk'][string][number]){
  const plan=validatePlan(value);
  open('托付 · 核对安排');
  if(quote)paragraph('「'+quote+'」');
  paragraph('去渡口 → 查阅旧船簿 → 捎回记录。'+(plan.on_unavailable==='wait'?'船簿被借走时等归还再查。':'船簿被借走时先停下来。'));
  action('确认这份托付',()=>{
    try{assign(state,id,plan,quote,agreedDay);if(turn)turn.registered_errand=true;persist();family();}
    catch(e){paragraph(sayError(e));}
  },true);
}
function resident(id:Actor){
  open(people[id]);paragraph('往来情分　'+(state.friendship[id]??0));
  if(id==='shop'){
    paragraph(`红布菜铺 · 收到镇上鲜菜 ${state.sold_veg} 份。`);
    if(state.minutes<1080)for(const crop of Object.keys(crops) as Crop[])if(crops[crop].seasons.includes(season(state)))action('买'+itemNames[crop]+'种 · 2 文',()=>{paragraph(buySeed(state,crop));persist();});
    if(earlyMarket(state))action('早渡鱼市 · 卖河鲫',()=>{
      if(!state.bag.fish){paragraph('背篓里没有鲜鱼。');return;}
      const sale=state.bag.fish*8;state.coins+=sale;state.bag.fish=0;persist();resident(id);paragraph('现付 '+sale+' 文。');
    });
  }
  if(id==='carpenter'){
    paragraph(`河岸修船 · 船板 ${state.boat} / 8`);
    if(!state.boat_agreed&&state.boat<8)action('商量把拾来的木料送工坊',()=>{state.boat_agreed=true;jot(state,'陆木匠同意收修船的木料。');persist();open('工坊收料已说定');paragraph('船修好便停。每次送几份，可以在托运簿登记。');});
    if(!state.can_level)action('给水壶换大水胆 · 18 文、木料 2',()=>{
      if(state.coins<18||state.bag.wood<2){paragraph('钱或木料还没凑齐。');return;}
      state.coins-=18;state.bag.wood-=2;state.can_level=1;persist();resident(id);
    });
  }
  if(id==='fisher'){
    evidenceButtons(id);
    if(errandOffer(state,id))action('请周叔有空时帮查船簿',()=>previewErrand(id,defaultPlan()));
  }
  const visit=meetingFor(state,id)??pendingVisit(state,id);
  if(visit){
    heading(visit.state+' · '+visit.title);paragraph(visitLabel(visit));
    if(visit.state==='待答'){
      for(const yes of [true,false])action(yes?'应下这场约':'这次婉拒',()=>{const msg=answerVisit(state,visit,yes);persist();if(msg)paragraph(msg);else if(yes){open('邀约已确认');paragraph(visitLabel(visit));}else resident(id);},yes);
    }
    if(visit.state==='候你'&&scene.positionOf(id)) action(visit.kind==='meal'?'坐下一起吃':'上前赴约',()=>{const msg=attend(state,visit);persist();open(visit.title);paragraph(msg);},true);
  }
  if(state.gifts[id]!==state.day&&items.some(i=>state.bag[i]>0))action('从背篓里送份心意',()=>{
    open('送给'+people[id]);for(const i of items.filter(i=>state.bag[i]>0))action(itemNames[i],()=>{const msg=gift(state,id,i);persist();resident(id);paragraph(msg);});
  });
  const t=state.talk[id]?.at(-1);
  if(t&&!t.registered_visit&&!t.registered_errand){
    if(t.draft_day===state.day&&t.errand_plan&&t.errand_target===story.errand.target&&t.agreement_quote&&errandOffer(state,id))
      action('确认这份托付',()=>previewErrand(id,t.errand_plan,t.agreement_quote,t.day,t),true);
    else action('核对这段对话里的约定',()=>void review(id).catch(e=>paragraph(sayError(e))));
  }
  conversation(id);
}
function conversation(id:Actor|'mother'){
  for(const t of (state.talk[id]??[]).slice(-2))paragraph('你：'+t.player+'\n'+people[id]+'：'+t.reply);
  form('和'+people[id]+'聊一句','说给对方听',async words=>{
    const current=page,r=residentPrompt(state,id);
    const out=await models.ask(id==='mother'?'default':id,r.prompt,{...r.context,player:words},lineContract);
    if(page!==current||!sheet.open)return;
    if(typeof out.line!=='string'||!out.line.trim())throw Error('对方没有返回有效答话。');
    const turns=state.talk[id]??=[]; turns.push({player:words,reply:out.line.trim().slice(0,300),day:state.day,minute:state.minutes});state.talk[id]=turns.slice(-12);
    if(id==='carpenter'&&out.accept_wood===true&&state.boat<8){state.boat_agreed=true;jot(state,'陆木匠同意收修船的木料。');}
    later(state,8);persist();
    if(id==='mother')witness(id);else resident(id);
    if(id!=='mother'&&out.event_candidate===true)try{await review(id);}catch(e){if(sheet.open)paragraph(sayError(e));}
  });
}
async function review(id:Actor){
  const turn=state.talk[id]?.at(-1);if(!turn||turn.registered_visit||turn.registered_errand)return;
  const current=page,day=state.day,offer=errandOffer(state,id);
  const out=await models.ask('clerk','仅核对居民最新一轮已经明确答应的约定。邀约返回 schedule 与 invite，时间用 after_days 和 24 小时 hour/minute。若明确答应代查且在 errands 内，返回 errand、target、逐字复制居民答应的 agreement_quote 和 plan。plan.steps 依次 go_to 证物、inspect 证物、report player；on_unavailable 为 wait 或 stop。条件不清时返回 clarify 和 question；泛泛客套返回 no_event。',
    {day,time:state.minutes,conversation:state.talk[id].slice(-6),venues,errands:offer?{[offer.target]:offer}:{}},
    {status:str,question:str,target:str,agreement_quote:str,invite:shape({title:str,kind:str,venue:str,after_days:num,hour:num,minute:num,companions:{type:'array',items:str}}),plan:shape({steps:{type:'array',items:shape({skill:str,target:str})},on_unavailable:str,start_minute:num})});
  if(current!==page||day!==state.day||state.talk[id].at(-1)!==turn||!sheet.open)return;
  if(out.status==='schedule'){propose(state,id,out.invite);turn.registered_visit=true;}
  else if(out.status==='errand'){
    if(!offer||out.target!==offer.target||typeof out.agreement_quote!=='string'||!out.agreement_quote.trim()||!turn.reply.includes(out.agreement_quote))throw Error('没能对上居民答应这件事的原话或目标。');
    turn.errand_plan=validatePlan(out.plan);turn.errand_target=offer.target;turn.agreement_quote=out.agreement_quote;turn.draft_day=day;
  }else{paragraph(typeof out.question==='string'?out.question:'这轮还没有说定新的事项。');return;}
  persist();resident(id);
}

function displayPlan(jobs:Job[]){
  open('核对我的日程');
  for(const j of jobs)paragraph(clockLabel(j.minute)+' '+playerJobs[j.skill as keyof typeof playerJobs].label);
  action('记入日程簿',()=>{todaysPlan(state).player=jobs;persist();daily();},true);
}
function daily(){
  open('今日日程');
  const plan=todaysPlan(state);
  for(const id of actors){
    const role=npcJobs[id] as Record<string,string>;
    paragraph(people[id]+'　'+(plan.residents[id]??defaultJobs[id]).map(x=>clockLabel(x.minute)+' '+role[x.skill]).join('　'));
  }
  heading('我的日程');
  if(plan.player.some(j=>!j.state))action('连续执行到时的事项',()=>startJob(undefined,true),true);
  for(const j of plan.player){
    const spec=playerJobs[j.skill as keyof typeof playerJobs];if(!spec)continue;
    paragraph(clockLabel(j.minute)+' '+spec.label+' '+(j.state??'待办'));
    if(!j.state)action('执行：'+spec.label,()=>startJob(j,false));
  }
  form('今天想做什么','请账房排日程',async goal=>{
    const current=page;
    const draft=await models.ask('clerk','把玩家的一日目标拆成 jobs，使用允许的技能 ID。minute 为从零点起的分钟数，不早于 now。每项处理一个目标，最多六项。未经明确要求不可排装箱。不清楚则返回 question。',
      {goal,now:state.minutes,skills:playerJobs,plots:state.plots,water:state.water,bag:state.bag},{jobs:{type:'array',items:shape({minute:num,skill:str})},question:str});
    if(current!==page)return;
    if(typeof draft.question==='string'){paragraph(draft.question);return;}
    const jobs=jobsSchema.parse(draft.jobs);
    if(!jobs.length||jobs.some((j,i)=>!Object.hasOwn(playerJobs,j.skill)||j.minute<(jobs[i-1]?.minute??state.minutes)))throw Error('这份计划有尚不可执行的步骤。');
    displayPlan(jobs);
  });
}
function stopJob(message:string){
  if(!job)return;job=undefined;scene.cancel();if(message)note(message);
}
function startJob(entry?:Job,continuous=false){
  const next=entry??todaysPlan(state).player.find(j=>!j.state);
  if(!next||!Object.hasOwn(playerJobs,next.skill))return;
  if(next.minute>state.minutes){paragraph('这一步从 '+clockLabel(next.minute)+' 开始。');return;}
  close();job={entry:next,continuous,target:''};queueJob();
}
function jobTarget(skill:string){
  if(skill==='fill')return 'well';
  if(skill==='wood')return state.wood_day!==state.day&&state.energy>=2?'wood':'';
  if(skill==='forage')return state.energy>=2?['greens_a','greens_b'].find(id=>!state.foraged.includes(id))??'':'';
  if(skill==='ship')return inventory(state.bag)==='空'?'':state.legacy_box?'chest:-1':state.chests.length?'chest:'+state.chests[0]:'';
  const plot=state.plots.find(p=>p.item&&(skill==='water'?(!p.wet&&state.water>0&&state.energy>0&&!raining(state.day)):p.age>=crops[p.item].growth));
  return plot?'tile:'+plot.site:'';
}
function queueJob(){
  if(!job)return;
  const ordered=['farm','market','marsh'],destination=playerJobs[job.entry.skill as keyof typeof playerJobs].zone;
  job.target=state.zone==='storage'?'storage_exit':state.zone==='house'?'outside':state.zone!==destination?(ordered.indexOf(state.zone)<ordered.indexOf(destination)?'east':'west'):jobTarget(job.entry.skill);
  if(!job.target||!scene.goTo(job.target))stopJob('眼下没有可执行这项日程的目标。');
}
function jobArrival(id:string){
  if(!job)return;
  const entry=job.entry, continuous=job.continuous, transition=transitions[state.zone+':'+id];
  if(transition){travel(...transition);queueJob();return;}
  if(jobTarget(entry.skill)!==id){stopJob('情况变了，这项日程还未完成。');return;}
  job=undefined;
  let message:string;
  if(entry.skill==='fill'){state.water=capacity(state);message='井水装满一壶。';}
  else if(entry.skill==='ship')message=deposit(state);
  else if(entry.skill==='water'||entry.skill==='harvest')message=siteWork(state,Number(id.slice(5)),entry.skill==='water'?'can':'hand');
  else message=gather(state,id);
  entry.state='完成';storeResult(message);
  if(continuous){
    const next=todaysPlan(state).player.find(j=>!j.state);
    if(next&&next.minute<=state.minutes&&Object.hasOwn(playerJobs,next.skill)){job={entry:next,continuous,target:''};queueJob();}
  }
}
async function planResidents(){
  const day=state.day;
  if(day===dayRequested||todaysPlan(state).residents_requested||ambient.busy)return;
  dayRequested=day;
  if(!ambient.profile('clerk')&&!await ambient.available())return;
  try{
    const result=await ambient.ask('clerk','按天气和修船进度为居民编排今日小镇日程。只使用 skills 里的技能 ID。每人最多六项，第一项从 420 开始，minute 递增。返回 plans。',
      {day,weather:raining(day)?'细雨':'晴',boat:state.boat,skills:npcJobs,baseline:defaultJobs},
      {plans:{type:'array',items:shape({actor:str,jobs:{type:'array',items:shape({skill:str,minute:num})}})}});
    if(state.day!==day||!Array.isArray(result.plans))return;
    const plan=todaysPlan(state);
    for(const p of result.plans){
      if(!actors.includes(p?.actor))continue;
      const id:Actor=p.actor,jobs=jobsSchema.safeParse(p.jobs),allowed=npcJobs[id];
      if(jobs.success&&jobs.data[0]?.minute===420&&jobs.data.every((j,i)=>Object.hasOwn(allowed,j.skill)&&j.minute>=(jobs.data[i-1]?.minute??420))) plan.residents[id]=jobs.data;
    }
    plan.residents_requested=true;persist();
  }catch{/* The authored schedules remain usable. */}
}
async function banter(now:number){
  if(talking||ambient.busy||now-lastBanter<4500)return;
  if(spokenDay!==state.day){spokenDay=state.day;heard.clear();}
  const row=pairs.find(([a,b])=>{
    const pa=scene.positionOf(a),pb=scene.positionOf(b);
    return !heard.has(a+'/'+b)&&pa&&pb&&distance(pa,pb)<=74&&distance(pa,scene.playerPosition())<=115&&!meetingFor(state,a)&&!meetingFor(state,b)&&activeErrand(state)?.host!==a&&activeErrand(state)?.host!==b;
  });
  if(!row)return;
  const [a,b,fallbackA,fallbackB]=row,key=a+'/'+b,day=state.day;
  talking=true;heard.add(key);lastBanter=now;
  let first=fallbackA,second=fallbackB;
  const sceneFacts={weather:raining(day)?'细雨':'晴',boat:state.boat,activities:{[a]:activeJob(state,a),[b]:activeJob(state,b)}};
  try{
    if(ambient.profile(a)||await ambient.available()){
      const line=await ambient.ask(a,JSON.stringify(characterCards[a])+'。和附近居民说一句不超过 24 字的闲话。',sceneFacts,{line:str});
      if(typeof line.line==='string'&&line.line.trim())first=line.line.trim().slice(0,26);
      const answer=await ambient.ask(b,JSON.stringify(characterCards[b])+'。接一句不超过 24 字的闲话。',{...sceneFacts,heard:first},{line:str});
      if(typeof answer.line==='string'&&answer.line.trim())second=answer.line.trim().slice(0,26);
    }
  }catch{/* The local exchange is always available. */}
  finally{talking=false;}
  if(state.zone!=='market'||state.day!==day||sheet.open)return;
  const pa=scene.positionOf(a),pb=scene.positionOf(b);
  if(!pa||!pb||distance(pa,pb)>85||distance(pa,scene.playerPosition())>120)return;
  speech={actor:a,line:first,until:performance.now()+3000};
  setTimeout(()=>{
    if(state.zone==='market'&&state.day===day&&!sheet.open&&speech?.actor===a)speech={actor:b,line:second,until:performance.now()+3000};
  },2850);
}
function exportSave(){
  const url=URL.createObjectURL(new Blob([JSON.stringify(state,null,2)],{type:'application/json'}));
  const link=el('a');link.href=url;link.download='whisperbrook-farm.json';link.click();
  window.setTimeout(()=>URL.revokeObjectURL(url),1000);
}
function settings(role:Role='default'){
  open('设置');
  const roleField=select(roleNames,role);
  field('角色模型',roleField);roleField.addEventListener('change',()=>settings(roleField.value as Role));
  const server=el('p','正在检查 Gemini 服务……');body.append(server);
  void models.available().then(ok=>{server.textContent=ok?'Gemini 服务已就绪。':'尚未连接 Gemini 服务。';});
  const entries=Object.fromEntries(Object.entries(modelProfiles).map(([id,p])=>[id,p.label]));
  const presets=select({server:'沿用全镇默认 / AI Studio Gemini',...entries});field('服务商预设',presets);
  const endpoint=el('input'),model=el('input'),secret=el('input');secret.type='password';secret.autocomplete='off';
  const protocol=select({openai:'OpenAI 兼容',anthropic:'Anthropic 兼容'}),auth=select({bearer:'Bearer', 'x-api-key':'x-api-key',none:'无'});
  const output=select({text:'JSON 文本',tools:'工具调用'});
  field('完整接口地址',endpoint);field('模型 ID',model);field('协议',protocol);field('鉴权',auth);field('回复格式',output);field('本次使用的密钥',secret);
  const fill=(p:ReturnType<Models['profile']>|undefined)=>{
    endpoint.value=p?.endpoint??'';model.value=p?.model??'';protocol.value=p?.protocol??'openai';auth.value=p?.auth_type??'bearer';output.value=p?.output_mode==='tools'?'tools':'text';
  };
  let selected=models.profile(role);
  fill(selected);presets.addEventListener('change',()=>{selected=modelProfiles[presets.value];fill(selected);});
  action('保存模型设置',()=>{
    try{
      models.configure(role,endpoint.value.trim()?{
        ...selected,label:selected?.label??'自定义接口',endpoint:endpoint.value.trim(),model:model.value.trim(),
        protocol:protocol.value as 'openai'|'anthropic',auth_type:auth.value as 'bearer'|'x-api-key'|'none',
        output_mode:output.value,token_parameter:selected?.token_parameter??'max_tokens',
      }:undefined,secret.value.trim());
      ambient.reload(); note('模型设置已保存。');settings(role);
    }catch(e){paragraph(sayError(e));}
  },true);
  action('测试当前连接',()=>void models.ask(role,'只返回 line 字段。',{test:'OK'},{line:str}).then(r=>paragraph('模型回话：'+String(r.line??''))).catch(e=>paragraph(sayError(e))));
  heading('存档');
  action('导出当前存档',exportSave);
  const input=el('input');input.type='file';input.accept='application/json,.json,.bak';
  field('导入 Godot 或网页版存档',input);
  input.addEventListener('change',async()=>{
    const file=input.files?.[0];if(!file)return;
    try{
      if(file.size>5_000_000)throw Error('存档文件太大。');
      const incoming=readSave(await file.text());
      open('核对导入的存档');paragraph(`第 ${incoming.day} 日 · ${zoneNames[incoming.zone]} · ${incoming.coins} 文`);
      action('导出当前进度',exportSave);
      action('使用导入的存档',()=>{state=incoming;dayRequested=0;speech=undefined;close();scene.syncZone();persist();note('已载入导入的存档。');},true);
    }catch(e){paragraph(sayError(e));}
  });
}
for(const [id,fn] of Object.entries({book,family,settings,bag,build:construction,places,daily})){
  document.querySelector(`[data-open="${id}"]`)?.addEventListener('click',()=>fn());
}
function tick(dt:number){
  if(state.minutes>=1320){doNight();return;}
  const progress=advanceErrand(state,scene.positionOf('fisher'));
  if(progress){persist();if(!activeErrand(state)||activeErrand(state)?.status==='waiting')note(progress);}
  lastTick+=dt;saveTimer+=dt;
  if(lastTick>=4&&!fishing){lastTick-=4;later(state,5);updateHud();}
  if(saveTimer>=12){saveTimer=0;persist();}
  if(fishing&&performance.now()>fishing.end){fishing=undefined;note('鱼游走了。');}
  if(fishing&&performance.now()>=fishing.bite&&performance.now()<fishing.end)byId('hint').textContent='浮子沉了 · 按 E 或点击收竿';
  for(const v of state.visits)if(v.state==='候你'&&!v.reminded){
    v.reminded=true;persist();note(people[v.host]+'在'+venues[v.venue]+'等你。');break;
  }
  if(state.zone==='market'&&Math.floor(saveTimer*2)!==Math.floor((saveTimer-dt)*2)){void planResidents();void banter(performance.now());}
}
const scene=new TownScene({state:()=>state,blocked:()=>sheet.open,accessible:()=>document.activeElement===world,
  elapsed:tick,interact,interrupt:()=>{stopJob('日程已暂停。');world.focus();},hint:label=>{if(!fishing)byId('hint').textContent=label;},
  building:()=>Boolean(buildMode),fishing:()=>Boolean(fishing),speech:()=>speech&&performance.now()<speech.until?speech:undefined});
const game=new Phaser.Game({type:Phaser.AUTO,parent:'world',width:960,height:540,pixelArt:true,backgroundColor:'#263e51',
  scale:{mode:Phaser.Scale.FIT,autoCenter:Phaser.Scale.CENTER_BOTH},scene:[scene]});
if(import.meta.hot)import.meta.hot.dispose(()=>game.destroy(true));
updateHud();world.focus();
note(loaded.notice||(knows(state,'player','note')?'家事手记里可以接着查线索。':'爸妈托你收拾杂物间。进正屋后，找后墙的小门。'));
