'use strict';
(() => {
  const token=location.hash.slice(1);
  const headers={'Content-Type':'application/json','X-Twinpoint':token};
  let session='',attempt='',reply='';
  const request=(path,body,signal)=>fetch(path,{method:'POST',headers:{...headers,'X-Session':session,'X-Attempt':attempt},body:JSON.stringify(body),signal,cache:'no-store'});
  const initial=message=>window.receive({t:'initial',native:false,message});
  let controller=null,queue=[],sending=false;
  function leave(text){
    if(attempt&&!session)request('/cancel-pair',{}).catch(()=>{});
    attempt='';reply='';
    const old=controller;controller=null;queue=[];old?.abort();
    if(session){request('/leave',{}).catch(()=>{});session=''}
    initial(text);
  }
  async function getReply(current){
    if(current!==controller||session||!attempt)return;
    try{
      const res=await request('/pair',{},current.signal);
      if(current!==controller||session)return;
      if(res.status===200){
        const info=await res.json();
        if(current!==controller||session)return;
        reply=info.code;
        window.receive({t:'pairReply',expires:info.expires});
        return;
      }
      setTimeout(()=>getReply(current),650);
    }catch{}
  }
  async function copyReply(){
    if(!reply)return;
    const text=reply;
    try{
      await navigator.clipboard.writeText(text);
      if(text===reply)window.receive({t:'replyCopied'});
    }catch{
      if(text===reply)window.receive({t:'replyManual',code:text});
    }
  }
  async function join(info){
    if(controller)return;
    const current=controller=new AbortController();
    try {
      if(info.invite.startsWith('twinpoint3-')){
        attempt=Array.from(crypto.getRandomValues(new Uint8Array(16)),n=>n.toString(16).padStart(2,'0')).join('');
        setTimeout(()=>getReply(current),700);
      }
      const res=await request('/join',{...info,attempt},current.signal);
      if(!res.ok){ const why=await res.text(); if(current===controller)leave(why);return }
      const id=await res.text();
      if(current!==controller)return;
      session=id;attempt='';reply='';
      let admitted=false;
      while(current===controller){
        const update=await request('/read',{},current.signal);
        if(!update.ok)break;
        const messages=await update.json();
        if(current!==controller)break;
        for(const m of messages){
          if(m.t==='self')admitted=true;
          window.receive(m);
        }
      }
      if(current===controller)leave(admitted?'The session ended or the host disconnected.':'Check the invite or ask the host to admit you.');
    }catch(e){if(current===controller)leave('Connection lost. Relaunch the guest app and check your invitation.')}
  }
  async function flush(){
    if(sending||!queue.length||!controller)return;
    const current=controller;
    sending=true;
    try{
      while(queue.length&&controller===current){
        const batch=queue.splice(0,24);
        const res=await request('/events',batch,current.signal);
        if(!res.ok)throw Error('closed');
      }
    }catch{if(current===controller)leave('The room connection closed.')}
    finally{sending=false;if(queue.length)flush()}
  }
  window.sendPacket=m=>{
    if(m.t==='ready'){
      initial('');
      const quit=document.createElement('button');
      quit.className='secondary';quit.textContent='Quit guest app';
      quit.style.cssText='width:100%;margin:4px 0';
      quit.onclick=async()=>{try{await request('/quit',{})}finally{document.body.replaceChildren();document.body.style.padding='48px';document.body.textContent='Twinpoint has stopped. You can close this tab.'}};
      document.getElementById('demo').after(quit);
      const ping=()=>request('/ping',{}).then(r=>{if(!r.ok)throw Error()}).catch(()=>{if(!controller)initial('Reopen the Twinpoint guest app to connect.')});
      ping();setInterval(ping,30000);
    }else if(m.t==='join')join(m);
    else if(m.t==='copyReply')copyReply();
    else if(m.t==='leave')leave('');
    else if(controller){
      queue.push(m);if(queue.length>256){leave('Network too slow. Please reconnect.');return}
      flush();
    }
  };
  window.addEventListener('pagehide',()=>{
    controller?.abort();
    if(attempt&&!session)fetch('/cancel-pair',{method:'POST',keepalive:true,headers:{...headers,'X-Attempt':attempt}}).catch(()=>{});
    if(session)fetch('/leave',{method:'POST',keepalive:true,headers:{...headers,'X-Session':session}}).catch(()=>{});
  });
})();
