import { z } from 'zod';
import { isTauri } from '@tauri-apps/api/core';
import profiles from '../config/model_presets.json';
import cards from '../content/character_cards.json';
import { contextFor } from './story';
import { type State } from './state';
const profileSchema=z.object({
  label:z.string(),endpoint:z.string(),model:z.string(),protocol:z.enum(['openai','anthropic']),
  auth_type:z.enum(['bearer','x-api-key','none']),output_mode:z.string(),token_parameter:z.string(),
  system_role:z.string().optional(),request_options:z.record(z.string(),z.unknown()).optional(),
});
type Profile=z.infer<typeof profileSchema>;
export const modelProfiles=Object.fromEntries(Object.entries(profiles).map(([k,v])=>[k,profileSchema.parse(v)]));
export const characterCards=cards;
const voice=(id:string)=>JSON.stringify(Object.hasOwn(cards,id)?cards[id as keyof typeof cards]:{name:id});
const configuration=z.record(z.string(),profileSchema);
export const roles=['default','clerk','shop','carpenter','fisher','daughter'] as const;
export type Role=typeof roles[number];
const storageKey='whisperbrook.models.v1';
function readProfiles(){
  try{return configuration.parse(JSON.parse(localStorage.getItem(storageKey)??'{}'));}catch{return {};}
}
export class Models {
  private settings=readProfiles();
  private static secrets=new Map<string,string>();
  busy=false;
  reload(){this.settings=readProfiles();}
  profile(role:Role){return this.settings[role]??this.settings.default;}
  configure(role:Role,config:Profile|undefined,key:string){
    if(config){
      const url=new URL(config.endpoint);
      if(url.username||url.password||(url.protocol!=='https:'&&!(url.protocol==='http:'&&['localhost','127.0.0.1','[::1]'].includes(url.hostname))))throw Error('地址须使用 HTTPS 或本机 HTTP。');
      if(!config.model.trim())throw Error('请填写模型 ID。');
      this.settings[role]=profileSchema.parse(config);
      if(key)Models.secrets.set(config.endpoint,key);
    }else delete this.settings[role];
    localStorage.setItem(storageKey,JSON.stringify(this.settings));
  }
  async available(){
    if(isTauri()&&!location.origin.startsWith('http://localhost:3000'))return false;
    try{const r=await fetch('/api/dialogue',{signal:AbortSignal.timeout(1500)});return r.ok&&Boolean((await r.json()).available);}catch{return false;}
  }
  async ask(role:Role,prompt:string,context:unknown,contract:Record<string,unknown>){
    if(this.busy)throw Error('还有一封回信在路上。');
    this.busy=true;
    try {return await this.send(role,prompt,context,contract);} finally {this.busy=false;}
  }
  private async send(role:Role,prompt:string,context:unknown,contract:Record<string,unknown>) {
    const p=this.profile(role), facts=JSON.stringify(context);
    const instruction=prompt+' 仅输出一个 JSON 对象。格式 '+JSON.stringify(contract);
    const signal=AbortSignal.timeout(35000);
    let text:string|undefined;
    if(!p){
      const r=await fetch('/api/dialogue',{method:'POST',signal,headers:{'Content-Type':'application/json'},body:JSON.stringify({prompt:instruction,context:facts})});
      const result=await r.json().catch(()=>({}));
      if(!r.ok)throw Error(result.error??'AI 服务尚未配置。');
      text=result.text;
    }else{
      const headers:Record<string,string>={'Content-Type':'application/json'},key=Models.secrets.get(p.endpoint);
      if(key && p.auth_type==='bearer')headers.Authorization='Bearer '+key;
      if(key && p.auth_type==='x-api-key')headers['x-api-key']=key;
      const anthropic=p.protocol==='anthropic';
      if(anthropic)headers['anthropic-version']='2023-06-01';
      const messages=[{role:'user',content:facts}];
      const params={type:'object',properties:contract};
      const tool={name:'whisperbrook_reply',description:'提交游戏对话或行动草案'};
      const useTools=p.output_mode==='tools';
      const body=anthropic?{model:p.model,max_tokens:1536,system:instruction,messages,...(useTools?{tools:[{...tool,input_schema:params}]}:{})}:
        {model:p.model,[p.token_parameter]:1536,...p.request_options,messages:[{role:p.system_role??'system',content:instruction},...messages],...(useTools?{tools:[{type:'function',function:{...tool,parameters:params}}]}:{})};
      const request=isTauri()?(await import('@tauri-apps/plugin-http')).fetch:fetch;
      const r=await request(p.endpoint,{method:'POST',headers,signal,redirect:'error',body:JSON.stringify(body),...(isTauri()?{maxRedirections:0}:{})});
      if(!r.ok)throw Error(`模型接口返回 HTTP ${r.status}。`);
      const d=await r.json();
      const message=d.choices?.[0]?.message;
      const part=d.content?.find((c:{type:string;name?:string})=>c.type==='tool_use'&&c.name===tool.name);
      if(part?.input)return z.record(z.string(),z.unknown()).parse(part.input);
      text=anthropic?d.content?.filter((c:{type:string})=>c.type==='text').map((c:{text:string})=>c.text).join(''):message?.tool_calls?.[0]?.function?.arguments??message?.content;
    }
    if(typeof text!=='string')throw Error('模型没有返回有效内容。');
    return z.record(z.string(),z.unknown()).parse(JSON.parse(text.trim().replace(/^```(?:json)?\s*|\s*```$/gi,'')));
  }
}
export const str={type:'string'};
export const num={type:'integer'};
export const bool={type:'boolean'};
export const shape=(properties:Record<string,unknown>)=>({type:'object',properties});
export const lineContract={line:str,event_candidate:bool,accept_wood:bool};
export const residentPrompt=(s:State,id:string)=>({
  prompt:voice(id)+'。用一至两句中文说话，遵循已知事实。发出新的邀约或明确接受玩家托付时填 event_candidate。若木匠明确同意收料则填 accept_wood。',
  context:{day:s.day,minute:s.minutes,boat:s.boat,family_context:contextFor(s,id),appointments:s.visits.filter(v=>v.host===id||v.companions?.includes(id as never)),history:(s.talk[id]??[]).slice(-8).map(t=>({player:t.player,reply:t.reply}))},
});
