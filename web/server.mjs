import { createServer } from 'node:http';
import { createReadStream } from 'node:fs';
import { stat } from 'node:fs/promises';
import { extname, resolve, sep } from 'node:path';
import { modelRoutes } from './gemini.mjs';
const dist=resolve('dist');
const type={'.html':'text/html; charset=utf-8','.js':'text/javascript; charset=utf-8','.css':'text/css; charset=utf-8','.png':'image/png','.json':'application/json'};
const serve=async(req,res)=>{
  try {
    const url=new URL(req.url??'/','http://localhost');
    const pathname=decodeURIComponent(url.pathname==='/'?'/index.html':url.pathname);
    const file=resolve(dist,'.'+pathname);
    if(!file.startsWith(dist+sep)||!['GET','HEAD'].includes(req.method)||(await stat(file)).isDirectory())throw Error();
    res.writeHead(200,{'Content-Type':type[extname(file)]??'application/octet-stream','X-Content-Type-Options':'nosniff'});
    if(req.method==='HEAD')res.end();
    else createReadStream(file).on('error',()=>res.destroy()).pipe(res);
  }catch {res.writeHead(404);res.end('Not found');}
};
const api=modelRoutes(process.env);
createServer((req,res)=>void api(req,res,()=>void serve(req,res))).listen(Number(process.env.PORT||8080),'0.0.0.0');
