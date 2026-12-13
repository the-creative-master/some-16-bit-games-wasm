#!/usr/bin/env node
/** Behaviour test for flappy/src/game.wasm (plain Node, no dependencies). */
const fs=require("fs");
const path=require("path");
const wasmPath=path.join(__dirname,"..","flappy","src","game.wasm");
(async()=>{
  const {instance}=await WebAssembly.instantiate(fs.readFileSync(wasmPath),{});
  const api=instance.exports;
  let failed=0;
  const assert=(c,m)=>{if(!c){console.error("  FAIL:",m);failed++;}else console.log("  ok",m);};
  console.log("testing flappy/src/game.wasm");
  api.reset();
  assert(api.is_dead()===0,"reset starts alive");
  assert(api.get_score()===0,"reset score 0");
  assert(Math.abs(api.get_pipe_x(0)-1100)<1e-6,"pipe0 starts at 1100");
  assert(Math.abs(api.get_pipe_x(1)-1420)<1e-6,"pipe1 at 1420");
  assert(Math.abs(api.get_pipe_x(2)-1740)<1e-6,"pipe2 at 1740");
  for(let i=0;i<3;i++){const g=api.get_gap_y(i);assert(g>=70&&g<=238,`gap ${i} in range (${g})`);}
  api.flap();
  assert(api.get_vy()<0,"flap gives upward velocity");
  const x0=api.get_pipe_x(0);
  for(let i=0;i<60;i++)api.update(1/60);
  assert(api.get_pipe_x(0)<x0,"pipes scroll left");
  assert(api.get_scroll()>0,"scroll accumulates");
  api.reset();
  let frames=0; while(api.is_dead()===0&&frames<600){api.update(1/60);frames++;}
  assert(api.is_dead()===1,`bird dies without flapping (${frames} frames)`);
  assert(Math.abs(api.get_y()-438)<1e-4,`rests on ground (y=${api.get_y()})`);
  api.reset();
  for(let i=0;i<120;i++){api.flap();api.update(1/60);}
  assert(api.get_y()>=0,`ceiling clamped (y=${api.get_y()})`);
  assert(api.is_dead()===0,"ceiling is not lethal");
  api.reset(); while(api.is_dead()===0)api.update(1/60);
  const vd=api.get_vy(); api.flap();
  assert(api.get_vy()===vd,"flap ignored after death");
  // bot: steer toward the gap centre; must survive and score
  api.reset();
  const BIRD_X=api.get_x(), BIRD_W=38, BIRD_H=30;
  let botFrames=0;
  while(api.is_dead()===0&&botFrames<60*25){
    const cy=api.get_y()+BIRD_H/2;
    let best=null;
    for(let i=0;i<3;i++){
      const px=api.get_pipe_x(i);
      if(px+76>BIRD_X){ if(!best||px<best.px) best={px,gap:api.get_gap_y(i)}; }
    }
    if(best){ const gc=best.gap+80; if(cy>gc+6&&api.get_vy()>-120) api.flap(); }
    api.update(1/60); botFrames++;
  }
  assert(api.is_dead()===0,`bot survived (${botFrames} frames)`);
  assert(api.get_score()>=3,`bot scored ${api.get_score()} (>=3)`);
  console.log("  info: final score "+api.get_score()+", scroll "+api.get_scroll().toFixed(0)+"px");
  if(failed){console.error(failed+" check(s) failed");process.exit(1);}
  console.log("all checks passed");
})().catch(e=>{console.error(e);process.exit(1);});
