'use strict';
(() => {
const $ = id => document.getElementById(id);
const icons = {
  globe:'M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M2 12h20M12 2a16 16 0 0 1 0 20 16 16 0 0 1 0-20',
  cube:'M12 2 3 7v10l9 5 9-5V7L12 2zm-9 5 9 5 9-5m-9 5v10M7.5 4.5l9 5',
  file:'M5 3h9l5 5v13H5zM14 3v6h5M9 13h6m-6 4h4',
  poster:'M4 3h16v18H4zM4 17l5-5 4 3 3-4 4 4M9 8h.1',
  host:'M3 15V6a2 2 0 012-2h14a2 2 0 012 2v9a2 2 0 01-2 2H5a2 2 0 01-2-2M8 21h8M12 17v4M12 14V7m-3 3 3-3 3 3',
  join:'M13 4h6a2 2 0 012 2v12a2 2 0 01-2 2h-6M3 12h12m-4-4 4 4-4 4',
  user:'M16 8a4 4 0 11-8 0 4 4 0 018 0M4.5 21a7.5 6 0 0115 0',
  network:'M2 8a16 16 0 0120 0M5.5 11.8a11 11 0 0113 0M9 15.5a5 5 0 016 0M12 19h.01',
  down:'M6 9l6 6 6-6', right:'M4 12h16m-6-6 6 6-6 6',
  link:'M10 13a5 5 0 007 .2l3-3a5 5 0 00-7-7l-1.7 1.7M14 11a5 5 0 00-7-.2l-3 3a5 5 0 007 7l1.7-1.7',
  demo:'M10 20H4a2 2 0 01-2-2V6a2 2 0 012-2h6zm4-16h6a2 2 0 012 2v12a2 2 0 01-2 2h-6z',
  lock:'M6 10h12a2 2 0 012 2v8a2 2 0 01-2 2H6a2 2 0 01-2-2v-8a2 2 0 012-2zm1 0V7a5 5 0 0110 0v3m-5 5v2',
  invite:'M14 8a4 4 0 11-8 0 4 4 0 018 0M3 21a7 6 0 0114 0m2-14v6m-3-3h6',
  stop:'M6 4h12a2 2 0 012 2v12a2 2 0 01-2 2H6a2 2 0 01-2-2V6a2 2 0 012-2Z',
  exit:'M10 4H5a2 2 0 00-2 2v12a2 2 0 002 2h5M9 12h12m-4-4 4 4-4 4',
  cursor:'M4 3l6 17 3.1-7L21 10 4 3z', pen:'M4 16L16.5 3.5a2 2 0 013 0l1 1a2 2 0 010 3L8 20l-5 1 1-5zm10-10 4 4',
  note:'M4 6a2 2 0 012-2h12a2 2 0 012 2v8l-6 6H6a2 2 0 01-2-2V6zm10 14v-4a2 2 0 012-2h4',
  ping:'M21 12a9 9 0 11-18 0 9 9 0 0118 0M16 12a4 4 0 11-8 0 4 4 0 018 0',
  press:'M8 13V4a2 2 0 014 0v7-2a2 2 0 014 0v2a2 2 0 014 0v4q0 6-6 6h-2q-3 0-5-3l-4-5q-1-3 2-2l3 2z',
  undo:'M9 5l-6 6 6 6m-6-6h11a6 6 0 016 6v2', more:'M5 12h.01M12 12h.01M19 12h.01',
  close:'M6 6l12 12M18 6 6 18', copy:'M8 10a2 2 0 012-2h9a2 2 0 012 2v9a2 2 0 01-2 2h-9a2 2 0 01-2-2zm-5 5V5a2 2 0 012-2h10',
  refresh:'M20 11a8 8 0 10-1 6M20 4v7h-7', check:'M4 12l5 5L20 6', trash:'M3 6h18M9 6V3h6v3M6 6l1 15h10l1-15M10 10v7m4-7v7'
};
function icon(i,k) {
  if (!Object.hasOwn(icons,k)) return;
  i.innerHTML = '<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="'+(k==='more'?3.8:1.8)+'" stroke-linecap="round" stroke-linejoin="round"><path d="'+icons[k]+'"/></svg>';
}
document.querySelectorAll('i[data-i]').forEach(i=>icon(i,i.dataset.i));
document.querySelectorAll('button[title]').forEach(b=>b.setAttribute('aria-label',b.title));
const colors = ['#087f72','#d75430','#7355cd','#2469ca','#b73074','#937016'];
function color(i) { return colors[i] || colors[0] }
function el(tag,cls,text) {
  const node=document.createElement(tag);
  if(cls) node.className=cls;
  if(text!==undefined) node.textContent=text;
  return node;
}
function button(title,cls,action,k) {
  const b=el('button',cls);
  if(k){const i=el('i'); icon(i,k); b.append(i)}
  if(title)b.append(document.createTextNode(title));
  b.onclick=action;
  return b;
}
const stage=$('stage'), modal=$('modal'), content=$('content');
const tools=Array.from(document.querySelectorAll('[data-tool]'));
const toolEl=k=>tools.find(b=>b.dataset.tool===k);
let me=-1, native=false, hosting=true, host=false, demo=false, active=false;
let virtual='',canRun=false,typing=false;
let online=false,remoteMode=false,pair={},replyExpires=0,replyAt=0;
let preview=false,interactive=false,controlVersion=0,windowTyping=false,askUntil=0,requestTimer;
let people=new Map(),epoch=0,live='',ratio=16/9,room={},grant=-1,grantUntil=0,mode='point',frame=0;
let toastTimer, controlTimer,modalKind='', drag=null,lastTap=0,paint=[],pendingMove=null,strokeBegin=false;
const notes=new Map(),lines=new Map(),pointers=new Map();
const send=(t,o={})=>window.sendPacket({...o,t});
const event=(t,o={})=>send(t,{...o,epoch});
function toast(text) {
  clearTimeout(toastTimer);
  $('toast').textContent=text;
  $('toast').hidden=!text;
  toastTimer=setTimeout(()=>$('toast').hidden=true,4300);
}
function show(view){
  for(const id of ['home','room','wait']) $(id).hidden=id!==view;
}
function setTab(asHost) {
  hosting=asHost&&native;
  $('hostTab').classList.toggle('on',hosting);
  $('joinTab').classList.toggle('on',!hosting);
  $('hosting').hidden=!hosting;
  $('joining').hidden=hosting;
  $('name').placeholder=hosting?'Host':'Guest';
  $('start').querySelector('span').textContent=hosting?'Open room':'Request to join';
}
function networkHint(){
  if(remoteMode){
    $('networkHint').textContent=$('routing').value==='ipv6'
      ?'Both computers need public IPv6. No address service or relay. Your guest will see your IP address.'
      :'Cloudflare STUN checks your public address. Guests connect directly and see your IP. No relay or VPN.';
    return;
  }
  $('networkHint').textContent=$('network').value==='127.0.0.1'?'Only this Mac can join. Refresh after connecting to a local network.':'Invite people on the same network or private VPN. This Mac hosts the room.';
}
function connectionChoice(remote){
  toast('');
  remoteMode=!!remote&&!$('routes').hidden;
  $('directMode').setAttribute('aria-pressed',String(remoteMode));
  $('nearbyMode').setAttribute('aria-pressed',String(!remoteMode));
  $('refresh').hidden=remoteMode;
  $('localRoute').hidden=remoteMode;
  $('onlineRoute').hidden=!remoteMode;
  networkHint();
}
function joinHint(message=''){
  const code=$('code').value.trim();
  $('joinHint').classList.toggle('warning',!!message||code.startsWith('twinpoint3r-'));
  $('joinHint').textContent=message||(code.startsWith('twinpoint3-')
    ? 'Direct Internet invite. Your host will see your IP. IPv4 uses Cloudflare STUN for address discovery.'
    : code.startsWith('twinpoint3r-')?'This is a reply. Ask the host for the original invite.':'The host will see your name and a code to verify.');
}
$('code').oninput=()=>joinHint();
$('nearbyMode').onclick=()=>connectionChoice(false);
$('directMode').onclick=()=>connectionChoice(true);
$('routing').onchange=networkHint;
function initial(m){
  online=false;pair={};clearReply();
  preview=interactive=windowTyping=false;grant=-1;grantUntil=0;askUntil=0;
  $('controlRequest').hidden=true;$('winBar').hidden=true;
  canRun=!!m.vmAvailable;virtual='';typing=false;$('vmBar').hidden=true;
  active=false; host=false; me=-1; demo=false; live=''; frame=0;
  native=!!m.native;
  document.body.classList.toggle('browser',!native);
  clearInterval(controlTimer);
  closeModal();
  clearStage();
  people.clear();
  $('people').replaceChildren();
  $('title').textContent='Board';
  $('code').value='';
  $('tray').hidden=true; $('appList').replaceChildren();
  $('request').hidden=true; $('grantBar').hidden=true;
  room={};
  $('network').replaceChildren();
  for(const n of m.networks||[]){
    const label=n.label+(n.ip==='127.0.0.1'?'':'  ·  '+n.ip);
    const option=new Option(label,n.ip); option.title=n.device; $('network').add(option);
  }
  $('tabs').hidden=!native; $('demo').hidden=!native;
  $('welcome').textContent=native?'Start a session':'Join a room';
  $('routes').hidden=!native||!m.internet;
  setTab(hosting);connectionChoice(remoteMode);joinHint(!hosting?m.message:'');show('home');toast(m.message);
}
$('hostTab').onclick=()=>setTab(true);
$('joinTab').onclick=()=>setTab(false);
$('network').onchange=networkHint;
$('refresh').onclick=()=>send('refresh');
function clearReply(){
  $('returnCode').hidden=true;$('manualReply').value='';$('manualReply').hidden=true;replyExpires=0;
}
function waiting(title,info='',code=''){
  clearReply();
  toast('');show('wait');$('waitTitle').textContent=title;
  $('waitInfo').textContent=info; $('verify').textContent=code;
}
$('accessForm').onsubmit=e=>{
  e.preventDefault();
  const name=$('name').value.trim(),invite=$('code').value.trim();
  if(!hosting&&!invite){$('code').focus();toast('Paste the private invite from your host.');return}
  waiting(hosting?'Opening room…':'Connecting…');
  if(hosting)send('host',{name,ip:remoteMode?$('routing').value:$('network').value});
  else send('join',{name,invite});
};
$('demo').onclick=()=>{waiting('Opening two windows…');send('demo',{name:$('name').value.trim()})};
$('cancel').onclick=()=>send('leave');
function self(m) {
  online=!!m.online;clearReply();
  active=true; me=m.id; host=native&&me===0; demo=!!m.demo;
  $('invite').hidden=!host||demo;
  $('options').hidden=!host;
  $('demoLabel').hidden=!demo;
  $('leave').title=host?'End room':'Leave room';
  $('leave').setAttribute('aria-label',$('leave').title);
  show('room');
  sizeStage();
}
function avatar(person){
  const first=Array.from(person.name.trim())[0]||'?';
  const a=el('span','avatar',first.toUpperCase());
  a.style.background=color(person.color);
  a.title=person.name+(person.id===me?' (you)':'');
  return a;
}
function roster(m){
  const newGrant=m.control===me && m.interactive && (grant!==me||controlVersion!==m.grant);
  people=new Map(m.users.map(p=>[p.id,p]));
  grant=m.control;interactive=!!m.interactive;controlVersion=m.grant||0;
  if(grant>=0||!people.has(Number($('controlRequest').dataset.id)))$('controlRequest').hidden=true;
  grantUntil=Date.now()+m.seconds*1000;
  $('people').replaceChildren(...m.users.map(avatar));
  if(m.users.length>3)$('people').append(el('span','count',m.users.length+''));
  $('statusLabel').textContent=(people.get(me)?.name||'You')+' · '+(demo?(host?'Host':'Guest'):online?(host?'Hosting direct':'Direct'):(host?'Hosting':'Joined'));
  $('status').querySelector('.online').style.background=color(people.get(me)?.color);
  for(const id of pointers.keys()) if(!people.has(id))gone(id);
  if(modalKind==='people') peopleDialog();
  clearInterval(controlTimer);
  controlBar();
  if(newGrant&&live&&!virtual){askUntil=0;setMode('press')}
  if(grant>=0) controlTimer=setInterval(controlBar,500);
}
function controlBar(){
  const seconds=Math.ceil((grantUntil-Date.now())/1000);
  if(seconds<=0){grant=-1;clearInterval(controlTimer)}
  $('grantBar').hidden=grant<0||!live;
  $('revoke').hidden=!host;
  $('giveBack').hidden=host||grant!==me;
  toolEl('press').hidden=!(preview&&host||grant===me)||!live||!!virtual;
  if(grant>=0){
    const name=people.get(grant)?.name||'A guest';
    const who=grant===me?'You':name;
    $('grantBar').querySelector('span').textContent=who+(interactive?' can control this window':' can press buttons')+' · '+seconds+'s';
  }
  if(mode==='press'&&toolEl('press').hidden)setMode('point');
  refreshWindowBar();
  sizeStage();
}
function hasWindowControl(){
  return active&&!!live&&!virtual&&(host?preview:interactive&&grant===me&&Date.now()<grantUntil);
}
function usingWindow(){return mode==='press'&&hasWindowControl()}
function inputWindow(op,values={}){
  if(hasWindowControl()&&frame)event('window',{op,frame,grant:controlVersion,...values});
}
function dropWindowInput(){
  if(windowTyping||drag?.kind==='window'){
    inputWindow('reset');windowTyping=false;
    if(drag?.kind==='window'){finishDrag(false);pendingMove=null}
  }
}
function refreshWindowBar(){
  const show=active&&live&&!virtual;
  $('winBar').hidden=!show;
  const editing=usingWindow();
  stage.classList.toggle('interacting',editing);
  if(!show)return;
  $('winBar').classList.toggle('controlling',editing);
  $('winHint').textContent=editing?(windowTyping?'Input active · Esc to release':'Click, drag or scroll'):
     (hasWindowControl()?'Select the hand to interact':grant===me?'Use the hand to press buttons':'View and annotate');
  $('grantWindow').hidden=!host||grant>0;
  const b=$('useWindow');
  b.hidden=!host&&grant>0&&grant!==me;
  b.disabled=!host&&grant<0&&Date.now()<askUntil;
  b.textContent=host&&!preview?'Use preview':host&&preview?'Stop input':grant===me?(mode==='press'?'Point only':'Use window'):b.disabled?'Request sent':'Request control';
}
function accessDialog(id){
  const member=people.get(id);
  if(!host||!member||!live||virtual||id<1)return;
  openModal('access','Control for '+member.name);
  content.append(el('p','','Choose what this person can do for 60 seconds. Confirm in the Mac dialog. Revoke from Twinpoint or the menu bar.'));
  const choice=(title,subtitle,all)=>{
    const b=button('','launch',()=>{closeModal();send('allow',{id,interactive:all})},all?'press':'cursor');
    const cap=el('span');cap.append(el('strong','',title),el('small','',subtitle));b.append(cap);
    b.id=all?'interactiveChoice':'buttonChoice';
    content.append(b);
  };
  choice('Control window','Click, drag, scroll and edit supported text fields.',true);
  choice('Buttons only','Press standard buttons, checkboxes or radio buttons.',false);
  content.append(el('p','fine','Only allow trusted guests. Actions can change data or send information. Use a non-sensitive window.'));
}
function controlRequest(m){
  if(!host||!live||virtual||m.epoch!==epoch||!people.has(m.id)||grant>0)return;
  const banner=$('controlRequest');
  clearTimeout(requestTimer);
  banner.hidden=false;banner.dataset.id=String(m.id);
  banner.querySelector('strong').textContent=m.name+' requests window control';
  $('refuseControl').onclick=()=>banner.hidden=true;
  $('reviewControl').onclick=()=>{banner.hidden=true;accessDialog(m.id)};
  requestTimer=setTimeout(()=>banner.hidden=true,25000);
}
$('useWindow').onclick=()=>{
  if(host){send('preview',{enabled:!preview});return}
  if(grant===me){setMode(mode==='press'?'point':'press');return}
  if(grant>0||Date.now()<askUntil)return;
  event('askControl');askUntil=Date.now()+25000;refreshWindowBar();setTimeout(refreshWindowBar,25200);
};
$('grantWindow').onclick=()=>{
  const others=Array.from(people.keys()).filter(i=>i>0);
  if(others.length===1)accessDialog(others[0]);else peopleDialog();
};
$('giveBack').onclick=()=>{dropWindowInput();send('giveBack',{grant:controlVersion});setMode('point')};
$('winHelp').onclick=()=>{
  openModal('help','Using a shared Mac window');
  content.append(el('p','',host?'Use preview lets you interact here. Give control lets one guest use this window for 60 seconds. Each requires confirmation and macOS Accessibility access.':'Request control and wait for the host to approve. The hand tool interacts with the shared app. The arrow points and annotates.'));
  content.append(el('p','','Click a standard text field to type, select text by dragging, or move a slider. For canvas gestures the original app must be in front. Canvas drags apply on release.'));
  content.append(el('p','fine','Support varies by app. Shortcuts, secure fields, menus and dialogs are excluded. Both people may share a keyboard focus in native apps.'));
};
function request(m){
  room=m;
  const r=m.requests?.[0];
  $('request').hidden=!r;
  if(!r)return;
  if(modalKind==='invite'||modalKind==='people')closeModal();
  $('request').querySelector('strong').textContent=r.name+' wants to join';
  $('request').querySelector('small').textContent='Compare code '+r.code+(m.requests.length>1?' · '+m.requests.length+' waiting':'');
  $('accept').onclick=()=>send('admit',{id:r.id});
  $('decline').onclick=()=>send('remove',{id:r.id});
}
function openModal(kind,title) {
  if(demo)keyboard('reset',false);
  modalKind=kind;
  $('dialogTitle').textContent=title;
  content.replaceChildren();
  if(!modal.open)modal.showModal();
}
function closeModal(){modalKind='';if(modal.open)modal.close();content.replaceChildren()}
modal.addEventListener('cancel',e=>{e.preventDefault();closeModal()});
modal.onclick=e=>{if(e.target===modal){const r=modal.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)closeModal()}};
$('dismiss').onclick=closeModal;
function confirmAction(title,body,label,ok){
  openModal('confirm',title);
  const row=el('div','buttons');
  row.append(button('Cancel','secondary',closeModal),button(label,'danger',()=>{closeModal();ok()}));
  content.append(el('p','',body),row);
}
function inviteDialog(){
  if(online){internetDialog();return}
  openModal('invite','Invite someone');
  const info=el('p','',room.ip==='127.0.0.1'?'This room is limited to this Mac. To invite another device, start a room on your network.':'Send the private invite to someone on the same network or VPN. They can paste it into Join in Twinpoint.');
  const address=el('div','address'),i=el('i');icon(i,'lock');
  address.append(i,document.createTextNode(room.ip+'  ·  TLS'));
  const copy=button('Copy private invite','primary full',()=>send('copy'),'copy');copy.id='copy';
  const rotate=button('Replace invite','textOnly',()=>{
    confirmAction('Replace this invite?','The old invitation and waiting requests will expire. People already inside will stay connected.','Replace invite',()=>{send('rotate');inviteDialog()})
  });
  content.append(info,address,copy,el('p','fine','Check the six-digit code with the person before you admit them. Everyone admitted can see the shared window.'),rotate);
}
function timeLeft(exp){
  const n=Math.max(0,Math.ceil(exp-Date.now()/1000));
  return n?Math.floor(n/60)+':'+String(n%60).padStart(2,'0')+' left':'Expired';
}
function updatePairTime(){
  if($('pairTimer')){
    const left=timeLeft(pair.expires);
    $('pairTimer').textContent=left;
    if(left==='Expired'&&$('copy'))$('copy').disabled=true;
  }
  if(replyExpires){
    $('replyHint').textContent=timeLeft(replyExpires)+(Date.now()-replyAt>35000
      ?' · Still waiting? Ask the host to check the reply. If both devices use the same Wi-Fi, try a local room.'
      :' · Keep this window open while the host connects.');
  }
}
setInterval(updatePairTime,1000);
function offerReply(m){
  if(active)return;
  waiting('Send a reply to the host','Copy the reply and send it back privately. The host can paste it into Invite on their Mac to open a direct connection.');
  $('returnCode').hidden=false;
  $('copyReply').querySelector('span').textContent='Copy reply';
  replyExpires=m.expires;replyAt=Date.now();updatePairTime();
}
$('copyReply').onclick=()=>send('copyReply');
function pairState(m){
  if(!host||!online)return;
  pair=m;
  if(m.show||modalKind==='invite')internetDialog();
  else if(m.state==='error')toast(m.reason);
}
function internetDialog(){
  openModal('invite','Invite over the internet');
  const state=pair.state||'idle';
  const locked=people.size>=6||!!room.requests?.length;
  const make=()=>send('newPair');
  const cancel=button('Cancel invite','textOnly',()=>{closeModal();send('rotate')});
  if(state==='idle'||state==='error'){
    const info=people.size>=6?'The room is full. Up to five guests can join.':locked?'Admit or decline the pending request first.':'Create a one-time invite for your next guest. It expires in five minutes.';
    content.append(el('p',state==='error'?'warning':'',pair.reason||info));
    if(!locked){
      const next=button('Create new invite','primary full',make,'invite');next.id='newPair';content.append(next);
    }
    if(state==='error')content.append(el('p','fine','Use a local room on the same Wi-Fi. For different networks, try switching one side to a hotspot. There is no relay fallback.'));
    return;
  }
  if(state!=='offer'){
    const wait=el('div','pairWait');
    wait.append(el('div','spinner'),el('strong','',state==='gather'?'Finding a public address…':state==='checking'?'Trying a direct connection…':'Verifying your guest…'));
    content.append(wait,el('p','fine',state==='gather'?(pair.ipv6?'Looking for a local IPv6 route.':'Checking available routes with Cloudflare STUN.'):'Once connected, compare the six-digit code before admitting your guest.'),cancel);
    return;
  }
  const step=(n,title)=>{
    const row=el('div','pairStep');
    row.append(el('b','',n),el('strong','',title));
    content.append(row);return row;
  };
  const clock=el('span','tag');clock.id='pairTimer';
  step('1','Send a private invite').append(clock);
  content.append(el('p','','Send it to one person. They paste it into Join in Twinpoint 0.3. This shares your public IP address.'));
  const copy=button('Copy private invite','primary full',()=>send('copy'),'copy');copy.id='copy';content.append(copy);
  step('2','If asked, enter their reply');
  content.append(el('p','','Some routers need both people to connect. If your guest sees a reply code, paste it here.'));
  const field=el('div','field'),input=el('input');
  input.id='answer';input.type='password';input.maxLength=120;input.placeholder='Paste guest reply';input.autocomplete='off';
  input.setAttribute('aria-label','Guest reply');
  const connect=button('Connect','secondary',()=>{if(input.value.trim())send('answer',{code:input.value.trim()})});
  connect.id='connectReply';connect.disabled=true;
  input.oninput=()=>connect.disabled=!input.value.trim();
  input.onkeydown=e=>{if(e.key==='Enter'){e.preventDefault();connect.click()}};
  field.append(input,connect);content.append(field);
  if(pair.reason)content.append(el('p','warning',pair.reason));
  content.append(el('p','fine','Compare the six-digit code before admitting anyone.'));
  const row=el('div','lineRow');
  row.append(cancel,button('Replace invite','textOnly',()=>confirmAction('Replace this invite?','The current invitation will stop working. Guests already inside stay connected.','Replace invite',()=>send('newPairShow'))));
  content.append(row);updatePairTime();
}
function peopleDialog(){
  openModal('people','People · '+people.size);
  for(const p of people.values()){
    const row=el('div','person'),name=el('strong','',p.name);
    name.append(el('small','',(p.id===me?' · You':'')+(p.id===0?' · Host':'')));
    row.append(avatar(p),name);
    if(p.id>0&&host){
      if(live&&!virtual){
        const allowed=grant===p.id;
        row.append(button(allowed?'Revoke':'Give control','secondary',()=>{if(allowed){closeModal();send('revoke')}else accessDialog(p.id)}));
      }
      if(!demo){
        const kick=button('','icon',()=>confirmAction('Remove '+p.name+'?','This will also replace the invite and cancel all waiting requests.','Remove',()=>send('remove',{id:p.id})),'close');
        kick.title='Remove '+p.name;row.append(kick);
      }
    }
    content.append(row);
  }
  if(virtual)content.append(el('p','fine','Everyone in this room can use the app in Linux. No input is sent to the host’s Mac desktop.'));
  else if(host&&live)content.append(el('p','fine','One guest can use this window for 60 seconds. You choose between window control and buttons only.'));
  if(host&&!demo)content.append(button('Invite someone','secondary full',inviteDialog,'invite'));
}
$('people').onclick=peopleDialog;
$('invite').onclick=inviteDialog;
$('leave').onclick=()=>{
  if(!host&&!demo){send('leave');return}
  confirmAction(demo?'End the demo?':'End this room?',demo?'Both demo windows will disconnect.':'Everyone will disconnect. Notes and ink are kept only for this session.',demo?'End demo':'End room',()=>send('leave'))
};
$('revoke').onclick=()=>send('revoke');
$('stop').onclick=()=>{
  if(virtual&&frame)confirmAction('Close the virtual desk?','The Linux app and its changes will be discarded. Everyone will return to the board.','Close desk',()=>send('stop'));
  else send('stop');
};
$('virtual').onclick=()=>{
  closeTray();openModal('virtual','Virtual desk');
  content.append(el('p','','Everyone in this room can click, drag and type inside a temporary Linux desktop.'));
  const item=(k,title,body,kind)=>{
    const b=button('','launch',()=>{closeModal();send('virtual',{mode:kind})},k);
    const copy=el('span');copy.append(el('strong','',title),el('small','',body));
    const arrow=el('i');icon(arrow,'right');b.append(copy,arrow);
    b.id='run-'+kind;content.append(b);
  };
  item('poster','Poster studio','Edit two text fields and drag the lettering together.','poster');
  item('demo','Linux windows','Two text pads and an X11 calculator.','desk');
  item('file','Open a Tkinter app…','Choose a trusted .py file or drop it on the board.','python');
  const more=el('details'),summary=el('summary','','Advanced');
  more.append(summary,el('p','fine','Run a single Python file with ordinary X11 input. A program with a single focus may mix users’ text.'));
  more.append(button('Open with X11 input…','secondary full',()=>{closeModal();send('virtual',{mode:'raw'})},'file'));
  content.append(more,el('p','vmNote','No network or shared Mac folders. Closing the desk discards its contents. Apple silicon host required.'));
};
$('vmSave').onclick=()=>send('exportVM');
$('vmHelp').onclick=()=>{
  openModal('help','Inside the virtual desk');
  content.append(el('p','','Use the arrow tool to interact with the app. Click inside before typing. Press Esc to return keyboard focus to Twinpoint. Ink and pings are overlays.'));
  if(virtual==='poster')content.append(el('p','','Click Title or Subtitle, select all with ⌘A or Ctrl+A, then type. Drag either line on the print, adjust its size, or pick a palette.'));
  if(virtual==='desk'||virtual==='raw')content.append(el('p','','Separate windows work best with X11. Some apps use one keyboard focus or drag state per process. This mode uses a US keyboard layout.'));
  if(demo)content.append(el('p','','Use the mouse and keyboard in either demo window. From the host, hold Option and use the arrows to move Sam. Hold Option and Space while moving to drag.'));
  content.append(el('p','fine','The Linux guest is temporary. Everyone admitted can operate it. Keep secrets out of this room.'));
};
function vmFocus(enabled){
  typing=!!enabled;
  $('vmBar').classList.toggle('typing',typing);
  $('vmHint').textContent=typing?'Keyboard active · Esc to release':'Click inside to type';
}
stage.onblur=()=>{if(virtual)vmFocus(false);else if(windowTyping){dropWindowInput();refreshWindowBar()}};
$('options').onclick=()=>{
  openModal('options',live?'Window options':'Board options');
  content.append(button('Clear all ink','secondary full',()=>confirmAction('Clear everyone’s ink?','This removes all strokes on this surface.','Clear ink',()=>event('clearInk')),'pen'));
  if(!live)content.append(button('Clear board','secondary full',()=>confirmAction('Clear the board?','This removes every note and stroke from the board.','Clear board',()=>event('blank')),'trash'));
  content.append(el('p','fine',virtual?'Ink is separate from the Linux program. Press the arrow tool to use the app again.':live?'Bring the app to the front to see guest cursors. Resizing clears ink and ends window control.':'Drag a note to move it. Double-click to edit or delete it. Each participant can undo their own strokes.'));
};
function closeTray(){ $('tray').hidden=true; $('appList').replaceChildren(); stage.classList.remove('dragover') }
function choose(id){closeTray();send('choose',{id})}
$('share').onclick=()=>{if($('tray').hidden)send('apps');else closeTray()};
$('closeTray').onclick=closeTray;
$('choose').onclick=()=>choose(0);
function appTray(apps){
  if(!host||live)return;
  $('tray').hidden=false;
  const list=$('appList');list.replaceChildren();
  for(const a of apps){
    const b=button('','app',()=>choose(a.pid));
    b.title=a.name;b.draggable=true;
    if(a.icon){ const img=el('img');img.draggable=false;img.src='data:image/png;base64,'+a.icon;b.append(img) }
    b.append(el('span','',a.name));
    b.ondragstart=e=>{e.dataTransfer.setData('application/x-twinpoint-pid',String(a.pid));e.dataTransfer.effectAllowed='copy'};
    b.ondragend=()=>stage.classList.remove('dragover');
    list.append(b);
  }
}
stage.ondragover=e=>{
  e.preventDefault();
  if(host&&!live&&e.dataTransfer.types.includes('application/x-twinpoint-pid')){stage.classList.add('dragover');e.dataTransfer.dropEffect='copy'}
};
stage.ondragleave=()=>stage.classList.remove('dragover');
stage.ondrop=e=>{
  e.preventDefault();stage.classList.remove('dragover');
  const pid=Number(e.dataTransfer.getData('application/x-twinpoint-pid'));
  if(host&&!live&&pid>0&&Number.isInteger(pid)&&!$('tray').hidden)choose(pid);
};
window.addEventListener('dragover',e=>e.preventDefault());
window.addEventListener('drop',e=>e.preventDefault());

function setMode(k) {
  if(!toolEl(k)||toolEl(k).hidden)return;
  if(mode==='press'&&k!=='press')dropWindowInput();
  mode=k;stage.dataset.tool=k;
  if(k!=='point')gone(me);
  for (const b of tools){ b.classList.toggle('on',b.dataset.tool===k);b.setAttribute('aria-pressed',String(b.dataset.tool===k)) }
  if(virtual&&k!=='point')vmFocus(false);
  const help=virtual?'Click, drag or type':live?'Click to ping':'Drag notes or double-click to edit';
  $('tip').textContent=({point:help,pen:'Drag to draw · ⌘Z to undo',note:'Click the board to place a note',ping:'Click to ping',press:usingWindow()?'Click a field to type':'Click a supported control'})[k];
  refreshWindowBar();
}
for(const b of tools)b.onclick=()=>setMode(b.dataset.tool);
function clearStage(){
  resetPad(false);stage.classList.remove('localSeen');
  finishDrag(false); pendingMove=null;paint=[];strokeBegin=false;
  notes.clear();lines.clear();pointers.clear();
  $('cards').replaceChildren();$('pointers').replaceChildren();
  $('video').removeAttribute('src'); $('video').hidden=true;
  $('ink').getContext('2d').clearRect(0,0,$('ink').width,$('ink').height);
  frame=0;
}
function surface(m){
  clearStage();closeModal();closeTray();
  preview=false;windowTyping=false;askUntil=0;$('controlRequest').hidden=true;
  epoch=m.epoch;live=m.live;ratio=Math.max(.02,Math.min(50,m.aspect));
  virtual=m.virtual||'';vmFocus(false);
  $('virtual').hidden=!host||!!live||!canRun;
  $('vmBar').hidden=!virtual;
  $('vmSave').hidden=!host||!virtual;
  $('vmSave').textContent=virtual==='poster'?'Save poster':'Save PNG';
  $('opening').textContent=virtual?'Starting Linux…':'Waiting for the window…';
  $('stop').lastChild.textContent=virtual?'Close desk':'Stop sharing';
  toolEl('point').title=virtual?'Interact with the app':'Point and move (V)';
  $('share').hidden=!host||!!live;
  $('stop').hidden=!host||!live;
  $('title').textContent=live||'Board';
  $('demoHelp').hidden=!demo||!!virtual;
  $('demoHelp').lastChild.textContent=live?'  Use the arrow keys. Hold Space to draw.':'  Use the arrow keys. Hold Space to drag a note or draw.';
  $('opening').hidden=!live;
  stage.classList.toggle('live',!!live);
  toolEl('note').hidden=!!live;
  controlBar();setMode('point');
  for(const n of m.notes)card(n,false);
  for(const line of m.lines)lines.set(line.id,line);
  sizeStage();drawAll();
}
function sizeStage(){
  if(!active||!Number.isFinite(ratio))return;
  const maxW=Math.max(1,$('workspace').clientWidth-32),maxH=Math.max(1,$('workspace').clientHeight-30);
  const width=Math.min(maxW,maxH*ratio),height=width/ratio;
  stage.style.width=width+'px';stage.style.height=height+'px';
  const canvas=$('ink'),r=Math.min(devicePixelRatio||1,2);
  const w=Math.max(1,Math.round(width*r)),h=Math.max(1,Math.round(height*r));
  if(canvas.width!==w||canvas.height!==h){canvas.width=w;canvas.height=h;drawAll()}
}
new ResizeObserver(sizeStage).observe($('workspace'));
function draw(line,from=0){
  const canvas=$('ink'),ctx=canvas.getContext('2d'),w=canvas.width,h=canvas.height,pts=line.p;
  if(!pts.length)return;
  ctx.lineWidth=Math.max(2,w*.0035);
  ctx.lineCap=ctx.lineJoin='round';
  ctx.strokeStyle=ctx.fillStyle=color(line.color);
  ctx.beginPath();
  if(pts.length===1){
    ctx.arc(pts[0][0]*w,pts[0][1]*h,ctx.lineWidth/2,0,2*Math.PI);
    ctx.fill();return;
  }
  const start=Math.max(0,from-1);
  ctx.moveTo(pts[start][0]*w,pts[start][1]*h);
  for(let i=start+1;i<pts.length;i++)ctx.lineTo(pts[i][0]*w,pts[i][1]*h);
  ctx.stroke();
}
function drawAll(){
  const canvas=$('ink');
  canvas.getContext('2d').clearRect(0,0,canvas.width,canvas.height);
  for(const l of lines.values())draw(l);
  undoState();
}
function undoState(){ $('undo').disabled=!Array.from(lines.values()).some(l=>l.user===me) }
function addInk(m){
  let line=lines.get(m.id);
  if(!line){ line={id:m.id,color:m.color,user:m.user,p:[]};lines.set(m.id,line);undoState() }
  const start=line.p.length;
  line.p.push(...m.p);
  draw(line,start);
}
$('undo').onclick=()=>event('undo');
function position(node,x,y){
  node.style.left=x*100+'%';node.style.top=y*100+'%';
}
function card(n,front) {
  let node=notes.get(n.id)?.node;
  if(!node) {
    node=el('div','card');
    node.dataset.id=n.id;
    node.tabIndex=0; node.setAttribute('role','button');
    node.onkeydown=e=>{if(e.key==='Enter')editNote(n.id)};
    $('cards').append(node);
  } else if(front)$('cards').append(node);
  const prev=notes.get(n.id);
  if(!prev||prev.rev!==n.rev){
    node.replaceChildren();
    node.style.background='var(--paper'+n.tint+')';
    node.setAttribute('aria-label',n.text);
    node.title=n.text;
    if(n.rev===0&&(n.id===1||n.id===2)){
      const art=el('div','artCard');
      art.innerHTML='<svg><use href="#'+(n.id===1?'flower':'loop')+'"/></svg>';
      art.append(el('span','',n.text));node.append(art);
    } else {
      node.style.fontSize=(n.text.length>105?1.14:n.text.length>65?1.42:n.text.length>32?1.62:1.9)+'cqw';
      node.append(el('span','',n.text));
    }
  }
  node.classList.toggle('held',n.owner>=0);
  node.style.setProperty('--holder',color(people.get(n.owner)?.color));
  notes.set(n.id,{...n,node});
  if(drag?.id===n.id&&n.owner!==me&&n.owner>=0){drag=null;toast('Someone else is moving this note.')}
  if(drag?.id!==n.id||n.owner!==me)position(node,n.x,n.y);
}
function editNote(id,p){
  const n=notes.get(id);
  if(live||(!n&&!p))return;
  if(n&&n.owner!==me&&n.owner!==-1){toast('Someone else is moving this note.');return}
  openModal('edit',n?'Edit note':'New note');
  const field=el('textarea');field.maxLength=160;field.value=n?.text||'';field.placeholder='Write something…';
  field.setAttribute('aria-label','Note text');
  const row=el('div','lineRow'),tints=el('div','tints'),count=el('small');
  let tint=n?.tint??(notes.size%5);
  function pick(t){
    tint=t;field.style.background='var(--paper'+t+')';
    Array.from(tints.children).forEach((b,i)=>{b.classList.toggle('on',i===t);b.setAttribute('aria-pressed',String(i===t))})
  }
  ['Honey','Lilac','Mint','Apricot','Blue'].forEach((name,i)=>{
    const b=button('','tint',()=>pick(i));b.title=name;b.setAttribute('aria-label',name);b.style.background='var(--paper'+i+')';tints.append(b);
  });
  pick(tint);row.append(tints,count);
  const actions=el('div','buttons');
  if(n)actions.append(button('Delete','removeNote',()=>{closeModal();event('delete',{id,rev:n.rev})},'trash'));
  const save=button(n?'Save':'Add note','primary',()=>{
    if(!field.value.trim())return;
    event(n?'edit':'add',{...(n?{id,rev:n.rev}:p),text:field.value.trim(),tint});
    closeModal();setMode('point');
  });
  field.oninput=()=>{count.textContent=field.value.length+' / 160';save.disabled=!field.value.trim()};
  field.onkeydown=e=>{if(e.key==='Enter'&&(e.metaKey||e.ctrlKey))save.click()};
  field.oninput();
  actions.append(button('Cancel','secondary',closeModal),save);
  content.append(field,row,actions);field.focus();field.select();
}
function pointer(m){
  const person=people.get(m.user);if(!person)return;
  if(m.user===me)stage.classList.add('localSeen');
  let node=pointers.get(m.user);
  if(!node){
    node=el('div','cursor');node.innerHTML='<svg><use href="#pointer"/></svg>';
    node.style.setProperty('--cursor',color(person.color));
    node.append(el('b','',person.name));$('pointers').append(node);pointers.set(m.user,node);
  }
  node.classList.toggle('flip',m.x>.74);
  node.classList.toggle('above',m.y>.84);
  node.classList.toggle('down',m.down);
  position(node,m.x,m.y);
  node.seen=Date.now();
}
function gone(id){ pointers.get(id)?.remove();pointers.delete(id);if(id===me)stage.classList.remove('localSeen') }
setInterval(()=>{for(const [id,node] of pointers)if(Date.now()-node.seen>6500)gone(id)},1000);
function pulse(m){
  const node=el('div','pulse');node.style.borderColor=color(people.get(m.user)?.color);
  position(node,m.x,m.y);$('pointers').append(node);setTimeout(()=>node.remove(),920)
}
const clamp=v=>Math.min(1,Math.max(0,v));
const round=v=>Math.round(v*10000)/10000;
function coords(e) {
  const r=stage.getBoundingClientRect();
  return {x:round(clamp((e.clientX-r.left)/r.width)),y:round(clamp((e.clientY-r.top)/r.height))};
}
function flush(end=false) {
  if(pendingMove){
    if(virtual&&mode==='point'&&frame)event('vm',{op:'move',...pendingMove});
    else if(drag?.kind==='window'&&usingWindow()){if(!end)inputWindow('drag',pendingMove)}
    else event('cursor',pendingMove);
    pendingMove=null
  }
  if(drag?.kind==='card'&&drag.moved&&!end){
    event('move',{id:drag.id,...drag.pos});drag.moved=false;
  }
  if(paint.length){
    event('ink',{start:strokeBegin,end,p:paint});paint=[];strokeBegin=false;
  }
}
let flushTimer=0;
function scheduleFlush(){
  if(flushTimer)return;
  flushTimer=setTimeout(()=>{
    flushTimer=0;
    if(active&&(pendingMove||paint.length||drag?.moved))flush();
  },21);
}
function finishDrag(commit=true) {
  if(!drag)return;
  if(commit){
    flush(true);
    if(drag.kind==='card')event('end',{id:drag.id,...drag.pos});
    if(drag.kind==='vm')event('vm',{op:'up',...drag.pos});
    if(drag.kind==='window')inputWindow('up',drag.pos);
  }
  if(stage.hasPointerCapture(drag.pid))stage.releasePointerCapture(drag.pid);
  drag=null;
}
function move(e){
  if(drag&&drag.pid!==e.pointerId)return;
  if(demo&&!host&&padKeys.size)return;
  const p=coords(e);
  if(mode==='point')pointer({...p,user:me,down:!!e.buttons});
  pendingMove={...p,down:!!e.buttons};
  if(drag?.kind==='vm'||drag?.kind==='window')drag.pos=p;
  scheduleFlush();
  if(drag?.kind==='card'){
    const x=round(Math.min(.897,Math.max(.103,p.x+drag.dx)));
    const y=round(Math.min(.86,Math.max(.14,p.y+drag.dy)));
    drag.moved=true;drag.pos={x,y};position(drag.node,x,y);
  }
  if(drag?.kind==='pen'){
    paint.push([p.x,p.y]);
    if(paint.length>46)paint.splice(1,1)
  }
}
stage.onpointerdown=e=>{
  if(!active||drag||e.button!==0||modal.open)return;
  if(demo&&!host&&padKeys.size)return;
  if(!$('tray').hidden){closeTray();return}
  e.preventDefault();
  const p=coords(e),pid=e.pointerId;
  if(usingWindow()){
    if(!frame)return;
    stage.focus({preventScroll:true});windowTyping=true;refreshWindowBar();
    pendingMove=null;
    drag={kind:'window',pid,pos:p};
    inputWindow('down',p);stage.setPointerCapture(pid);
    return;
  }
  if(mode==='point')pointer({...p,user:me,down:true});
  if(virtual&&mode==='point'){
    if(!frame)return;
    stage.focus({preventScroll:true});vmFocus(true);
    pendingMove=null;
    drag={kind:'vm',pid,pos:p};
    event('vm',{op:'down',...p});
    stage.setPointerCapture(pid);
    return;
  }
  const id=Number(e.target.closest('.card')?.dataset.id),n=notes.get(id);
  pendingMove={...p,down:true};
  scheduleFlush();
  if(mode==='note'){editNote(-1,p);return}
  if(mode==='press'){if(frame)event('press',{...p,frame,grant:controlVersion});return}
  if(mode==='pen'){
    drag={kind:'pen',pid};strokeBegin=true;paint=[[p.x,p.y]];
  }else if(mode==='point'&&n){
    if(n.owner>=0&&n.owner!==me){toast('Someone else is moving this note.');return}
    if(lastTap.id===id&&performance.now()-lastTap.time<350&&Math.hypot(p.x-lastTap.x,p.y-lastTap.y)<.03){
      lastTap=0;editNote(id);return;
    }
    lastTap={id,time:performance.now(),...p};
    drag={kind:'card',pid,id,node:n.node,dx:n.x-p.x,dy:n.y-p.y,pos:{x:n.x,y:n.y}};
    event('begin',{id});
  }else if(mode==='ping'||mode==='point'){event('ping',p)}
  if(drag)stage.setPointerCapture(pid);
};
stage.onpointermove=move;
let lastWheel=0;
stage.addEventListener('wheel',e=>{
  if(usingWindow()&&frame&&!modal.open){
    e.preventDefault();
    if(!e.deltaY||performance.now()-lastWheel<65)return;
    lastWheel=performance.now();inputWindow('wheel',{dir:e.deltaY>0?1:-1,...coords(e)});return;
  }
  if(!virtual||!frame||mode!=='point'||modal.open)return;
  e.preventDefault();
  if(performance.now()-lastWheel<48)return;
  lastWheel=performance.now();event('vm',{op:'wheel',dir:e.deltaY>0?1:-1,...coords(e)});
},{passive:false});
stage.onpointerup=e=>{
  if(drag&&e.pointerId!==drag.pid)return;
  move(e);finishDrag();
};
function cancelDrag(){
  if(drag?.kind==='window'){dropWindowInput();refreshWindowBar()}
  else finishDrag();
}
stage.onpointercancel=cancelDrag;
stage.onlostpointercapture=cancelDrag;
stage.onpointerleave=()=>{ if(!drag&&!padKeys.size){pendingMove=null;gone(me);event('gone')} };
window.onblur=()=>{if(active){dropWindowInput();refreshWindowBar();finishDrag();pendingMove=null;gone(me);event('gone');if(virtual)vmFocus(false);if(demo)keyboard('reset',false)}};
// The demo's keyboard pointer belongs to the second participant. Its actions
// travel through the same server-side ownership rules as a real second mouse.
const padKeys=new Set();
let pad={x:.65,y:.56},padHold=null,padTimer=null;
function resetPad(commit=true){
  clearInterval(padTimer);padTimer=null;
  if(commit&&padHold?.id)event('end',{id:padHold.id,...padHold.pos});
  if(commit&&padHold?.vm)event('vm',{op:'up',...pad});
  padKeys.clear();padHold=null;
  if(!commit)pad={x:.65,y:.56};
}
function padStep(){
  const dx=Number(padKeys.has('ArrowRight'))-Number(padKeys.has('ArrowLeft'));
  const dy=Number(padKeys.has('ArrowDown'))-Number(padKeys.has('ArrowUp'));
  if(!dx&&!dy)return;
  pad={x:round(clamp(pad.x+dx*.009)),y:round(clamp(pad.y+dy*.009*ratio))};
  if(virtual){event('vm',{op:'move',...pad})}
  else if(padHold?.id){
    padHold.pos={x:clamp(pad.x+padHold.dx),y:clamp(pad.y+padHold.dy)};
    event('move',{id:padHold.id,...padHold.pos});
  }else if(padHold) event('ink',{p:[[pad.x,pad.y]]});
  padCursor();
}
function padCursor(){
  pointer({...pad,user:me,down:!!padHold});if(!virtual)event('cursor',{...pad,down:!!padHold});
}
function keyboard(key,down){
  if(!demo||!active)return;
  if(host){send('pad',{key,down});return}
  if(key==='reset'||modal.open){resetPad();return}
  if(drag)return;
  if(down===padKeys.has(key))return;
  if(down)padKeys.add(key);else padKeys.delete(key);
  if(key==='Space'){
    if(virtual){
      padHold=down?{vm:true}:null;
      event('vm',{op:down?'down':'up',...pad});
    }else if(down){
      const hit=Array.from($('cards').children).reverse().map(n=>notes.get(Number(n.dataset.id)))
        .find(n=>n&&Math.abs(pad.x-n.x)<.1&&Math.abs(pad.y-n.y)<.135);
      if(hit){
        padHold={id:hit.id,dx:hit.x-pad.x,dy:hit.y-pad.y,pos:{x:hit.x,y:hit.y}};
        event('begin',{id:hit.id});
      }else{
        padHold={ink:true};event('ink',{p:[[pad.x,pad.y]],start:true});
      }
    }else{
      if(padHold?.id)event('end',{id:padHold.id,...padHold.pos});
      if(padHold?.ink)event('ink',{p:[[pad.x,pad.y]],end:true});
      padHold=null;
    }
    padCursor();
  }else if(down)padStep();
  if(!padKeys.size){clearInterval(padTimer);padTimer=null}
  else if(!padTimer)padTimer=setInterval(padStep,27);
}
function padInput(e){
  if(usingWindow()&&windowTyping)return false;
  if(virtual&&demo&&host&&e.type==='keyup'&&e.key==='Alt'){keyboard('reset',false);return false}
  if(virtual&&(!host||!e.altKey))return false;
  if(!active||!demo||modal.open||(!virtual&&e.altKey)||e.ctrlKey||e.metaKey)return false;
  if(!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown','Space'].includes(e.code))return false;
  e.preventDefault();
  if(!e.repeat)keyboard(e.code,e.type==='keydown');
  return true;
}
window.addEventListener('keyup',padInput);
window.addEventListener('keydown',e=>{
  if(padInput(e))return;
  if(!active||modal.open)return;
  if(live&&!virtual&&e.key==='Escape'){
    e.preventDefault();dropWindowInput();stage.blur();setMode('point');
    if(host&&grant>0)send('revoke');
    if(host&&preview)send('preview',{enabled:false});
    return;
  }
  if(usingWindow()&&windowTyping&&document.activeElement===stage){
    if(!frame||e.isComposing||drag)return;
    const key=({Backspace:'BackSpace',Delete:'Delete',Enter:'Return',ArrowLeft:'Left',ArrowRight:'Right',Home:'Home',End:'End'})[e.key];
    if(e.metaKey||e.ctrlKey){
      if(e.key.toLowerCase()==='a'){e.preventDefault();inputWindow('key',{k:'All'})}
      return;
    }
    if(key){e.preventDefault();inputWindow('key',{k:key,shift:e.shiftKey})}
    else if(Array.from(e.key).length===1){e.preventDefault();inputWindow('key',{text:e.key})}
    return;
  }
  if(virtual){
    if(e.key==='Escape'){
      e.preventDefault();vmFocus(false);stage.blur();finishDrag();setMode('point');return;
    }
    if(!typing||document.activeElement!==stage||mode!=='point'||!frame||e.isComposing)return;
    const special=({Backspace:'BackSpace',Enter:'Return',Delete:'Delete',Tab:'Tab',ArrowLeft:'Left',ArrowRight:'Right',ArrowDown:'Down',ArrowUp:'Up',Home:'Home',End:'End'})[e.key];
    let value;
    if(e.metaKey||e.ctrlKey){
      if(e.key.toLowerCase()!=='a')return;
      value={k:'All'};
    }else if(special)value={k:special,shift:e.shiftKey};
    else if(Array.from(e.key).length===1)value={text:e.key};
    else return;
    e.preventDefault();event('vm',{op:'key',...value});
    if(!drag&&pointers.has(me)){gone(me);pendingMove=null;event('gone')}
    return;
  }
  if(e.key==='Escape'){closeTray();setMode('point');return}
  const key=e.key.toLowerCase();
  if(e.metaKey||e.ctrlKey){if(key==='z'){e.preventDefault();$('undo').click()}return}
  if(e.altKey||drag)return;
  const tool=({v:'point',n:'note',p:'pen',l:'ping',c:'press'})[key];
  if(tool){e.preventDefault();setMode(tool)}
});
function windowFrame(m){
  if(m.epoch!==epoch||!live)return;
  const img=$('video');
  img.onload=()=>{if(m.epoch!==epoch)return;frame=m.id;img.hidden=false;$('opening').hidden=true;if(!host)send('ack',{id:m.id})};
  img.onerror=()=>{if(!host&&m.epoch===epoch)send('ack',{id:m.id})};
  img.src='data:image/jpeg;base64,'+m.image;
}
window.receive=m=>{
  switch(m.t){
    case 'initial':initial(m);break;
    case 'pair':pairState(m);break;
    case 'pairReply':offerReply(m);break;
    case 'pairReady':waiting('Verifying the room…');break;
    case 'replyCopied':$('copyReply').querySelector('span').textContent='Reply copied';break;
    case 'replyManual':$('manualReply').hidden=false;$('manualReply').value=m.code;$('manualReply').select();break;
    case 'waiting':waiting('Waiting for the host','Compare this code with your host before joining.',m.code);break;
    case 'self':self(m);break;
    case 'roster':roster(m);break;
    case 'room':request(m);break;
    case 'controlRequest':controlRequest(m);break;
    case 'preview':
      if(host){preview=!!m.active;controlBar();setMode(preview?'press':'point')}
      break;
    case 'state':surface(m);break;
    case 'frame':windowFrame(m);break;
    case 'pad':keyboard(m.key,m.down);break;
    case 'card':card(m.note,m.front);break;
    case 'delete':notes.get(m.id)?.node.remove();notes.delete(m.id);break;
    case 'cursor':pointer(m);break;
    case 'ping':pulse(m);break;
    case 'gone':gone(m.user);break;
    case 'ink':addInk(m);break;
    case 'undo':lines.delete(m.id);drawAll();break;
    case 'clearInk':lines.clear();drawAll();break;
    case 'apps':appTray(m.apps);break;
    case 'notice':toast(m.text);break;
    case 'copied':if($('copy')){const b=$('copy'),text=b.textContent;b.textContent='Invite copied';setTimeout(()=>{if(b.isConnected)b.textContent=text},2500)}break;
  }
};
send('ready');
})();
