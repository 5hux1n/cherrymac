import {keyPresets} from './key-presets.js?v=1.0.0';

const physicalCodes={Enter:40,Escape:41,Backspace:42,Tab:43,Space:44,Minus:45,Equal:46,BracketLeft:47,BracketRight:48,Backslash:49,Semicolon:51,Quote:52,Backquote:53,Comma:54,Period:55,Slash:56,CapsLock:57,PrintScreen:70,ScrollLock:71,Pause:72,Insert:73,Home:74,PageUp:75,Delete:76,End:77,PageDown:78,ArrowRight:79,ArrowLeft:80,ArrowDown:81,ArrowUp:82,NumLock:83,NumpadDivide:84,NumpadMultiply:85,NumpadSubtract:86,NumpadAdd:87,NumpadEnter:88,Numpad0:98,NumpadDecimal:99,ContextMenu:101};
for(let i=0;i<26;i++)physicalCodes[`Key${String.fromCharCode(65+i)}`]=4+i;
for(let i=1;i<=9;i++){physicalCodes[`Digit${i}`]=29+i;physicalCodes[`Numpad${i}`]=88+i;}physicalCodes.Digit0=39;
for(let i=1;i<=24;i++)physicalCodes[`F${i}`]=i<=12?57+i:91+i;
const maskOf=e=>(e.ctrlKey?1:0)|(e.shiftKey?2:0)|(e.altKey?4:0)|(e.metaKey?8:0);
export function captureLabels(mask,key=''){
  let parts=[[1,'⌃'],[2,'⇧'],[4,'⌥'],[8,'⌘']].filter(([bit])=>mask&bit).map(([,label])=>label);
  if(parts.length>2)parts=[parts.slice(0,-1).join(''),parts.at(-1)];
  if(key)parts.push(key);
  return [...parts,'','',''].slice(0,3);
}
export function installKeyEditor({getState,stage,run}){
  const $=id=>document.getElementById(id),pane=$('pane-keys'),legacy=document.createElement('div');legacy.hidden=true;
  while(pane.firstChild)legacy.append(pane.firstChild);pane.append(legacy);
  const el=(tag,text,cls)=>{const n=document.createElement(tag);if(text)n.textContent=text;if(cls)n.className=cls;return n;};
  const button=(text,fn,cls)=>{const b=el('button',text,cls);b.type='button';b.onclick=fn;return b;};
  const root=el('section',null,'key-action-editor'),title=el('h2');title.id='key-editor-title';root.setAttribute('aria-labelledby',title.id);
  const current=el('p',null,'key-current-output'),keyMessage=el('p',null,'key-stage-message help'),label=el('h3','常用功能'),quick=el('div',null,'function-cards'),recent=el('div',null,'recent-functions');
  const recentTitle=el('h3','最近使用');recent.append(recentTitle);
  const choices=new Map(),sig=r=>r.join(',');let state=null,mode='preset',recentIDs=[];
  try{recentIDs=JSON.parse(localStorage.getItem('CherryMacRecentFunctions')??'[]').filter(id=>keyPresets.some(p=>p.id===id)).slice(0,6);}catch{}
  function select(preset){state=getState();mode='preset';choices.set(state.key.slot,{record:sig(preset.record),id:preset.id});recentIDs=[preset.id,...recentIDs.filter(id=>id!==preset.id)].slice(0,6);try{localStorage.setItem('CherryMacRecentFunctions',JSON.stringify(recentIDs));}catch{};return run(()=>stage(preset.record));}
  const shortNames={screenshot:'截图',refresh:'刷新',calculator:'计算器','delete-forward':'删除',copy:'复制',paste:'粘贴'};
  for(const id of Object.keys(shortNames)){const p=keyPresets.find(p=>p.id===id);const b=button(shortNames[id],()=>select(p),'function-card');b.title=p.label;b.dataset.preset=id;quick.append(b);}
  const actions=el('div',null,'function-actions');
  const library=el('dialog',null,'function-library');library.id='function-library';library.setAttribute('aria-labelledby','function-library-title');
  const head=el('div',null,'tools-heading'),h=el('h2','选择功能');h.id='function-library-title';head.append(h,button('关闭',()=>library.close()));
  const search=el('input');search.type='search';search.placeholder='搜索功能，例如：截图、刷新、锁屏';search.setAttribute('aria-label','搜索功能');search.autocomplete='off';
  const categories=el('div',null,'function-categories'),results=el('div',null,'function-results'),count=el('p',null,'help');let category='全部';
  function filter(){const query=search.value.trim().toLowerCase().replace(/\s+/g,'');results.replaceChildren();
    const matches=keyPresets.filter(p=>(category==='全部'||p.group===category)&&(!query||(p.label+p.group+p.id).toLowerCase().replace(/\s+/g,'').includes(query)));
    for(const p of matches){const b=button(p.label,()=>{library.close();select(p);},'function-card');const small=el('small',p.group);b.append(small);results.append(b);}count.textContent=matches.length?`${matches.length} 项功能`:'没有找到，试试其他关键词。';
    for(const b of categories.children)b.setAttribute('aria-pressed',String(b.textContent===category));
  }
  for(const name of ['全部',...new Set(keyPresets.map(p=>p.group))])categories.append(button(name,()=>{category=name;filter();}));
  search.oninput=filter;library.append(head,search,categories,count,results);document.body.append(library);
  const more=button('更多功能',()=>{search.value='';category='全部';filter();library.showModal();search.focus();});more.title='浏览或搜索全部可用功能';actions.append(more);
  const entry=el('div',null,'key-entry'),capture=el('div',null,'key-capture');capture.setAttribute('role','group');capture.setAttribute('aria-label','按键或快捷键录入');
  let recording=false,captureSlot=null;
  function paintCapture(mask,key=''){const labels=captureLabels(mask,key);for(const [i,box] of [...capture.children].entries())box.textContent=labels[i]||(recording?'…':'—');const enabled=state?.editable&&!state?.busy;startCapture.disabled=!enabled||recording;exitCapture.disabled=!enabled||!recording;}
  function beginCapture(){recording=true;captureSlot=getState().key.slot;capture.classList.add('recording');paintCapture(0);}
  function stopCapture(){recording=false;capture.classList.remove('recording');}
  for(let i=0;i<3;i++){const box=button('',beginCapture,'capture-key-box');box.setAttribute('aria-label','快捷键录入框 '+(i+1));box.title='点击后按下目标按键或组合键，Esc 取消';capture.append(box);}
  const captureActions=el('div',null,'function-actions'),startCapture=button('开始录入',()=>{beginCapture();capture.firstChild.focus();}),exitCapture=button('退出录入',()=>{stopCapture();render();});captureActions.append(startCapture,exitCapture);
  capture.onfocusout=e=>{if(!capture.contains(e.relatedTarget)){stopCapture();render();}};
  const captureHelp=el('p','也可以在下方虚拟键盘点选。','help');
  const custom=el('div',null,'virtual-keyboard');custom.hidden=true;
  const keyControl=$('shortcut-key'),modifiers=document.querySelector('.modifiers');
  const mods=el('div',null,'capture-modifiers');for(const input of modifiers.querySelectorAll('input')){const label=input.closest('label');mods.append(label);input.onchange=()=>applyVirtual();}
  const grid=el('div',null,'virtual-key-grid');
  for(const option of keyControl.options){const value=Number(option.value),name=option.textContent.replace(/\s*·\s*\d+$/,'');const b=button(name,()=>{keyControl.value=String(value);applyVirtual();});b.dataset.usage=String(value);grid.append(b);}
  function applyVirtual(){state=getState();const mask=[...mods.querySelectorAll('input:checked')].reduce((n,i)=>n|Number(i.value),0),record=[32,mask,Number(keyControl.value)];choices.set(state.key.slot,{record:sig(record),id:'custom'});mode='custom';run(()=>stage(record));}
  capture.onkeydown=e=>{if(!recording||e.isComposing||e.repeat)return;if(e.code==='Escape'){e.preventDefault();e.stopPropagation();stopCapture();render();return;}e.preventDefault();e.stopPropagation();const usage=physicalCodes[e.code];if(usage==null){paintCapture(maskOf(e));return;}state=getState();const record=[32,maskOf(e),usage];choices.set(state.key.slot,{record:sig(record),id:'custom'});mode='custom';stopCapture();run(()=>stage(record));};
  capture.onkeyup=e=>{if(recording){e.preventDefault();e.stopPropagation();paintCapture(maskOf(e));}};
  const virtual=button('点选虚拟键盘',()=>{custom.hidden=!custom.hidden;virtual.setAttribute('aria-expanded',String(!custom.hidden));});virtual.setAttribute('aria-expanded','false');virtual.setAttribute('aria-controls','virtual-output-keyboard');custom.id='virtual-output-keyboard';custom.append(mods,grid);entry.append(capture,captureActions,captureHelp,custom);
  virtual.textContent='虚拟键盘';actions.append(virtual);const reset=button('恢复默认',()=>{state=getState();if(state.factoryRecord)run(()=>stage(state.factoryRecord));});reset.title='恢复当前按键的默认功能';actions.append(reset);entry.hidden=false;
  const setup=el('div',null,'key-app-setup'),setupText=el('p','首次使用此功能，点一下启用；以后直接提交即可。','help'),setupLink=el('a');setupLink.className='key-setup-link';setup.append(setupText,setupLink);
  const hint=el('p',null,'help');keyMessage.setAttribute('role','status');root.append(title,current,keyMessage,label,quick,actions,entry,recent,setup,hint);pane.append(root);
  function render(){state=getState();const cached=choices.get(state.key.slot),preset=keyPresets.find(p=>p.id===(cached?.record===sig(state.record)?cached.id:''))??keyPresets.find(p=>sig(p.record)===sig(state.record));
    title.textContent=`${state.key.label.replaceAll('\n',' ')} 的功能`;current.textContent=`当前配置：${preset?.label??(state.record[0]===32?'按键／快捷键':'保留当前功能')}`;
    const enabled=state.editable&&!state.busy;for(const b of root.querySelectorAll('button,input'))b.disabled=!enabled;
    reset.disabled=!enabled||!state.factoryRecord;for(const b of quick.children)b.setAttribute('aria-pressed',String(b.dataset.preset===preset?.id));
    const recentButtons=el('div',null,'recent-function-buttons');for(const id of recentIDs){const p=keyPresets.find(p=>p.id===id),b=button(shortNames[id]??p.label,()=>select(p));b.title=p.label;recentButtons.append(b);}recent.replaceChildren(recentTitle,recentButtons);recent.hidden=!recentIDs.length;for(const b of recent.querySelectorAll('button'))b.disabled=!enabled;
    if(recording&&(captureSlot!==state.key.slot||!enabled))stopCapture();
    const keyName=state.record[0]===32&&state.record[2]!==0?[...keyControl.options].find(o=>Number(o.value)===state.record[2])?.textContent.replace(/\s*·\s*\d+$/,'')??'按键':'';
    if(!recording)paintCapture(state.record[0]===32?state.record[1]:0,keyName);
    keyMessage.textContent=state.changed?state.key.label.replaceAll('\n',' ')+' → '+(preset?.label??captureLabels(state.record[1],keyName).filter(Boolean).join(''))+'，已加入待应用清单。':'';keyMessage.hidden=!state.changed;
    for(const input of mods.querySelectorAll('input'))input.checked=!!(state.record[1]&Number(input.value));if(state.record[0]===32)keyControl.value=String(state.record[2]);
    hint.textContent=!state.editable?'这个按键保留键盘内部功能。':'选择后会加入待应用清单，可以继续设置其他按键。';setup.hidden=!preset?.macApp;
    if(preset?.macApp){setupLink.textContent=`在 Mac 上启用${preset.label.replace(/^打开/,'')}`;setupLink.href=`cherrymac://setup/${preset.macApp}`;}
  }
  return {render};
}
