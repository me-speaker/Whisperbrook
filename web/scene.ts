import Phaser from 'phaser';
import atlas from './actors.png?url';
import homestead from '../assets/art_v2/homestead.png?url';
import village from '../assets/art_v2/village.png?url';
import reedbank from '../assets/art_v2/reedbank.png?url';
import farmhouse from '../assets/art_v2/farmhouse_room.png?url';
import storage from '../assets/art_v2/storage.png?url';
import { actors, crops, itemNames, people, type Actor, type Point, type State } from './state';
import { activeJob, approach, clearLine, contains, destination, mapSpots, mapWalkable, route, tileAt, tileCenter, zoneAssets, type Spot } from './map';
import { brush, raining } from './game';
import { distance, knows } from './story';
export const worldWidth=960, worldHeight=540;
type ActorSprite={sprite:Phaser.GameObjects.Sprite;point:Point;path:Point[];target?:Point;frame:number;face:number;flip:boolean};
const rows={hero:0,shop:1,carpenter:2,fisher:3,daughter:4};
const directionKeys:Record<string,Point>={ArrowUp:[0,-1],ArrowDown:[0,1],ArrowLeft:[-1,0],ArrowRight:[1,0],w:[0,-1],s:[0,1],a:[-1,0],d:[1,0]};
export interface WorldCommands {
  state:()=>State;
  blocked:()=>boolean;
  accessible:()=>boolean;
  elapsed:(dt:number)=>void;
  interact:(id:string)=>void;
  interrupt:()=>void;
  hint:(label:string)=>void;
  building:()=>boolean;
  fishing:()=>boolean;
  speech:()=>{actor:Actor;line:string}|undefined;
}
function move(from:Point,to:Point,limit:number):Point{
  const d=distance(from,to);
  return d<=limit?to:[from[0]+(to[0]-from[0])*limit/d,from[1]+(to[1]-from[1])*limit/d];
}
export class TownScene extends Phaser.Scene {
  constructor(private commands:WorldCommands){super('town');}
  private background!:Phaser.GameObjects.Image;
  private drawing!:Phaser.GameObjects.Graphics;
  private weather!:Phaser.GameObjects.Graphics;
  private hero!:ActorSprite;
  private residents=new Map<Actor,ActorSprite>();
  private keySet=new Set<string>();
  private action?:Spot;
  private best?:Spot;
  private bubble!:Phaser.GameObjects.Text;
  private elapsed=0;
  private zone='';
  preload(){
    this.load.spritesheet('actor',atlas,{frameWidth:56,frameHeight:64});
    for(const [k,v] of Object.entries({homestead,village,reedbank,farmhouse_room:farmhouse,storage}))this.load.image(k,v);
  }
  create(){
    this.background=this.add.image(0,0,'farmhouse_room').setOrigin(0).setDisplaySize(worldWidth,worldHeight);
    this.drawing=this.add.graphics().setDepth(1);
    this.weather=this.add.graphics().setDepth(500);
    this.hero=this.character('hero',[478,369]);
    this.bubble=this.add.text(0,0,'',{fontFamily:'sans-serif',fontSize:'14px',color:'#fff1ce',backgroundColor:'#263e51',padding:{x:9,y:5}}).setOrigin(.5,1).setDepth(600).setVisible(false);
    this.syncZone();
    this.input.mouse?.disableContextMenu();
    this.input.on('pointerdown',(p:Phaser.Input.Pointer)=>{
      if(this.commands.blocked())return;
      if(this.commands.fishing()){this.commands.interact('reel');return;}
      this.commands.interrupt();
      const at:Point=[p.worldX,p.worldY];
      if(p.rightButtonDown()){this.go(at);return;}
      const exact=this.select(at);
      if(exact)this.goTo(exact.id);
      else this.go(at);
    });
    this.input.keyboard?.on('keydown',(event:KeyboardEvent)=>{
      if(this.commands.blocked()||!this.commands.accessible()||event.altKey||event.ctrlKey||event.metaKey)return;
      const key=event.key.length===1?event.key.toLowerCase():event.key;
      if(key in directionKeys&&!this.commands.fishing()){event.preventDefault();this.commands.interrupt();this.keySet.add(key);this.cancel();}
      if((key==='e'||key===' ')&&!event.repeat){
        if(this.commands.fishing())this.commands.interact('reel');
        else if(this.best){this.commands.interrupt();this.cancel();this.commands.interact(this.best.id);}
      }
    });
    this.input.keyboard?.on('keyup',(event:KeyboardEvent)=>this.keySet.delete(event.key.length===1?event.key.toLowerCase():event.key));
    this.game.events.on(Phaser.Core.Events.BLUR,()=>this.keySet.clear());
  }
  private character(id:keyof typeof rows,p:Point):ActorSprite {
    return {sprite:this.add.sprite(...p,'actor',rows[id]*12).setOrigin(.5,60/64),point:p,path:[],frame:0,face:0,flip:false};
  }
  syncZone(){
    const s=this.commands.state(); this.zone=s.zone;
    this.background.setTexture(zoneAssets[s.zone]).setDisplaySize(worldWidth,worldHeight);
    const start:Point=s.location.length===2?s.location:[478,369];
    this.hero.point=approach(s,[478,369],start);s.location=this.hero.point;
    this.hero.sprite.setPosition(...this.hero.point);this.cancel();
    this.residents.forEach(a=>a.sprite.destroy());this.residents.clear();
    if(s.zone==='market')for(const id of actors)this.residents.set(id,this.character(id,approach(s,[500,290],destination(s,id))));
    this.redraw();
  }
  playerPosition(){return this.hero.point;}
  positionOf(id:Actor){return this.residents.get(id)?.point;}
  menuSpots(){return this.available();}
  cancel(){this.hero.path=[];this.action=undefined;}
  go(point:Point){
    this.cancel();
    const s=this.commands.state();
    this.hero.path=route(this.hero.point,approach(s,this.hero.point,point),mapWalkable(s));
  }
  goTo(id:string){
    const selected=this.available().find(x=>x.id===id);
    if(!selected)return false;
    if(this.canReach(selected)){this.cancel();this.commands.interact(id);return true;}
    if(id==='bank')selected.point=[Math.max(86,Math.min(616,this.hero.point[0])),346];
    this.go(selected.point);
    const end=this.hero.path.at(-1);
    if(!end||distance(end,selected.point)>52){this.cancel();this.commands.hint('这会儿走不过去。');return false;}
    this.action=selected;return true;
  }
  private available():Spot[]{
    const s=this.commands.state(),list=mapSpots(s);
    for(const [id,a] of this.residents)list.push({id,point:a.point,label:people[id]});
    if(s.zone==='farm'){
      const plots=new Map(s.plots.map(p=>[p.site,p]));
      for(let i=0;i<52;i++){
        if(s.chests.includes(i))continue;
        const p=plots.get(i);
        if(!p&&s.tool!=='hoe'&&!this.commands.building())continue;
        const label=p?.item?itemNames[p.item]:'菜畦';
        list.push({id:'tile:'+i,point:tileCenter(i),label:p?label:'空草地'});
      }
    }
    return list;
  }
  private select(point:Point){
    const tile=tileAt(point);
    return this.available().filter(x=>{
      if(x.id.startsWith('tile:'))return tile===Number(x.id.slice(5));
      if(this.residents.has(x.id as Actor))return contains([x.point[0]-21,x.point[1]-56,42,64],point);
      return (x.rect&&contains(x.rect,point))||distance(point,x.point)<26;
    }).sort((a,b)=>distance(a.point,point)-distance(b.point,point))[0];
  }
  private canReach(s:Spot){
    const state=this.commands.state(),walkable=mapWalkable(state);
    const dest=approach(state,this.hero.point,s.point);
    return distance(this.hero.point,dest)<=39&&clearLine(this.hero.point,dest,walkable);
  }
  private animate(a:ActorSprite,id:keyof typeof rows,next:Point,dt:number){
    const before=a.point,dx=next[0]-before[0],dy=next[1]-before[1];
    if(Math.hypot(dx,dy)>.05){a.face=Math.abs(dx)>Math.abs(dy)?1:(dy<0?2:0);a.flip=a.face===1&&dx<0;a.frame=(a.frame+dt*9)%4;}
    else a.frame=0;
    a.point=next;
    a.sprite.setFrame(rows[id]*12+a.face*4+Math.floor(a.frame)).setFlipX(a.flip).setPosition(Math.round(next[0]),Math.round(next[1])).setDepth(next[1]);
  }
  private next(a:ActorSprite,speed:number,dt:number){
    if(!a.path.length)return a.point;
    const next=move(a.point,a.path[0],speed*dt);
    if(distance(next,a.path[0])<.1)a.path.shift();
    return next;
  }
  update(_time:number,delta:number){
    const dt=Math.min(.05,delta/1000),s=this.commands.state();
    if(s.zone!==this.zone)this.syncZone();
    if(this.commands.blocked()){this.keySet.clear();return;}
    this.elapsed+=dt;
    let next=this.next(this.hero,165,dt);
    if(this.keySet.size){
      const sum:Point=[0,0];for(const key of this.keySet){const step=directionKeys[key];sum[0]+=step[0];sum[1]+=step[1];}
      const scale=152*dt/(Math.hypot(...sum)||1),[x,y]=this.hero.point,walkable=mapWalkable(s);
      const nx=x+sum[0]*scale,ny=y+sum[1]*scale;
      next=[walkable([nx,y])?nx:x,y]; if(walkable([next[0],ny]))next[1]=ny;
    }
    this.animate(this.hero,'hero',next,dt);s.location=next;
    for(const [id,a] of this.residents){
      const dest=destination(s,id),walkable=mapWalkable(s);
      if(!a.target||distance(a.target,dest)>1){
        a.target=dest;a.path=route(a.point,approach(s,a.point,dest),walkable);
      }
      this.animate(a,id,this.next(a,42,dt),dt);
    }
    if(this.action){
      const latest=this.available().find(x=>x.id===this.action?.id);
      if(latest&&this.canReach(latest)){this.cancel();this.commands.interact(latest.id);}
      else if(this.hero.path.length===0){
        const previous=this.action;this.cancel();
        if(latest&&distance(previous.point,latest.point)>8)this.goTo(latest.id);
        else this.commands.hint('这会儿走不过去。');
      }
    }
    this.best=this.available().filter(x=>distance(next,x.point)<105&&this.canReach(x)).sort((a,b)=>distance(a.point,next)-distance(b.point,next))[0];
    this.commands.hint(this.best?'E · '+this.best.label:'走近物件按 E');
    this.commands.elapsed(dt);
    this.redraw();
  }
  private redraw(){
    const s=this.commands.state(),g=this.drawing;
    g.clear();
    const rect=(x:number,y:number,w:number,h:number,c:number)=>g.fillStyle(c,1).fillRect(x,y,w,h);
    if(s.zone==='farm'){
      for(const site of brush)if(!s.cleared.includes(site)){
        const [x,y]=tileCenter(site);rect(x-9,y-6,18,4,0x836b4b);rect(x+2,y-11,6,6,0x749458);
      }
      for(const p of s.plots){
        const [x,y]=tileCenter(p.site);rect(x-28,y-10,56,24,p.wet?0x68594b:0xab8564);
        for(let i=0;i<4;i++){
          rect(x-25,y-6+i*5,50,1,p.wet?0x84705a:0xc19670);
          if(p.item){rect(x-23+i*13,y-8-p.age*2,8,8+p.age*2,0x69964d);
            if(p.age>=crops[p.item].growth)rect(x-21+i*13,y-12-p.age*2,5,5,p.item==='turnip'?0xf0e4c5:0xb9cf69);}
        }
      }
      for(const [x,y] of [...s.chests.map(tileCenter),...(s.legacy_box?[[325,220] as Point]:[])]){
        rect(x-14,y-13,28,22,0x78533e);rect(x-14,y-13,28,6,0xca9c63);rect(x-2,y-5,4,6,0xe4c878);
      }
    }
    if(s.zone==='storage'){
      if(!s.chapter.cleared.includes('bamboo_basket')){
        rect(336,263,35,28,0x8b633e);rect(332,260,43,8,0xd0a66b);
        for(let y=271;y<289;y+=4)rect(336,y,35,2,0xc29457);
      }
      const [x,y]=knows(s,'player','note')?[655,269]:[508,308];
      rect(x-22,y-22,5,22,0x624737);rect(x+19,y-22,5,22,0x624737);
      g.fillStyle(0x694e3c).fillEllipse(x,y-22,62,30).fillStyle(0xb58760).fillEllipse(x,y-25,58,25);
    }
    if(s.zone==='house'&&knows(s,'player','note')){
      rect(540,262,19,9,0x47646a);rect(543,258,12,6,0x709189);
    }
    if(s.zone==='market'){
      rect(831,251,47,10,0xc49962);rect(835,261,5,8,0x644735);rect(869,261,5,8,0x644735);
      rect(586,235,28,12,0x896744);rect(588,232,22,4,0x93a769);
      if(knows(s,'player','note')){rect(829,348,25,11,0x6a5345);rect(834,343,15,7,0x8dabc4);}
      g.fillStyle(0x433025).fillEllipse(824,410,67,17).fillStyle(0x9b7854).fillEllipse(824,406,60,10);
      for(let i=0;i<s.boat;i++)rect(802+i*6,404,4,6,0xbd9768);
      for(const [id,a] of this.residents)if(distance(a.point,destination(s,id))<3){
        const work=activeJob(s,id),beat=Math.sin(this.elapsed*11);
        if(work==='plane'||work==='inspect')rect(a.point[0]+21+beat*5,a.point[1]-10,16,4,0xe6bc7d);
        if(work==='rope'){g.lineStyle(2,0xc7aa76).strokeEllipse(a.point[0]+24,a.point[1]+14,20+beat*4,9);}
        if(work==='stock')rect(a.point[0]+22,a.point[1]-9-beat*4,7,5,0xadd077);
      }
    }
    const speech=this.commands.speech(), position=speech&&this.positionOf(speech.actor);
    if(speech&&position)this.bubble.setText(people[speech.actor]+'　'+speech.line).setPosition(...[Math.max(115,Math.min(845,position[0])),position[1]-62] as Point).setVisible(true);
    else this.bubble.setVisible(false);
    this.weather.clear();
    if(this.commands.fishing()){
      const [x,y]=this.hero.point;g.lineStyle(1,0xf3e5c3).lineBetween(x+14,y-34,x+32,y+28);rect(x+31,y+26+Math.sin(this.elapsed*9)*3,4,5,0xe8856b);
    }
    if(s.minutes>960)this.weather.fillStyle(0x283a64,Math.min(.48,(s.minutes-960)/720)).fillRect(0,0,960,540);
    if(raining(s.day)&&['farm','market','marsh'].includes(s.zone)){
      this.weather.lineStyle(1,0xc7e4ef,.38);
      for(let i=0;i<32;i++){
        const x=(i*151+this.elapsed*39)%960,y=(i*71+this.elapsed*186)%540;
        this.weather.lineBetween(x,y,x-7,y+12);
      }
    }
  }
}
