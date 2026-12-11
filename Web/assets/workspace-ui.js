import {dashboardBindings} from './workspace-plan.js?v=1.0.0';
export function installWorkspaceUI({getState,navigate,preview,discard,save,restore,clear}){
  const $=id=>document.getElementById(id),el=(tag,text,cls)=>{const n=document.createElement(tag);if(text)n.textContent=text;if(cls)n.className=cls;return n;};
  const button=(text,fn)=>{const b=el('button',text);b.type='button';b.onclick=fn;return b;};
  document.querySelector('.sidebar-note')?.remove();
  const nav=el('button','仪表盘');nav.id='tab-dashboard';nav.dataset.tab='dashboard';nav.setAttribute('role','tab');nav.onclick=()=>navigate('dashboard');document.querySelector('.navigation').prepend(nav);
  const dashboard=el('section');dashboard.id='pane-dashboard';dashboard.setAttribute('role','tabpanel');dashboard.setAttribute('aria-labelledby',nav.id);document.querySelector('.editor-card').prepend(dashboard);
  const main=document.querySelector('main'),footer=document.querySelector('main>footer'),scroller=el('div',null,'main-scroll');scroller.id='main-scroll';
  for(const node of [...main.childNodes])if(node!==footer)scroller.append(node);main.prepend(scroller);
  const cartButton=button('待应用清单',preview);cartButton.id='review-all-changes';cartButton.className='primary';
  const cart=$('review-card');for(const child of [...cart.children])child.hidden=true;
  const cartTitle=el('h2','待应用清单'),cartRows=el('div',null,'pending-items'),cartHint=el('p',null,'help'),cartActions=el('div',null,'cart-actions');
  const clearButton=button('清空草稿',clear);clearButton.title='清除当前待应用改动和本机保存的草稿';cartActions.append(clearButton,button('保存草稿',save),button('载入草稿',restore),cartButton,button('撤销全部',()=>discard()));cart.append(cartTitle,cartRows,cartHint,cartActions);
  const review=$('confirm'),reviewTitle=review.querySelector('h2');reviewTitle.textContent='本次改动预览';review.classList.add('submission-preview');$('cancel-write').autofocus=true;const tableHost=el('div');tableHost.id='submission-rows';$('confirm-summary').after(tableHost);
  const result=el('p',null,'help');result.id='submission-progress';result.setAttribute('role','status');cart.append(result);
  function table(rows,columns){const t=el('table',null,'mapping-table'),head=el('thead'),tr=el('tr');for(const c of columns)tr.append(el('th',c.label));head.append(tr);t.append(head);const body=el('tbody');for(const row of rows){const line=el('tr');for(const c of columns){const cell=el('td',row[c.key]??'');cell.title=row[c.key]??'';line.append(cell);}body.append(line);}t.append(body);return t;}
  const savedDialog=el('dialog',null,'saved-mappings-dialog'),savedHeading=el('h2','已保存的自定义按键'),savedList=el('div',null,'saved-mappings-list');savedHeading.id='saved-mappings-title';savedDialog.setAttribute('aria-labelledby',savedHeading.id);savedDialog.append(savedHeading,savedList,button('关闭',()=>savedDialog.close()));main.append(savedDialog);
  function showSavedMappings(){const bindings=dashboardBindings(getState());savedHeading.textContent='已保存的自定义按键 · '+bindings.length+' 项';savedList.replaceChildren(bindings.length?table(bindings,[{key:'key',label:'实体按键'},{key:'type',label:'类型'},{key:'output',label:'已保存的输出内容'}]):el('p','当前可配置按键均与默认设置一致。','help'));savedDialog.showModal();}
  function showReview(plan){tableHost.replaceChildren(table(plan.rows,[{key:'key',label:'按键／配置'},{key:'before',label:'原设置'},{key:'after',label:'新设置'}]));$('confirm-summary').textContent=`共 ${plan.rows.length} 项改动。确认后统一提交，完成前请松开全部按键。`;$('confirm-write').textContent='确认并应用全部';review.showModal();}
  function render(){
    const state=getState(),rows=state.plan?.rows??state.draftRows??[];for(const b of cartActions.children)b.disabled=state.busy;cartButton.textContent=`预览并应用（${rows.length}）`;cartButton.disabled=state.busy||!state.connected||!rows.length||!!state.planError;
    cartRows.replaceChildren();for(const row of rows){const item=el('div',null,'pending-item');item.append(el('strong',row.key),el('span',row.after));cartRows.append(item);}
    if(!rows.length)cartRows.append(el('p','还没有待应用的改动。','help'));
    cartHint.textContent=state.planError??'改动会保留在清单中，预览后一次提交。';
    dashboard.replaceChildren();const heading=el('div',null,'dashboard-heading');heading.append(el('h2','键盘概览'),el('p',state.connected?'来自最近一次键盘读回。':'连接键盘，查看设备信息与当前自定义配置。','muted'));dashboard.append(heading);
    const bindings=dashboardBindings(state),cards=el('div',null,'dashboard-cards');
    const info=[['连接状态',state.connected?'USB 已连接':'未连接'],['设备',state.deviceName??'—'],['USB 标识',state.baseline?`${state.baseline.vendorID.toString(16).padStart(4,'0').toUpperCase()} : ${state.baseline.productID.toString(16).padStart(4,'0').toUpperCase()}`:'—'],['自定义按键',state.mapping?String(bindings.length):'—'],['宏绑定',state.baseline?String(Array.from({length:126},(_,i)=>state.baseline.keymap[i*3]).filter(v=>v===112||v===113).length):'—'],['最近同步',state.syncedAt?new Date(state.syncedAt).toLocaleTimeString():'—']];
    for(const [name,value] of info){const card=el('article',null,'dashboard-stat');card.append(el('span',name),el('strong',value));cards.append(card);}dashboard.append(cards);
    const deviceDetails=el('details',null,'dashboard-device-details');deviceDetails.append(el('summary','USB 接口详情'));
    const properties=el('dl',null,'device-properties'),device=state.device;
    const reportIDs=key=>{const ids=new Set();function visit(collection){for(const report of collection[key]??[])ids.add(report.reportId);for(const child of collection.children??[])visit(child);}for(const collection of device?.collections??[])visit(collection);return ids.size?[...ids].map(id=>'0x'+id.toString(16).padStart(2,'0').toUpperCase()).join('、'):'—';};
    const metadata=[['设备名称',device?.productName??'—'],['访问接口','WebHID / USB'],['输入报告 ID',reportIDs('inputReports')],['输出报告 ID',reportIDs('outputReports')],['特征报告 ID',reportIDs('featureReports')],['协议设备信息',state.baseline?.deviceInfo?.map(v=>v.toString(16).padStart(2,'0').toUpperCase()).join(' ')??'—']];
    for(const [name,value] of metadata){const entry=el('div');entry.append(el('dt',name),el('dd',value));properties.append(entry);}deviceDetails.append(properties);dashboard.append(deviceDetails);
    dashboard.append(el('p','网页版当前可读取设备名称、USB 标识与 HID 报告信息。SN、电量、购买日期和累计使用时长暂无可读取来源；Mac 版可额外读取系统提供的设备描述。','help'));
    const section=el('section',null,'dashboard-mappings'),show=button(state.mapping?'查看已保存按键（'+bindings.length+'）':'查看已保存按键',showSavedMappings);show.disabled=!state.connected||!state.mapping;section.append(show);dashboard.append(section);
    cart.hidden=state.tab==='device'||state.tab==='dashboard';
    cart.parentElement.classList.toggle('dashboard-page',state.tab==='dashboard');
  }
  return {render,showReview};
}
