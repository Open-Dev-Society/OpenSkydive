;(() => {
const $=id=>document.getElementById(id)
const game=new Chess(), bridge=window.webkit?.messageHandlers?.practice
const send=(op,params={})=>bridge ? bridge.postMessage({op,...params}) : Promise.resolve(offline(op,params))
function offline(op,v){
  if(op==="init")return {name:"",memory:localStorage.getItem("skydive-lines")||"{}"}
  if(op==="save")localStorage.setItem("skydive-lines",v.memory)
}
const shapes={
 p:'<path d="M13 37v-3q1-6 7-9v-3a7 7 0 1 1 8 0v3q6 3 7 9v3Z"/>',
 r:'<path d="M11 9h6v6h4V9h6v6h4V9h6v12l-5 4v8l3 4H13l3-4v-8l-5-4Z"/><path d="M12 21h24M16 25h16M16 33h16"/>',
 b:'<circle cx="24" cy="8" r="3"/><path d="M12 37q8-8 5-12Q9 18 24 10q15 9 7 15-3 4 5 12ZM17 26h14M24 19l5-5M16 32h16"/>',
 n:'<path d="M11 37q1-6 9-10 6-4 5-9l-6 6-6 4-5-4 9-13 2-5 5 4q14 3 13 27ZM18 16h1M12 23l1-1"/>',
 q:'<path d="M13 37 8 14l10 8 6-13 6 13 10-8-5 23Z"/><path d="M13 31q11-4 22 0M14 35q10-3 20 0"/><circle cx="8" cy="13" r="3"/><circle cx="24" cy="9" r="3"/><circle cx="40" cy="13" r="3"/>',
 k:'<path d="M24 4v10M19 8h10M13 37l-2-8Q3 13 20 18q4-10 8 0 17-5 9 11l-2 8Z"/><path d="M20 18q4 3 4 9 0-6 4-9M12 30q12-5 24 0M13 34q11-4 22 0"/>'
}
function icon(piece){
 const white=piece.color==='w'
 return '<svg viewBox="0 0 48 48" aria-hidden="true" stroke-linejoin="round" stroke-linecap="round" stroke-width="1.9" fill="'+(white?'#fffdf3':'#22292c')+'" stroke="#1b2425">'+shapes[piece.type]+'<path d="M11 37h26l2 5H9Z"/>'+(white?'':'<path d="M14 37h20" stroke="#9faaa8" stroke-width="1.2"/>')+'</svg>'
}
let memory={},selected='',busy=false,epoch=0,profile='',trail=[],confirmed=false
const keyOf=fen=>fen.split(" ").slice(0,4).join(" ")
const key=()=>keyOf(game.fen())
const side=()=>$('side').value,mode=()=>$('mode').value
const yours=()=>mode()==='teach'||game.turn()===side()
const color=c=>c==='w'?'White':'Black'
const names={p:'pawn',k:'king',q:'queen',b:'bishop',n:'knight',r:'rook'}
const wait=ms=>new Promise(r=>setTimeout(r,ms))
function render(note=''){
 $('arena').classList.toggle('flipped',side()==='b')
 $('near').textContent=color(side())
 $('far').textContent=color(side()==='w'?'b':'w')
 $('opponent').textContent=mode()==='teach'?'You':mode()==='ai'?profile:'OpenSkydive'
 $('modeInfo').textContent=mode()==='teach'?'Demonstrate moves for both sides, then remember this line.':mode()==='ai'?'Sends the position and legal moves to '+profile+' each turn. Provider charges may apply.':'Plays on this Mac. No account or matchmaking.'
 const ended=game.isGameOver(),moving=color(game.turn())
 $('turn').textContent=game.isCheckmate()?(game.turn()==='w'?'Black':'White')+' wins by checkmate':ended?'Draw':busy?'Thinking…':moving+' to move'+(game.inCheck()?' · Check':'')
 $('note').textContent=note || (trail.length?trail.at(-1).source+' played '+trail.at(-1).san+'.':'Select a piece and a destination.')
 $('play').disabled=$('entry').disabled=busy || ended || !yours()
 $('save').disabled=$('undo').disabled=!trail.length
 $('count').textContent=Object.keys(memory).length+' positions remembered'
 $('forget').disabled=!trail.some(t=>memory[t.key]===t.move)
 $('forget').textContent=confirmed?'Confirm forget':'Forget line'
 $('moves').replaceChildren()
 if(!trail.length)$('moves').innerHTML='<p>Your moves will appear here.</p>'
 for(let i=0;i<trail.length;i+=2){
   const row=document.createElement('div')
   for(const text of [i/2+1+'.',trail[i].san,trail[i+1]?.san||'']){
     const span=document.createElement('span');span.textContent=text;row.append(span)
   }
   $('moves').append(row)
 }
 $('moves').scrollTop=$('moves').scrollHeight
 const targets=selected?game.moves({square:selected,verbose:true}):[]
 const last=trail.at(-1)?.move||''
 const squares=side()==='w'?SQUARES:[...SQUARES].reverse()
 const board=$('board')
 board.replaceChildren()
 squares.forEach((s,i)=>{
   const el=document.createElement('button'),piece=game.get(s)
   el.className='sq'+((i+(i>>3))%2?' dark':'')+(s===selected?' chosen':last.includes(s)?' prev':'')
   el.dataset.square=s
   if(i%8===0)el.dataset.y=s[1]
   if(i>=56)el.dataset.x=s[0]
   el.setAttribute('aria-label',s+(piece?' '+color(piece.color)+' '+names[piece.type]:' empty'))
   if(piece)el.innerHTML=icon(piece)
   if(targets.some(m=>m.to===s))el.append(document.createElement('b'))
   el.onclick=()=>square(s)
   board.append(el)
 })
}
function square(s){
 if(!yours()||busy||game.isGameOver())return
 $('promote').hidden=true
 if(selected){
  const choices=game.moves({square:selected,verbose:true}).filter(m=>m.to===s)
  if(choices.length>1){
    $('promote').replaceChildren()
    for(const m of choices){
      const b=document.createElement('button');b.textContent=names[m.promotion];b.onclick=()=>play(m.lan)
      $('promote').append(b)
    }
    $('promote').hidden=false;return
  }
  if(choices.length)return play(choices[0].lan)
 }
 selected=game.get(s)?.color===game.turn()&&s!==selected?s:''
 render()
}
function apply(move,source){
 const position=key(),m=game.move(move)
 trail.push({key:position,san:m.san,move:m.lan,source})
 selected='';confirmed=false;$('entry').value='';$('promote').hidden=true
}
function play(m){
 if(!yours()||busy||game.isGameOver())return
 try{apply(m,'You')}catch{return render('Try a legal move such as '+game.moves()[0]+'.')}
 return advance()
}
function local(choices){
 const val={p:1,b:3,n:3,r:5,q:9,k:0}
 let best=-Infinity,pick
 for(const m of choices){
   const score0=(val[m.captured]||0)+(m.promotion?val[m.promotion]-1:0)
   game.move(m.lan)
   const unsafe=game.isAttacked(m.to,game.turn())
   const score=game.isCheckmate()?1000:score0-(unsafe?val[m.promotion||m.piece]*.91:0)
     + (game.isCheck()?.42:0) + (/[de][45]/.test(m.to)?.45:0)
     + (m.san.startsWith('O')?.7:0)+(/[nb]/.test(m.piece)?.19:0)+Math.random()*.26
   game.undo()
   if(score>best){best=score;pick=m.lan}
 }
 return pick
}
async function advance(){
 if(yours()||game.isGameOver()){render();return}
 const id=++epoch
 busy=true;render()
 await wait(310)
 if(id!==epoch)return
 const choices=game.moves({verbose:true}),moves=choices.map(m=>m.lan)
 let move=memory[key()],source='Memory'
 if(!moves.includes(move)){
   if(mode()==='ai'){
     try{move=await send('move',{fen:game.fen(),moves});source=profile}
     catch{move=null}
     if(id!==epoch)return
   }
   if(!moves.includes(move)){move=local(choices);source=mode()==='ai'?'Local fallback':'OpenSkydive'}
 }
 busy=false
 apply(move,source);render()
}
function interrupt(){
 epoch++
 if(busy)send('cancel')
 busy=false;confirmed=false;selected='';$('entry').value='';$('promote').hidden=true
}
function reset(){interrupt();game.reset();trail=[];return advance()}
$('reset').onclick=reset
$('side').onchange=reset
$('mode').onchange=()=>{interrupt();advance()}
$('form').onsubmit=e=>{e.preventDefault();play($('entry').value.trim())}
$('undo').onclick=()=>{
 interrupt()
 do{game.undo();trail.pop()}while(trail.length&&!yours())
 advance()
}
async function remember(remove=false){
 if(!trail.length)return
 const next={...memory}
 for(const t of trail){
  if(!remove)next[t.key]=t.move
  else if(next[t.key]===t.move)delete next[t.key]
 }
 try{
   await send('save',{memory:JSON.stringify(next)})
   memory=next;confirmed=false;render(remove?'Line forgotten.':'Saved on this Mac. Start a new game to try it.')
 }catch{render('Unable to save this line.')}
}
$('save').onclick=()=>remember()
$('forget').onclick=()=>{if(confirmed)return remember(true);confirmed=true;render('Click Confirm forget to remove matching moves.')}
async function check(){
 try{
  if($('board').children.length!==64)throw Error('board')
  $('mode').value='ai'
  await play('e4')
  if(trail[1]?.san!=='e5'||trail[1].source!=='Fixture')throw Error('profile')
  $('mode').value='teach';await reset()
  square('d2');square('d4');await play('d5');await remember()
  $('mode').value='local';await reset();await play('d4')
  if(trail[1]?.source!=='Memory'||trail[1]?.san!=='d5')throw Error('training')
  $('undo').click()
  if(trail.length)throw Error('undo')
  await play('e5');if(trail.length)throw Error('illegal')
  await play('e4');if(trail.length!==2)throw Error('local')
  await reset();$('mode').value='teach'
  for(const san of ['f3','e5','g4','Qh4#'])await play(san)
  if(!game.isCheckmate())throw Error('mate')
  memory={};$('mode').value='local';await reset()
  await wait(250)
  send('verified',{ok:true,message:'Passed board, personal AI fixture, memory replay, undo, legality, local response and checkmate.'})
 }catch(e){send('verified',{ok:false,message:String(e)+' '+e.stack})}
}
;(async()=>{
 const info=await send('init').catch(()=>({name:'',memory:'{}'}))
 profile=info.name;memory=JSON.parse(info.memory)
 if(profile){$('ai').hidden=false;$('ai').textContent=profile}
 render()
 if(info.test)check()
})()
})()
