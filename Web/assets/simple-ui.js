// V1 presentation only. Existing handlers, drafts and USB transactions stay intact.
export function installSimpleUI({navigate}) {
  if(document.documentElement.dataset.v1!=='true')return;
  const $=id=>document.getElementById(id);
  document.body.classList.add('simple-ui');
  const navigation=document.querySelector('.navigation');
  for(const id of ['tab-keys','tab-macros','tab-text','tab-profiles'])if($(id))navigation.append($(id));
  $('tab-keys').textContent='改键';$('tab-profiles').textContent='备份';$('tab-device').hidden=true;
  const panel=document.createElement('section');panel.id='pane-advanced';panel.setAttribute('role','tabpanel');panel.setAttribute('aria-labelledby','tab-advanced');
  function group(title){const section=document.createElement('section'),h=document.createElement('h2'),row=document.createElement('div');h.textContent=title;row.className='tools-actions';section.append(h,row);panel.append(section);return row;}
  const diagnosticButton=document.createElement('button');diagnosticButton.type='button';diagnosticButton.textContent='设备、日志与诊断';diagnosticButton.onclick=()=>navigate('device');group('连接与排查').append(diagnosticButton);
  function move(ids,parent){for(const id of ids)if($(id))parent.append($(id));}
  move(['export-windows'],group('格式转换'));
  move(['text-import','text-export','text-history','text-history-import'],group('文本配置文件'));
  move(['copy-macro','clear-macros','load-macro-draft','official-macros'],group('宏管理'));
  document.querySelector('.editor-card').append(panel);
  const opener=document.createElement('button');opener.id='tab-advanced';opener.type='button';opener.dataset.tab='advanced';opener.setAttribute('role','tab');opener.textContent='调试';opener.onclick=()=>navigate('advanced');navigation.append(opener);
  const macro=$('pane-macros'),advanced=document.createElement('details');advanced.id='advanced-macro-editor';advanced.className='advanced';
  const summary=document.createElement('summary');summary.textContent='高级步骤编辑';advanced.append(summary);
  const clearRow=$('clear-macro-steps').closest('.form-row'),stepFiles=$('import-macro-steps').closest('details'),addRow=$('add-pair').closest('.form-row'),longHelp=macro.lastElementChild;
  advanced.append(clearRow,$('macro-steps'),stepFiles,addRow,longHelp);macro.append(advanced);$('macro-recording').open=true;
  const rawPreferences=$('macro-recording').querySelector('.form-row'),recordingOptions=document.createElement('details');recordingOptions.className='advanced';
  const recordingSummary=document.createElement('summary');recordingSummary.textContent='录制选项';recordingOptions.append(recordingSummary,rawPreferences,$('record-mouse').closest('label'));$('macro-recording').append(recordingOptions);
  advanced.prepend($('macro-removal').closest('label'));$('macro-summary').classList.add('technical-summary');
  const text=$('pane-text');if(text){
    $('text-edit-open').textContent='编辑文字与按键';$('text-install').textContent='应用文本设置';$('text-load').textContent='载入上次保存';$('text-restore').textContent='撤回上次文本设置';
    const bridgeHeading=[...text.querySelectorAll('h3')].find(h=>h.textContent==='在 Mac 应用里输入文本');
    if(bridgeHeading){const bridge=document.createElement('details');bridge.className='advanced';const label=document.createElement('summary');label.textContent='连接 Mac 文本服务';bridge.append(label);let node=bridgeHeading.nextSibling;while(node){const next=node.nextSibling;bridge.append(node);node=next;}bridgeHeading.replaceWith(bridge);}
  }
  $('export').textContent='保存一份备份';$('import').textContent='打开配置文件';$('discard').textContent='撤销未应用的修改';
  document.querySelector('.eyebrow')?.remove();
  const notice=document.querySelector('main > .notice');if(notice){notice.removeAttribute('role');notice.classList.add('quiet-note');notice.textContent='使用 USB 有线连接。应用设置时会自动备份。';}
}
