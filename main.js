(() => {
  "use strict";
  const canvas=document.getElementById("game"),ctx=canvas.getContext("2d");
  const overlay=document.getElementById("overlay"),startButton=document.getElementById("start-button");
  const status=document.getElementById("status"),coinCount=document.getElementById("coin-count"),scoreLabel=document.getElementById("score");
  const W=canvas.width,H=canvas.height,PLAYER_W=30,PLAYER_H=38,keys=new Set();
  const platforms=[
    {x:0,y:440,w:420,h:100},{x:490,y:390,w:190,h:24},{x:740,y:335,w:180,h:24},
    {x:1010,y:405,w:210,h:24},{x:1320,y:350,w:190,h:24},{x:1600,y:430,w:430,h:100},
    {x:1780,y:345,w:150,h:22},{x:2070,y:390,w:210,h:24},{x:2380,y:330,w:190,h:24},{x:2670,y:430,w:500,h:100}
  ];
  const coinSpots=[[170,400],[550,350],[800,295],[1090,365],[1380,310],[1820,305],[2140,350],[2440,290],[2810,390]];
  const clamp=(v,min,max)=>Math.max(min,Math.min(max,v));
  let art={},coins=[],api=null,running=false,camera=0,score=0,lastTime=0,elapsed=0,facing=1;
  const goalX=3030;
  const TITLE_INDEX=5; // see the asset manifest in src/game.wat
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
    const [player,coin,tiles,background,flag]=await Promise.all(uri.slice(0,5).map(loadSvg));
    art={player,coin,tiles,background,flag};
    const title=document.querySelector("h1 img");
    if(title)title.src=uri[TITLE_INDEX];
  }
  function resetGame(){
    api.reset();camera=0;score=0;elapsed=0;
    coins=coinSpots.map(([x,y])=>({x,y,taken:false}));
    coinCount.textContent="0";scoreLabel.textContent="0000";
  }
  function setOverlay(title,copy,button){
    document.getElementById("overlay-title").textContent=title;
    document.getElementById("overlay-copy").textContent=copy;
    startButton.textContent=button;overlay.classList.remove("hidden");
  }
  function startGame(){
    if(!api)return;
    resetGame();running=true;overlay.classList.add("hidden");lastTime=performance.now();requestAnimationFrame(loop);
  }
  function input(){
    if(!api)return;
    api.set_input(keys.has("ArrowLeft")||keys.has("a")||keys.has("A")?1:0,keys.has("ArrowRight")||keys.has("d")||keys.has("D")?1:0);
  }
  window.addEventListener("keydown",e=>{
    if(["ArrowLeft","ArrowRight","ArrowUp"," "].includes(e.key))e.preventDefault();
    keys.add(e.key);
    if(api&&(e.key===" "||e.key==="ArrowUp"||e.key==="w"||e.key==="W")&&running)api.jump();
    if((e.key==="Enter"||e.key===" ")&&!running&&api&&!overlay.classList.contains("hidden"))startGame();
    input();
  });
  window.addEventListener("keyup",e=>{keys.delete(e.key);input();});
  window.addEventListener("blur",()=>{keys.clear();input();});
  startButton.addEventListener("click",startGame);
  function drawBackground(){
    const sky=ctx.createLinearGradient(0,0,0,H);sky.addColorStop(0,"#62b9eb");sky.addColorStop(1,"#d6f3d8");
    ctx.fillStyle=sky;ctx.fillRect(0,0,W,H);
    const offset=(camera*.18)%W;
    ctx.drawImage(art.background,-offset,0,W,H);
    ctx.drawImage(art.background,W-offset,0,W,H);
  }
  function drawPlatform(p){
    const x=Math.round(p.x-camera);if(x+p.w<0||x>W)return;
    for(let yy=p.y;yy<p.y+p.h;yy+=32){
      for(let xx=0;xx<p.w;xx+=64)ctx.drawImage(art.tiles,x+xx,yy,Math.min(64,p.w-xx),Math.min(32,p.y+p.h-yy));
    }
  }
  function drawPlayer(x,y){
    const px=Math.round(x-camera),py=Math.round(y);
    const spriteW=42,spriteH=56,spriteX=px-6,spriteY=py-18;
    ctx.save();
    if(facing<0){ctx.translate(px+PLAYER_W/2,0);ctx.scale(-1,1);ctx.drawImage(art.player,-spriteW/2,spriteY,spriteW,spriteH);}
    else ctx.drawImage(art.player,spriteX,spriteY,spriteW,spriteH);
    ctx.restore();
  }
  function drawCoin(c){
    const bob=Math.sin(elapsed*5+c.x*.03)*4,x=c.x-camera,y=c.y+bob;
    ctx.save();ctx.translate(x,y);ctx.rotate(Math.sin(elapsed*2+c.x)*.12);ctx.drawImage(art.coin,-14,-17,28,34);ctx.restore();
  }
  function drawGoal(){ctx.drawImage(art.flag,goalX-camera-25,270,82,170);}
  function render(x,y){
    drawBackground();platforms.forEach(drawPlatform);coins.filter(c=>!c.taken).forEach(drawCoin);
    drawGoal();drawPlayer(x,y);
    ctx.fillStyle="#17334a";ctx.font="900 13px system-ui";ctx.fillText("GREENLIGHT VALLEY",18,26);
  }
  function loop(now){
    if(!running)return;
    const dt=Math.min((now-lastTime)/1000,.033);lastTime=now;elapsed+=dt;api.update(dt);
    let x=api.get_x(),y=api.get_y(),oldY=y-api.get_vy()*dt;
    if(api.get_vy()>=0){
      for(const p of platforms){
        if(x+PLAYER_W>p.x&&x<p.x+p.w&&oldY+PLAYER_H<=p.y+5&&y+PLAYER_H>=p.y){api.land(p.y-PLAYER_H);y=api.get_y();break;}
      }
    }
    if(y>H+150){running=false;setOverlay("Back to the trail","You slipped off the path. Give it another try!","Try again");render(x,y);return;}
    if(x<0){api.set_x(0);x=0;}
    for(const c of coins){
      if(!c.taken&&Math.abs(x+PLAYER_W/2-c.x)<23&&Math.abs(y+PLAYER_H/2-c.y)<28){
        c.taken=true;score+=100;coinCount.textContent=String(coins.filter(v=>v.taken).length);scoreLabel.textContent=String(score).padStart(4,"0");
      }
    }
    if(x>goalX+50){running=false;setOverlay("Valley conquered!","You reached the flag and collected "+score+" points.","Play again");}
    facing=api.get_vx()<0?-1:api.get_vx()>0?1:facing;
    camera=clamp(x-W*.36,0,goalX-W*.55);render(x,y);
    if(running)requestAnimationFrame(loop);
  }
  async function boot(){
    try{
      let result;
      try{
        if(window.__WASM__){
          result=await WebAssembly.instantiate(Uint8Array.from(atob(window.__WASM__),ch=>ch.charCodeAt(0)),{});
          status.textContent="SVG art loaded · embedded WebAssembly binary";
        }else{
          const wasmResponse=await fetch("src/game.wasm");
          if(!wasmResponse.ok)throw new Error("Precompiled WASM unavailable ("+wasmResponse.status+").");
          result=await WebAssembly.instantiate(await wasmResponse.arrayBuffer(),{});
          status.textContent="SVG art loaded · precompiled WebAssembly loaded";
        }
      }catch(wasmError){
        if(typeof WabtModule!=="function")throw new Error("Could not load src/game.wasm and the WAT fallback compiler is unavailable: "+wasmError.message);
        const wabt=await WabtModule(),watResponse=await fetch("src/game.wat");
        if(!watResponse.ok)throw new Error("Could not load src/game.wat ("+watResponse.status+").");
        const parsed=wabt.parseWat("game.wat",await watResponse.text(),{});
        const binary=parsed.toBinary({log:false,write_debug_names:true});
        result=await WebAssembly.instantiate(binary.buffer,{});
        status.textContent="SVG art loaded · WAT fallback compiled in browser";
      }
      api=result.instance.exports;
      await loadArt();
      resetGame();render(api.get_x(),api.get_y());
      setOverlay("Welcome to Greenlight Valley","Explore the valley, grab every coin, and find the finish flag.","Start adventure");
    }catch(error){
      console.error(error);status.textContent="Game could not load";
      setOverlay("Unable to start",error.message,"Reload game");startButton.onclick=()=>location.reload();
    }
  }
  boot();
})();
