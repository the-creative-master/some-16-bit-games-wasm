(() => {
  "use strict";
  const canvas=document.getElementById("game"),ctx=canvas.getContext("2d");
  const overlay=document.getElementById("overlay"),startButton=document.getElementById("start-button");
  const statusEl=document.getElementById("status"),scoreEl=document.getElementById("score"),bestEl=document.getElementById("best");
  const W=canvas.width,H=canvas.height,CELL=32,COLS=28,ROWS=15,BOARD_X=32,BOARD_Y=44;
  const DIRS={ArrowUp:0,w:0,W:0,ArrowRight:1,d:1,D:1,ArrowDown:2,s:2,S:2,ArrowLeft:3,a:3,A:3};
  const TITLE_INDEX=5; // see the asset manifest in snake/src/game.wat
  const clamp=(v,min,max)=>Math.max(min,Math.min(max,v));
  let art={},api=null,running=false,score=0,best=0,lastTime=0,elapsed=0;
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
    const uri=[0,1,2,3,4,5].map(wasmAsset);
    const [segment,head,apple]=await Promise.all([loadSvg(uri[0]),loadSvg(uri[1]),loadSvg(uri[2])]);
    const [tiles,background]=await Promise.all([loadSvg(uri[3]),loadSvg(uri[4])]);
    art={segment,head,apple,background,tiles};
    const title=document.querySelector("h1 img");
    if(title)title.src=uri[TITLE_INDEX];
  }
  function readBest(){
    try{best=parseInt(localStorage.getItem("snake-best")||"0",10)||0;}catch(e){best=0;}
    bestEl.textContent=String(best);
  }
  function saveBest(){
    if(score>best){best=score;try{localStorage.setItem("snake-best",String(best));}catch(e){}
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
  function turn(dir){
    if(dir===undefined||!api||!running)return;
    api.turn(dir);
  }
  function startOrTurn(dir){
    if(!api)return;
    if(running)turn(dir);
    else if(!overlay.classList.contains("hidden")){startGame();if(dir!==undefined)turn(dir);}
  }
  window.addEventListener("keydown",e=>{
    if(e.ctrlKey||e.metaKey||e.altKey)return;
    if([" ","ArrowUp","ArrowDown","ArrowLeft","ArrowRight"].includes(e.key))e.preventDefault();
    if(e.repeat)return;
    if(e.key in DIRS){startOrTurn(DIRS[e.key]);return;}
    if((e.key==="Enter"||e.key===" ")&&!running&&!overlay.classList.contains("hidden"))startGame();
  });
  // touch: tap to start, swipe to steer
  let touchX=null,touchY=null;
  canvas.addEventListener("touchstart",e=>{
    const t=e.touches[0];touchX=t.clientX;touchY=t.clientY;
    if(!running)startOrTurn();
    e.preventDefault();
  },{passive:false});
  canvas.addEventListener("touchend",e=>{
    if(touchX===null||!running)return;
    const t=e.changedTouches[0],dx=t.clientX-touchX,dy=t.clientY-touchY;
    if(Math.max(Math.abs(dx),Math.abs(dy))>18)
      turn(Math.abs(dx)>Math.abs(dy)?(dx>0?1:3):(dy>0?2:0));
    touchX=touchY=null;
    e.preventDefault();
  },{passive:false});
  startButton.addEventListener("click",startGame);
  function drawBackground(){
    const sky=ctx.createLinearGradient(0,0,0,H);sky.addColorStop(0,"#5fb8ec");sky.addColorStop(1,"#d9f2dd");
    ctx.fillStyle=sky;ctx.fillRect(0,0,W,H);
    ctx.drawImage(art.background,0,0,W,H);
  }
  function drawBoard(){
    for(let r=0;r<ROWS;r++)
      for(let c=0;c<COLS;c+=2)
        ctx.drawImage(art.tiles,BOARD_X+c*CELL,BOARD_Y+r*CELL,CELL*2,CELL);
    // faint cell grid
    ctx.save();
    ctx.strokeStyle="rgba(5,8,15,.10)";ctx.lineWidth=1;ctx.beginPath();
    for(let x=1;x<COLS;x++){ctx.moveTo(BOARD_X+x*CELL+.5,BOARD_Y);ctx.lineTo(BOARD_X+x*CELL+.5,BOARD_Y+ROWS*CELL);}
    for(let y=1;y<ROWS;y++){ctx.moveTo(BOARD_X,BOARD_Y+y*CELL+.5);ctx.lineTo(BOARD_X+COLS*CELL,BOARD_Y+y*CELL+.5);}
    ctx.stroke();
    // chunky hedge frame
    ctx.strokeStyle="#05080f";ctx.lineWidth=6;
    ctx.strokeRect(BOARD_X-3,BOARD_Y-3,COLS*CELL+6,ROWS*CELL+6);
    ctx.restore();
  }
  function drawFood(){
    const f=api.get_food(),fx=f&255,fy=(f>>8)&255;
    const cx=BOARD_X+fx*CELL+CELL/2,cy=BOARD_Y+fy*CELL+CELL/2;
    const bob=Math.sin(elapsed*5)*3,tilt=Math.sin(elapsed*2.2)*.1;
    ctx.save();ctx.translate(cx,cy+bob);ctx.rotate(tilt);
    ctx.drawImage(art.apple,-14,-15,28,30);
    ctx.restore();
  }
  function drawSnake(){
    const n=api.get_length();
    for(let i=0;i<n-1;i++){
      const c=api.get_segment(i);
      ctx.drawImage(art.segment,BOARD_X+(c&255)*CELL,BOARD_Y+((c>>8)&255)*CELL,CELL,CELL);
    }
    const h=api.get_segment(n-1),d=api.get_dir();
    const cx=BOARD_X+(h&255)*CELL+CELL/2,cy=BOARD_Y+((h>>8)&255)*CELL+CELL/2;
    const angle=d===0?-Math.PI/2:d===1?0:d===2?Math.PI/2:Math.PI;
    ctx.save();ctx.translate(cx,cy);ctx.rotate(angle);
    ctx.drawImage(art.head,-CELL/2,-CELL/2,CELL,CELL);
    ctx.restore();
  }
  function drawLabel(){
    ctx.fillStyle="#17334a";ctx.font="900 13px system-ui";ctx.fillText("APPLE ORCHARD",18,26);
  }
  function render(){drawBackground();drawBoard();drawFood();drawSnake();drawLabel();}
  function loop(now){
    if(!running)return;
    const dt=Math.min((now-lastTime)/1000,.033);lastTime=now;elapsed+=dt;
    api.update(dt);
    score=api.get_score();scoreEl.textContent=String(score);
    if(!api.is_alive()){
      running=false;saveBest();
      if(api.is_won())setOverlay("Orchard cleared!","You ate every apple — score "+score+" · best "+best+".","Play again");
      else{
        const h=api.get_segment(api.get_length()-1),hx=h&255,hy=(h>>8)&255;
        if(hx===0||hx===COLS-1||hy===0||hy===ROWS-1)setOverlay("Mind the hedge!","You scored "+score+" · best "+best+". Try again!","Try again");
        else setOverlay("Don't bite yourself!","You scored "+score+" · best "+best+". Try again!","Try again");
      }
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
      setOverlay("Ready to slither?","Eat the apples — mind the hedge and your own tail. Arrow keys or WASD to steer.","Start snake");
    }catch(error){
      console.error(error);statusEl.textContent="Game could not load";
      setOverlay("Unable to start",error.message,"Reload game");startButton.onclick=()=>location.reload();
    }
  }
  boot();
})();
