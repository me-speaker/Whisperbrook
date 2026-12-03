import { defineConfig, loadEnv } from 'vite';
import { modelRoutes } from './web/gemini.mjs';
export default defineConfig(({mode})=>{
  const route=modelRoutes({...loadEnv(mode,process.cwd(),''),...process.env});
  return {
    base:'./',
    server:{host:'0.0.0.0',port:3000,strictPort:true},
    plugins:[{name:'whisperbrook-model-service',configureServer(server){server.middlewares.use(route);},configurePreviewServer(server){server.middlewares.use(route);}}],
    build:{assetsInlineLimit:0,rollupOptions:{output:{manualChunks:{phaser:['phaser']}}},chunkSizeWarningLimit:1550},
  };
});
