import { z } from 'zod';
import content from '../content/family_chapter.json';
export const zones = ['farm', 'market', 'marsh', 'house', 'storage'] as const;
export type Zone = typeof zones[number];
export type Point = [number, number];
export const itemNames = { bean: '蚕豆', turnip: '萝卜', wood: '木料', lotus: '菱角', taro: '芋头', fish: '河鲫', herb: '马兰头' };
export const items = Object.keys(itemNames) as Item[];
export type Item = keyof typeof itemNames;
export const crops = { bean: { seasons: [0, 2], growth: 2 }, turnip: { seasons: [0, 1, 2, 3], growth: 2 }, lotus: { seasons: [1], growth: 3 }, taro: { seasons: [2], growth: 4 } };
export type Crop = keyof typeof crops;
export const actors = ['carpenter', 'shop', 'fisher', 'daughter'] as const;
export type Actor = typeof actors[number];
export const people = { carpenter: '陆木匠', shop: '阿禾', fisher: '周叔', daughter: '阿菱', mother: '妈妈', player: '你' };
export const venues = { dock: '柳下渡口', square: '街口菜市', shed: '木工棚' };
const n = z.number().int().nonnegative();
const day = n.min(1);
const clock = n.max(1320);
const tile = n.max(51);
const actor = z.enum(actors);
const item = z.enum(['bean','turnip','wood','lotus','taro','fish','herb']);
const crop = z.enum(['bean','turnip','lotus','taro']);
const tools = z.enum(['hand','hoe','seed','can','rod']);
const point = z.tuple([z.number(),z.number()]);
const bag = z.object({ bean:n.default(0),turnip:n.default(0),wood:n.default(0),lotus:n.default(0),taro:n.default(0),fish:n.default(0),herb:n.default(0) });
export const shippingRule = z.object({ selector:z.union([item,z.literal('vegetable')]), action:z.enum(['keep','sell','workshop','remove']), count:n.max(999).default(0) });
const bill = z.object({ day:day.optional(), coins:n, kept:bag,sent:bag,sold:bag });
export const playerSkills = ['fill','water','harvest','wood','forage','ship'] as const;
export const jobsSchema = z.array(z.object({ minute:n.min(420).max(1199), skill:z.string(),state:z.literal('完成').optional() })).max(6);
const visit = z.object({ host:actor, title:z.string(),kind:z.enum(['meal','visit']),venue:z.enum(['dock','square','shed']),day,minute:clock,companions:z.array(actor).optional(),family:z.boolean().optional(),state:z.enum(['待答','已约','候你','过期','错过','婉拒','赴约']),reminded:z.boolean().optional() });
export const errandPlan = z.object({ steps:z.array(z.object({ skill:z.enum(['go_to','inspect','report']),target:z.string() })).length(3), on_unavailable:z.enum(['wait','stop']),start_minute:clock.optional() });
const errand = z.object({ host:actor,target:z.string(),plan:errandPlan, step:n.max(3),status:z.enum(['scheduled','working','waiting','done','covered','blocked']),day,minute:clock,arrival:n.optional(),agreement_quote:z.string().optional(),agreed_day:day.optional() });
const turn = z.object({ player:z.string(),reply:z.string(),day:day.optional(),minute:clock.optional(),registered_visit:z.boolean().optional(),registered_errand:z.boolean().optional(),errand_plan:errandPlan.optional(),errand_target:z.string().optional(),agreement_quote:z.string().optional(),draft_day:day.optional(),accept_wood:z.boolean().optional() });
const chapter = z.object({ cleared:z.array(z.string()).default([]), knowledge:z.record(z.string(),z.record(z.string(),z.object({day,minute:clock,from:z.string()}))).default({}),testimonies:z.record(z.string(),z.record(z.string(),z.object({day,minute:clock}))).default({}),errand:z.union([errand,z.strictObject({})]).default({}) });
export const stateSchema = z.object({
  version:z.literal(3), legacy_box:z.boolean().default(false),day,minutes:clock,coins:n,bag,box:bag,pantry:bag,
  seeds:z.object({bean:n,turnip:n,lotus:n.default(0),taro:n.default(0)}),crop,
  plots:z.array(z.object({site:tile,item:z.union([crop,z.literal('')]),age:n,wet:z.boolean()})).max(52),
  chests:z.array(tile).max(52),rules:z.record(z.string(),shippingRule),wood_day:n,boat:n.max(8),boat_agreed:z.boolean(),sold_veg:n,ferry:z.boolean(),
  log:z.array(z.string()),talk:z.record(z.string(),z.array(turn)),energy:n.max(40).default(40),water:n.max(12).default(6),
  can_level:n.max(1).default(0),foraged:z.array(z.string()).default([]),gifts:z.record(z.string(),n).default({}),
  friendship:z.record(z.string(),n).default({}),zone:z.enum(zones).default('farm'),location:z.union([point,z.tuple([])]).default([]),
  tool:tools.default('hand'),cleared:z.array(tile).default([]),delivery_day:n.default(0),calendar_offset:n.default(0),
  last_shipment:z.union([bill,z.strictObject({})]).default({}),visits:z.array(visit).default([]),
  daily_plan:z.union([z.object({day,residents:z.record(z.string(),jobsSchema),player:jobsSchema,residents_requested:z.boolean().optional()}),z.strictObject({})]).default({}),
  chapter:chapter.default({cleared:[],knowledge:{},testimonies:{},errand:{}}),
}).refine(s => new Set([...s.plots.map(p=>p.site), ...s.chests]).size===s.plots.length+s.chests.length,'地块重复');
export type State = z.infer<typeof stateSchema>;
export type Tool = z.infer<typeof tools>;
export type Bag = z.infer<typeof bag>;
export type Visit = z.infer<typeof visit>;
export type Rule = z.infer<typeof shippingRule>;
export type Errand = z.infer<typeof errand>;
export type Turn = z.infer<typeof turn>;
export type Job = z.infer<typeof jobsSchema>[number];
export const emptyBag = (): Bag => bag.parse({});
export function newGame(): State {
  return stateSchema.parse({version:3,day:1,minutes:420,coins:6,bag:{wood:2},box:{},pantry:{},
    seeds:{bean:3,turnip:2},crop:'turnip',plots:[],chests:[],rules:{},wood_day:0,boat:0,boat_agreed:false,
    sold_veg:0,ferry:false,log:[],talk:{},calendar_offset:content.calendar_offset,zone:'house',location:[478,369]});
}
const idMap = (id:number) => id >= 18 ? 7+(id-18)%5+Math.floor((id-18)/5)*13 : 1+id%6+Math.floor(id/6)*13;
const legacySites = new Set([0,1,2,3,4,5,6,7,8,9,10,11,13,14,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32]);
export function readSave(text:string): State {
  const raw = JSON.parse(text);
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) throw new Error('存档格式无法读取。');
  if (raw.version === 1) {
    if (!Array.isArray(raw.plots) || raw.plots.length!==6) throw new Error('旧存档的田块不完整。');
    raw.plots=raw.plots.map((p:object,i:number)=>({...p,site:[1,2,3,7,8,9][i]}));
    raw.chests=[]; raw.version=2;
  }
  if (raw.version === 2) {
    const migrate=(id:number)=>{ if (!legacySites.has(id)) throw new Error('旧存档含有未知地块。'); return idMap(id); };
    raw.plots=raw.plots.map((p:{site:number})=>({...p,site:migrate(p.site)}));
    raw.chests=raw.chests.map(migrate); raw.cleared=(raw.cleared??[]).map(migrate);
    raw.legacy_box=true; raw.version=3;
  }
  return stateSchema.parse(raw);
}
const slot='whisperbrook.farm.v3';
type SaveStorage=Pick<Storage,'getItem'|'setItem'>;
export function restore(storage:SaveStorage): {state:State;notice:string} {
  for (const key of [slot,slot+'.backup']) {
    try { const raw=storage.getItem(key); if (raw) return {state:readSave(raw),notice:key===slot?'':'已从备份恢复进度。'}; }
    catch { /* Older or damaged data can still have a good backup. */ }
  }
  return {state:newGame(),notice:''};
}
export function save(storage:SaveStorage,s:State) {
  const previous=storage.getItem(slot);
  if (previous) {
    let valid=false;
    try { readSave(previous); valid=true; } catch { /* Preserve the known-good backup. */ }
    if (valid) storage.setItem(slot+'.backup',previous);
  }
  storage.setItem(slot,JSON.stringify(s));
}
