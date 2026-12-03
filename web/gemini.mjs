export function modelRoutes(env) {
  const key=env.GEMINI_API_KEY;
  const model=env.GEMINI_MODEL || 'gemini-3.5-flash-lite';
  let inFlight=0;
  const send=(res,status,data)=>{
    res.writeHead(status,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'});
    res.end(JSON.stringify(data));
  };
  return async function handle(req,res,next){
    if(req.url?.split('?')[0]!=='/api/dialogue') return next();
    if(req.method==='GET') return send(res,200,{available:Boolean(key),model});
    if(req.method!=='POST') return send(res,405,{error:'仅接受 POST 请求。'});
    if(!key) return send(res,503,{error:'AI 服务尚未配置。'});
    if(!req.headers['content-type']?.startsWith('application/json'))return send(res,415,{error:'需要 JSON 请求。'});
    if(req.headers['sec-fetch-site']==='cross-site')return send(res,403,{error:'请从游戏页面发起请求。'});
    if(inFlight>=4) return send(res,429,{error:'当前回信较多，请稍后再试。'});
    inFlight++;
    try {
      let size=0;
      const chunks=[];
      for await(const chunk of req){
        size+=chunk.length;
        if(size>48000)return send(res,413,{error:'对话内容太长。'});
        chunks.push(chunk);
      }
      let input;
      try {input=JSON.parse(Buffer.concat(chunks).toString());} catch {return send(res,400,{error:'对话格式无效。'});}
      if(typeof input?.prompt!=='string'||typeof input?.context!=='string'||!input.prompt.trim())return send(res,400,{error:'缺少对话内容。'});
      const url='https://generativelanguage.googleapis.com/v1beta/models/'+encodeURIComponent(model)+':generateContent';
      const response=await fetch(url,{method:'POST',redirect:'error',signal:AbortSignal.timeout(30000),
        headers:{'Content-Type':'application/json','x-goog-api-key':key},
        body:JSON.stringify({system_instruction:{parts:[{text:input.prompt}]},contents:[{role:'user',parts:[{text:input.context}]}],
          generationConfig:{responseMimeType:'application/json',maxOutputTokens:1600}})});
      if(!response.ok)return send(res,502,{error:`Gemini 暂未回话（HTTP ${response.status}）。`});
      const data=await response.json();
      const text=data.candidates?.[0]?.content?.parts?.filter(part=>!part.thought&&typeof part.text==='string').map(part=>part.text).join('');
      if(!text)return send(res,502,{error:'Gemini 没有返回有效答话。'});
      return send(res,200,{text});
    }catch{
      return send(res,502,{error:'Gemini 连接失败，请稍后再试。'});
    }finally{inFlight--;}
  };
}
