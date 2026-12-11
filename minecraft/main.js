(() => {
  "use strict";
  const canvas=document.getElementById("game"),ctx=canvas.getContext("2d");
  const overlay=document.getElementById("overlay"),startButton=document.getElementById("start-button");
  const statusEl=document.getElementById("status"),scoreEl=document.getElementById("score"),bestEl=document.getElementById("best");
  const craftPanel=document.getElementById("craft");
  const W=canvas.width,H=canvas.height,TILE=8,MAP=128,WW=MAP*TILE;
  const TITLE_INDEX=13; // see the asset manifest in minecraft/src/game.wat
  const TILE_ART={0:"water",1:"sand",2:"grass",3:"dirt",4:"tree",5:"stone"};
  const RECIPES=[
    {name:"WOOD AXE",cost:{0:5}},{name:"WOOD PICKAXE",cost:{0:5}},{name:"WOOD SWORD",cost:{0:5}},
    {name:"STONE PICKAXE",cost:{0:5,1:5}},{name:"STONE SWORD",cost:{0:5,1:5}}
  ];
  const INV_NAMES=["WOOD","ROCK","APPLE"];
  let api=null,art={},running=false,craftOpen=false,craftSel=0,best=0,lastTime=0,elapsed=0;
  const move={left:false,right:false,up:false,down:false};
  let toastTimer=0;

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
    const uri=[0,1,2,3,4,5,6,7,8,9,10,11,12,13].map(wasmAsset);
    const [grass,dirt,sand,water,tree,stone,player,zombie,axe,pick,sword,apple,heart]=await Promise.all(uri.slice(0,13).map(loadSvg));
    art={grass,dirt,sand,water,tree,stone,player,zombie,axe,pick,sword,apple,heart};
    const title=document.querySelector("h1 img");
    if(title)title.src=uri[TITLE_INDEX];
  }

  function fmt(sec){
    sec=Math.max(0,Math.floor(sec));
    return Math.floor(sec/60)+":"+String(sec%60).padStart(2,"0");
  }
  function readBest(){
    try{best=parseInt(localStorage.getItem("minecraft-best")||"0",10)||0;}catch(e){best=0;}
    bestEl.textContent=fmt(best);
  }
  function saveBest(){
    const s=Math.floor(api.get_score());
    if(s>best){best=s;try{localStorage.setItem("minecraft-best",String(best));}catch(e){}
      bestEl.textContent=fmt(best);}
  }
  function toast(msg){
    statusEl.textContent=msg;
    clearTimeout(toastTimer);
    toastTimer=setTimeout(()=>{statusEl.textContent="SURVIVE THE NIGHT · MINICRAFT-STYLE";},2600);
  }

  function resetGame(){api.reset();elapsed=0;closeCraft();}
  function setOverlay(title,copy,button){
    document.getElementById("overlay-title").textContent=title;
    document.getElementById("overlay-copy").textContent=copy;
    startButton.textContent=button;overlay.classList.remove("hidden");
  }
  function startGame(){
    if(!api)return;
    resetGame();running=true;overlay.classList.add("hidden");lastTime=performance.now();requestAnimationFrame(loop);
  }

  /* ---------- crafting UI ---------- */
  function refreshCraft(){
    for(let i=0;i<RECIPES.length;i++){
      const el=document.getElementById("recipe-"+i);
      if(!el)continue;
      const owned=i===0?api.get_tool(0)>0:i===1?api.get_tool(1)>=1:i===2?api.get_tool(2)>=1:i===3?api.get_tool(1)===2:api.get_tool(2)===2;
      el.classList.toggle("owned",owned);
      el.classList.toggle("sel",i===craftSel);
    }
  }
  function openCraft(){
    if(!running)return;
    move.left=move.right=move.up=move.down=false; // no walking while benching
    craftOpen=true;craftPanel.classList.remove("hidden");refreshCraft();
  }
  function closeCraft(){
    craftOpen=false;if(craftPanel)craftPanel.classList.add("hidden");
  }
  function craftMove(d){
    craftSel=(craftSel+d+RECIPES.length)%RECIPES.length;refreshCraft();
  }
  function craftDo(){
    const r=api.craft(craftSel);
    if(r===1){toast("CRAFTED "+RECIPES[craftSel].name+"!");refreshCraft();}
    else if(r===2)toast("ALREADY OWN IT");
    else toast("NEED MORE MATERIALS");
  }

  /* ---------- actions ---------- */
  function swing(){
    if(!running||craftOpen)return;
    const r=api.swing();
    if(r===3)toast("NEED A PICKAXE!");
    else if(r===4)toast("WON'T WORK WITH THAT!");
  }
  function eat(){
    if(!running||craftOpen)return;
    const r=api.use();
    if(r===1)toast("NOM! +2 HP");
    else if(r===0)toast("NO APPLES LEFT");
    else toast("YOU'RE FULL");
  }
  function selectTool(slot){
    if(!running)return;
    api.select(slot);
    const names=["HAND","AXE","PICKAXE","SWORD"];
    toast("EQUIPPED "+names[slot]);
  }

  /* ---------- render ---------- */
  function drawHeart(x,y,mode){ // mode2 full,1 half,0 empty
    if(mode<=0)return;
    ctx.fillStyle="#05080f";ctx.fillRect(x,y,6,6);
    if(mode===2)ctx.drawImage(art.heart,x,y,6,6);
    else ctx.drawImage(art.heart,0,0,3,6,x,y,3,6);
  }
  function render(){
    const px=api.get_px(),py=api.get_py();
    const cx=Math.round(Math.max(0,Math.min(px-W/2,WW-W)));
    const cy=Math.round(Math.max(0,Math.min(py-H/2,WW-H)));
    ctx.fillStyle="#0b1220";ctx.fillRect(0,0,W,H);
    // tiles
    const tx0=Math.floor(cx/TILE),tx1=Math.floor((cx+W)/TILE);
    const ty0=Math.floor(cy/TILE),ty1=Math.floor((cy+H)/TILE);
    for(let ty=ty0;ty<=ty1;ty++){
      for(let tx=tx0;tx<=tx1;tx++){
        const t=api.get_tile(tx,ty);
        const img=art[TILE_ART[t]];
        if(img)ctx.drawImage(img,tx*TILE-cx,ty*TILE-cy,TILE,TILE);
      }
    }
    // mining cracks on the break target
    const bx=api.get_bx(),bhp=api.get_break_hp();
    if(bx>=0&&bhp>0){
      const by=api.get_by(),t=api.get_tile(bx,by);
      const max=t===4?5:t===5?3:0;
      if(max>0){
        const dmg=max-bhp;
        ctx.fillStyle="rgba(5,8,15,.45)";
        for(let k=0;k<dmg;k++)
          ctx.fillRect(bx*TILE-cx+1+(k%3)*2,by*TILE-cy+1+Math.floor(k/3)*2,2,2);
      }
    }
    // zombies
    for(let i=0;i<6;i++){
      if(api.get_mob_hp(i)<=0)continue;
      const mx=Math.round(api.get_mob_x(i)),my=Math.round(api.get_mob_y(i));
      ctx.drawImage(art.zombie,mx-cx-4,my-cy-4,TILE,TILE);
    }
    // player, rotated by facing (sprite looks down)
    const dir=api.get_dir();
    ctx.save();
    ctx.translate(Math.round(px)-cx,Math.round(py)-cy);
    ctx.rotate(dir===0?0:dir===1?Math.PI/2:dir===2?Math.PI:-Math.PI/2);
    ctx.drawImage(art.player,-4,-4,TILE,TILE);
    ctx.restore();
    // night tint (the island sleeps)
    const t=api.get_time();
    let dark=0;
    if(t>=55&&t<60)dark=(t-55)/5*0.55;
    else if(t>=60&&t<115)dark=0.55;
    else if(t>=115)dark=Math.max(0,(120-t)/5*0.55);
    if(dark>0){ctx.fillStyle="rgba(8,12,40,"+dark.toFixed(3)+")";ctx.fillRect(0,0,W,H);}
    // hearts
    const hp=api.get_hp();
    for(let i=0;i<5;i++)
      drawHeart(4+i*7,4,hp>=(i+1)*2?2:hp===(i+1)*2-1?1:0);
    // resource counts, top-right
    ctx.fillStyle="rgba(5,8,15,.7)";ctx.fillRect(W-56,4,52,9);
    ctx.fillStyle="#eef5ff";ctx.font="6px monospace";
    ctx.fillText("W"+api.get_inv(0)+" R"+api.get_inv(1)+" A"+api.get_inv(2),W-53,11);
    // hotbar
    const sel=api.get_sel();
    const icons=[null,art.axe,art.pick,art.sword];
    const owned=[true,api.get_tool(0)>0,api.get_tool(1)>0,api.get_tool(2)>0];
    for(let i=0;i<4;i++){
      const x=4+i*14,y=H-14;
      ctx.fillStyle="#0d1626";ctx.fillRect(x,y,12,12);
      ctx.strokeStyle=i===sel?"#4fc357":"#50627a";ctx.lineWidth=1;
      ctx.strokeRect(x+.5,y+.5,11,11);
      if(icons[i]){
        ctx.globalAlpha=owned[i]?1:.3;
        ctx.drawImage(icons[i],x+2,y+2,8,8);
        ctx.globalAlpha=1;
      }else{
        ctx.fillStyle="#d8a37f";ctx.fillRect(x+4,y+4,4,4); // fist
      }
    }
  }

  /* ---------- loop ---------- */
  function loop(now){
    if(!running)return;
    const dt=Math.min((now-lastTime)/1000,.05);lastTime=now;elapsed+=dt;
    api.set_input(move.left?1:0,move.right?1:0,move.up?1:0,move.down?1:0);
    api.update(dt);
    scoreEl.textContent=fmt(api.get_score());
    if(!api.is_alive()){
      running=false;saveBest();
      setOverlay("You died!","Survived "+fmt(api.get_score())+" · best "+fmt(best)+". The night claimed you.","Try again");
      render();return;
    }
    render();
    requestAnimationFrame(loop);
  }

  /* ---------- input ---------- */
  window.addEventListener("keydown",e=>{
    if(e.ctrlKey||e.metaKey||e.altKey)return;
    const k=e.key;
    if([" ","ArrowUp","ArrowDown","ArrowLeft","ArrowRight"].includes(k))e.preventDefault();
    if(e.repeat)return;
    if(k==="ArrowLeft"||k==="a"||k==="A"){move.left=true;return;}
    if(k==="ArrowRight"||k==="d"||k==="D"){move.right=true;return;}
    if(k==="ArrowUp"||k==="w"||k==="W"){move.up=true;return;}
    if(k==="ArrowDown"||k==="s"||k==="S"){move.down=true;return;}
    if(k==="Enter"||k===" "){
      if(!running&&overlay.classList.contains("hidden")===false){startGame();return;}
      if(craftOpen){craftDo();return;}
      swing();return;
    }
    if(k==="c"||k==="C"){
      if(!running)return;
      if(craftOpen)closeCraft();else openCraft();
      return;
    }
    if(k==="Escape"){closeCraft();return;}
    if(craftOpen){
      if(k==="ArrowUp"||k==="w"||k==="W"){craftMove(-1);return;}
      if(k==="ArrowDown"||k==="s"||k==="S"){craftMove(1);return;}
      return;
    }
    if(k==="e"||k==="E"){eat();return;}
    if(k==="1"){selectTool(0);return;}
    if(k==="2"){selectTool(1);return;}
    if(k==="3"){selectTool(2);return;}
    if(k==="4"){selectTool(3);return;}
  });
  window.addEventListener("keyup",e=>{
    const k=e.key;
    if(k==="ArrowLeft"||k==="a"||k==="A")move.left=false;
    if(k==="ArrowRight"||k==="d"||k==="D")move.right=false;
    if(k==="ArrowUp"||k==="w"||k==="W")move.up=false;
    if(k==="ArrowDown"||k==="s"||k==="S")move.down=false;
  });
  canvas.addEventListener("click",()=>{
    if(!running)return;
    if(craftOpen){closeCraft();return;}
    swing();
  });
  canvas.addEventListener("touchstart",e=>{
    e.preventDefault();
    if(!running)return;
    if(craftOpen){closeCraft();return;}
    swing();
  },{passive:false});
  startButton.addEventListener("click",startGame);

  /* ---------- boot ---------- */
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
      setOverlay("Ready to mine?","Punch trees for wood, craft tools, mine rock — and survive the zombies that rise at night.","Start digging");
    }catch(error){
      console.error(error);statusEl.textContent="Game could not load";
      setOverlay("Unable to start",error.message,"Reload game");startButton.onclick=()=>location.reload();
    }
  }
  boot();
})();
