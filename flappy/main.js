(() => {
  "use strict";
  const canvas=document.getElementById("game"),ctx=canvas.getContext("2d");
  const overlay=document.getElementById("overlay"),startButton=document.getElementById("start-button");
  const statusEl=document.getElementById("status"),scoreEl=document.getElementById("score"),bestEl=document.getElementById("best");
  const W=canvas.width,H=canvas.height,GROUND_Y=468,PIPE_W=76,PIPE_GAP=160;
  const BIRD_W=38,BIRD_H=30,SPRITE_W=48,SPRITE_H=36;
  const TITLE_INDEX=4; // see the asset manifest in flappy/src/game.wat
  const clamp=(v,min,max)=>Math.max(min,Math.min(max,v));
  let art={},api=null,running=false,score=0,best=0,lastTime=0;
  function loadSvg(path){return new Promise((resolve,reject)=>{const img=new Image();img.onload=()=>resolve(img);img.onerror=()=>reject(new Error("Could not load "+path));img.src=path;});}
  // Art rides inside the wasm module's linear memory (tools/embed_assets.py).
  function wasmAsset(i){
    if(!api||typeof api.get_asset_ptr!=="function")throw new Error("WebAssembly module exposes no embedded art");
    const ptr=api.get_asset_ptr(i),len=api.get_asset_len(i);
    if(!len)throw new Error("Embedded art missing — run python3 tools/embed_assets.py");
    const bytes=new Uint8Array(api.memory.buffer,ptr,len);
    return "data:image/svg+xml;charset=utf-8,"+encodeURIComponent(new TextDecoder().decode(bytes));
  }
  async function loadArt(){
    const uri=[0,1,2,3,4].map(wasmAsset);
    const [bird,pipe]=await Promise.all([loadSvg(uri[0]),loadSvg(uri[1])]);
    const [tiles,background]=await Promise.all([loadSvg(uri[2]),loadSvg(uri[3])]);
    art={bird,pipe,background,tiles};
    const title=document.querySelector("h1 img");
    if(title)title.src=uri[TITLE_INDEX];
  }
  function readBest(){
    try{best=parseInt(localStorage.getItem("flappy-best")||"0",10)||0;}catch(e){best=0;}
    bestEl.textContent=String(best);
  }
  function saveBest(){
    if(score>best){best=score;try{localStorage.setItem("flappy-best",String(best));}catch(e){}
      bestEl.textContent=String(best);}
  }
  function resetGame(){api.reset();score=0;scoreEl.textContent="0";}
  function setOverlay(title,copy,button){
    document.getElementById("overlay-title").textContent=title;
    document.getElementById("overlay-copy").textContent=copy;
    startButton.textContent=button;overlay.classList.remove("hidden");
  }
  function startGame(){
    if(!api)return;
    resetGame();running=true;overlay.classList.add("hidden");lastTime=performance.now();requestAnimationFrame(loop);
  }
  function act(){
    if(!api)return;
    if(running)api.flap();
    else if(!overlay.classList.contains("hidden"))startGame();
  }
  window.addEventListener("keydown",e=>{
    if(e.ctrlKey||e.metaKey||e.altKey)return;
    if([" ","ArrowUp","ArrowDown","w","W"].includes(e.key))e.preventDefault();
    if(e.repeat)return;
    if([" ","ArrowUp","Enter","w","W"].includes(e.key))act();
  });
  canvas.addEventListener("click",act);
  canvas.addEventListener("touchstart",e=>{e.preventDefault();act();},{passive:false});
  startButton.addEventListener("click",startGame);
  function drawBackground(){
    const sky=ctx.createLinearGradient(0,0,0,H);sky.addColorStop(0,"#5fb8ec");sky.addColorStop(1,"#d9f2dd");
    ctx.fillStyle=sky;ctx.fillRect(0,0,W,H);
    const offset=(api.get_scroll()*.15)%W;
    ctx.drawImage(art.background,-offset,0,W,H);
    ctx.drawImage(art.background,W-offset,0,W,H);
  }
  function drawPipes(){
    for(let i=0;i<3;i++){
      const x=Math.round(api.get_pipe_x(i));
      if(x>W||x+PIPE_W<0)continue;
      const gapTop=Math.round(api.get_gap_y(i));
      // upper pipe: the cap belongs at the gap, so flip it vertically
      ctx.save();
      ctx.translate(x,gapTop);
      ctx.scale(1,-1);
      ctx.drawImage(art.pipe,0,0,PIPE_W,gapTop,0,0,PIPE_W,gapTop);
      ctx.restore();
      // lower pipe: cap already sits at its top edge
      const botY=gapTop+PIPE_GAP,botH=GROUND_Y-botY;
      if(botH>0)ctx.drawImage(art.pipe,0,0,PIPE_W,botH,x,botY,PIPE_W,botH);
    }
  }
  function drawGround(){
    const offset=(api.get_scroll()%64)-64;
    for(let yy=GROUND_Y;yy<H;yy+=32)
      for(let xx=offset;xx<W;xx+=64)
        ctx.drawImage(art.tiles,xx,yy,64,Math.min(32,H-yy));
  }
  function drawBird(){
    const x=api.get_x(),y=api.get_y();
    const angle=clamp(api.get_vy()/700,-0.6,1)*.55;
    ctx.save();
    ctx.translate(x+BIRD_W/2,y+BIRD_H/2);
    ctx.rotate(angle);
    ctx.drawImage(art.bird,-SPRITE_W/2,-SPRITE_H/2,SPRITE_W,SPRITE_H);
    ctx.restore();
  }
  function drawScore(){
    ctx.save();
    ctx.font="900 64px system-ui";ctx.textAlign="center";
    ctx.lineWidth=8;ctx.strokeStyle="#17334a";
    ctx.strokeText(String(score),W/2,96);
    ctx.fillStyle="#ffffff";ctx.fillText(String(score),W/2,96);
    ctx.restore();
    ctx.fillStyle="#17334a";ctx.font="900 13px system-ui";ctx.fillText("COPPER CANYON",18,26);
  }
  function render(){drawBackground();drawPipes();drawGround();drawBird();drawScore();}
  function loop(now){
    if(!running)return;
    const dt=Math.min((now-lastTime)/1000,.033);lastTime=now;
    api.update(dt);
    score=api.get_score();scoreEl.textContent=String(score);
    if(api.is_dead()){
      running=false;saveBest();
      if(api.get_y()+BIRD_H>=GROUND_Y-1)setOverlay("Mind the floor!","You scored "+score+" · best "+best+". Give it another flap!","Fly again");
      else setOverlay("You clipped a pipe!","You scored "+score+" · best "+best+". Mind the gap and try again!","Fly again");
      render();return;
    }
    render();
    requestAnimationFrame(loop);
  }
  async function boot(){
    try{
      let result;
      try{
        if(window.__WASM__){
          result=await WebAssembly.instantiate(Uint8Array.from(atob(window.__WASM__),ch=>ch.charCodeAt(0)),{});
          statusEl.textContent="SVG art loaded · embedded WebAssembly binary";
        }else{
          const wasmResponse=await fetch("src/game.wasm");
          if(!wasmResponse.ok)throw new Error("Precompiled WASM unavailable ("+wasmResponse.status+").");
          result=await WebAssembly.instantiate(await wasmResponse.arrayBuffer(),{});
          statusEl.textContent="SVG art loaded · precompiled WebAssembly loaded";
        }
      }catch(wasmError){
        if(typeof WabtModule!=="function")throw new Error("Could not load src/game.wasm and the WAT fallback compiler is unavailable: "+wasmError.message);
        const wabt=await WabtModule(),watResponse=await fetch("src/game.wat");
        if(!watResponse.ok)throw new Error("Could not load src/game.wat ("+watResponse.status+").");
        const parsed=wabt.parseWat("game.wat",await watResponse.text(),{});
        const binary=parsed.toBinary({log:false,write_debug_names:true});
        result=await WebAssembly.instantiate(binary.buffer,{});
        statusEl.textContent="SVG art loaded · WAT fallback compiled in browser";
      }
      api=result.instance.exports;
      await loadArt();
      resetGame();readBest();render();
      setOverlay("Ready to fly?","Tap Space, click, or tap the screen to flap. Don't clip the pipes!","Start flight");
    }catch(error){
      console.error(error);statusEl.textContent="Game could not load";
      setOverlay("Unable to start",error.message,"Reload game");startButton.onclick=()=>location.reload();
    }
  }
  boot();
})();
