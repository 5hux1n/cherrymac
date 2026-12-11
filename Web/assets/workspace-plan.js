import {clone,equal,requireThat,validateProfile,prepareHostTextInstallation} from './model.js?v=1.0.0';
import {macroProductPlan} from './product-macros.js?v=1.0.0';
import {makeKeymapPlan,sameSnapshot} from './writer.js?v=1.0.0';
import {keys,describe,usageNames} from './layout.js?v=1.0.0';
import {keyPresets} from './key-presets.js?v=1.0.0';
export const changedSlots=(a,b)=>Array.from({length:126},(_,i)=>i).filter(i=>!equal(a.keymap.slice(i*3,i*3+3),b.keymap.slice(i*3,i*3+3)));
export function outputName(record,profile,slot){
  if([112,113].includes(record[0])){const name=profile?.macroBindings?.[slot],mode=profile?.macroModes?.[slot]??{mode:'count',count:1};return name?`宏：${name} · ${mode.mode==='held'?'按住持续':mode.mode==='toggle'?'再次按键停止':`执行 ${mode.count} 次`}`:describe(record);}
  return keyPresets.find(p=>equal(p.record,record))?.label??describe(record);
}
const macroIdentity=p=>JSON.stringify([p?.macros??[],p?.macroBindings??null,p?.macroModes??{}]);
const macroSummary=macro=>macro?`${macro.steps.length} 个步骤\n`+macro.steps.map(s=>{const action=s.kind==='mouseX'||s.kind==='mouseY'?`${s.kind==='mouseX'?'横向':'纵向'}移动 ${s.pressed?-(s.usage||256):s.usage}`:`${s.pressed?'按下':'松开'} ${s.kind==='mouse'?`鼠标 ${s.usage}`:usageNames[s.usage]??`HID ${s.usage}`}`;return `${action} · 等待 ${s.delayMilliseconds} ms`;}).join('\n'):'未保存';
export function submissionPlan({profile,baseline,baselineProfile,mapping,textRoot,textQueued=false}){
  validateProfile(profile);requireThat(baseline,'请先连接并读取键盘。');
  requireThat(equal(profile.snapshot.deviceInfo,baseline.deviceInfo),'配置来自不同设备或固件，请重新读取。');
  let current=clone(baseline);const phases=[];
  const macroChanged=macroIdentity(profile)!==macroIdentity(baselineProfile??profile);
  if(macroChanged){const wanted=macroProductPlan(profile,current,mapping);if(!sameSnapshot(wanted,current)){phases.push({kind:'macro',before:clone(current),target:clone(wanted)});current=wanted;}}
  const keymap=clone(current.keymap);
  for(let slot=0;slot<126;slot++){
    const desired=profile.snapshot.keymap.slice(slot*3,slot*3+3),original=baseline.keymap.slice(slot*3,slot*3+3);
    if(equal(desired,original)||[112,113,161].includes(desired[0]))continue;
    // Macro removals have already been handled by the macro stage.
    if([112,113].includes(current.keymap[slot*3]))continue;
    keymap.splice(slot*3,3,...desired);
  }
  const wanted=makeKeymapPlan({...current,keymap},current);
  if(!sameSnapshot(wanted,current)){phases.push({kind:'keys',before:clone(current),target:clone(wanted)});current=wanted;}
  let textPlan=null;
  if(textQueued){requireThat(textRoot&&mapping?.factoryKeymap,'请先读取键盘并完成文本编辑。');textPlan=prepareHostTextInstallation(textRoot,mapping.factoryKeymap,current);
    for(const slot of changedSlots(baseline,current))if(!equal(current.keymap.slice(slot*3,slot*3+3),textPlan.expected.keymap.slice(slot*3,slot*3+3)))throw new Error(`${keys.find(k=>k.slot===slot)?.label??'按键'} 同时设置了文本和其他功能，请保留其中一个。`);
    phases.push({kind:'text',before:clone(current),target:clone(textPlan.expected),plan:clone(textPlan)});current=textPlan.expected;
  }
  const textBySlot=new Map(textPlan?.bindings.map(b=>[b.physicalSlot,b.plan.originalText])??[]);
  const slots=new Set([...changedSlots(baseline,current),...(textQueued?textBySlot.keys():[])]);
  const rows=[...slots].sort((a,b)=>a-b).map(slot=>({slot,key:keys.find(k=>k.slot===slot)?.label.replaceAll('\n',' / ')??`按键 ${slot}`,before:outputName(baseline.keymap.slice(slot*3,slot*3+3),baselineProfile,slot),after:textBySlot.has(slot)?`文本：${textBySlot.get(slot)}`:outputName(current.keymap.slice(slot*3,slot*3+3),profile,slot)}));
  if(macroChanged){
    const oldMacros=new Map((baselineProfile?.macros??[]).map(m=>[m.name,m])),newMacros=new Map(profile.macros.map(m=>[m.name,m]));
    for(const name of new Set([...oldMacros.keys(),...newMacros.keys()]))if(!equal(oldMacros.get(name),newMacros.get(name)))rows.push({key:`宏：${name}`,before:macroSummary(oldMacros.get(name)),after:macroSummary(newMacros.get(name))});
  }
  return {before:clone(baseline),target:clone(current),phases,rows,profile:clone(profile),textRoot:clone(textRoot),textQueued,macroChanged};
}
export function dashboardBindings({baseline,baselineProfile,mapping,installedTextRoot}){
  if(!baseline||!mapping?.factoryKeymap)return [];
  let texts=new Map();if(installedTextRoot)try{texts=new Map(prepareHostTextInstallation(installedTextRoot,mapping.factoryKeymap,baseline).bindings.map(b=>[b.physicalSlot,b.plan.originalText]));}catch{}
  return keys.filter(k=>![6,71].includes(k.slot)&&!equal(baseline.keymap.slice(k.slot*3,k.slot*3+3),mapping.factoryKeymap.slice(k.slot*3,k.slot*3+3))).map(k=>{
    const record=baseline.keymap.slice(k.slot*3,k.slot*3+3),name=baselineProfile?.macroBindings?.[k.slot],macro=baselineProfile?.macros?.find(m=>m.name===name);
    let detail=outputName(record,baselineProfile,k.slot);
    if(record[0]===161)detail=texts.has(k.slot)?`文本：${texts.get(k.slot)}`:'文本快捷输入';
    if(macro)detail+=` · ${macro.steps.length} 个步骤`;
    return {slot:k.slot,key:k.label.replaceAll('\n',' / '),output:detail,type:record[0]===161?'文本':[112,113].includes(record[0])?'宏':'按键',detail:macro?macro.steps.map(s=>`${s.pressed?'按下':'松开'} ${s.usage} · ${s.delayMilliseconds} ms`).join('\n'):detail};
  });
}
