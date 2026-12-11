import AppKit
import IOKit
import IOKit.hid
#if CHERRY_V1
// Registry descriptors only: no device opens or HID commands.
struct WorkspaceUSBOverview {
    let fields:[(String,String)]
    var details:[(String,String)]=[]
    static func fields(_ properties:[String:Any])->[(String,String)] {
        func text(_ key:String)->String {
            let value=(properties[key] as? String)?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
            return value.isEmpty ? "设备未提供":value
        }
        func number(_ key:String)->Int? {
            guard let n=properties[key] as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID(),n.doubleValue.isFinite,n.doubleValue>=0,n.doubleValue.rounded()==n.doubleValue,n.doubleValue<Double(Int.max) else{return nil}
            return n.intValue
        }
        func hex(_ key:String)->String {number(key).map{String(format:"0x%04X",$0)} ?? "设备未提供"}
        let battery=number("BatteryPercent").flatMap{(0...100).contains($0) ? "\($0)%":nil} ?? "设备未提供"
        let reports=["MaxInputReportSize","MaxOutputReportSize","MaxFeatureReportSize"].map{number($0).map(String.init) ?? "—"}.joined(separator:" / ")
        return [("型号",text("Product")),("制造商",text("Manufacturer")),("连接方式",text("Transport")),
                ("USB 标识",hex("VendorID")+" : "+hex("ProductID")),("USB 设备修订",hex("VersionNumber")),("序列号 SN",text("SerialNumber")),
                ("电池电量",battery),("USB 位置 ID",hex("LocationID")),("国家代码",number("CountryCode").map(String.init) ?? "设备未提供"),
                ("报告长度 · 输入 / 输出 / 特征",reports+" 字节"),("请求报告间隔 · µs",number("ReportInterval").map(String.init) ?? "设备未提供"),("固件版本", "暂无已确认的读取来源")]
    }
    static func read()->WorkspaceUSBOverview? {
        let matching:[String:Any]=[kIOProviderClassKey:"IOHIDDevice","IOPropertyMatch":[kIOHIDVendorIDKey:0x046a,kIOHIDProductIDKey:0x01ce]]
        var iterator:io_iterator_t=0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,matching as CFDictionary,&iterator)==KERN_SUCCESS else{return nil}
        defer{IOObjectRelease(iterator)}
        var devices:[WorkspaceUSBOverview]=[]
        while true {
            let service=IOIteratorNext(iterator);if service==0{break};defer{IOObjectRelease(service)}
            var raw:Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service,&raw,kCFAllocatorDefault,0)==KERN_SUCCESS,var properties=raw?.takeRetainedValue() as? [String:Any],properties["Transport"] as? String=="USB"{
                let usb=usbProperties(service)
                if properties["SerialNumber"]==nil{properties["SerialNumber"]=usb["USB Serial Number"] ?? usb["kUSBSerialNumberString"]}
                let keys=[("USB 标准版本 BCD","bcdUSB"),("USB 总线地址","USB Address"),("控制端点最大包长","bMaxPacketSize0"),("设备类别","bDeviceClass"),("设备子类别","bDeviceSubClass"),("设备协议","bDeviceProtocol"),("配置数量","bNumConfigurations"),("当前配置","kUSBCurrentConfiguration"),("序列号描述符索引","iSerialNumber")]
                let extra=keys.compactMap{label,key -> (String,String)? in guard let n=usb[key] as? NSNumber else{return nil};return (label,key=="bcdUSB" ? String(format:"0x%04X",n.intValue):n.stringValue)}
                devices.append(.init(fields:fields(properties),details:extra))
            }
        }
        guard devices.count==1 else{return nil}
        return devices[0]
    }
    private static func usbProperties(_ service:io_registry_entry_t)->[String:Any] {
        var entry=service;IOObjectRetain(entry);defer{IOObjectRelease(entry)}
        for _ in 0..<8{
            var parent:io_registry_entry_t=0
            guard IORegistryEntryGetParentEntry(entry,kIOServicePlane,&parent)==KERN_SUCCESS else{return [:]}
            IOObjectRelease(entry);entry=parent
            if IOObjectConformsTo(entry,"IOUSBHostDevice") != 0{
                var raw:Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(entry,&raw,kCFAllocatorDefault,0)==KERN_SUCCESS,let properties=raw?.takeRetainedValue() as? [String:Any],(properties["idVendor"] as? NSNumber)?.intValue==0x046a,(properties["idProduct"] as? NSNumber)?.intValue==0x01ce else{return [:]}
                return properties
            }
        }
        return [:]
    }
}
struct WorkspaceChange {let slot:Int?;let key:String;let before:String;let after:String}
struct WorkspaceSubmission {
    enum Phase {case macros(HardwareSnapshot,HardwareSnapshot);case keys(HardwareSnapshot,HardwareSnapshot);case text(WindowsProfile.HostTextInstallation)}
    let before:HardwareSnapshot;let target:HardwareSnapshot;let draft:HardwareProfile;let textData:Data?;let rows:[WorkspaceChange];let phases:[Phase];let macroChanged:Bool
    static func output(_ record:[UInt8],profile:HardwareProfile?,slot:Int)->String{
        if [UInt8(0x70),0x71].contains(record[0]),let name=profile?.macroBindings?[slot]{return "宏：\(name) · \((profile?.macroModes?[slot] ?? .once).label)"}
        if let preset=SimpleKeyPreset.all.first(where:{$0.record==record}){return preset.label}
        if record[0]==0x20,record[1]==0,let key=keyboardLayout().first(where:{$0.usage=="7:\(record[2])"}){return key.label.replacingOccurrences(of:"\n",with:" / ")}
        return CherryMatrix.describe(record)
    }
    static func macroSummary(_ macro:KeyboardMacro?)->String{
        guard let macro else{return "未保存"}
        return "\(macro.steps.count) 个步骤\n"+macro.steps.map{step in
            let action=step.isMovement ? "\(step.kind == .mouseX ? "横向":"纵向")移动 \(step.movementValue)":"\(step.pressed ? "按下":"松开") \(step.kind == .mouse ? "鼠标 \(step.usage)":output([32,0,step.usage],profile:nil,slot:0))"
            return "\(action) · 等待 \(step.delayMilliseconds) ms"
        }.joined(separator:"\n")
    }
    static func make(draft:HardwareProfile,before:HardwareSnapshot,readProfile:HardwareProfile?,mapping:LightingMappingContext?,textData:Data?)throws->WorkspaceSubmission{
        try draft.validate();guard draft.snapshot.deviceInfo==before.deviceInfo else{throw HardwareError(message:"配置来自不同设备或固件，请重新读取。")};var current=before;var phases:[Phase]=[]
        let macroChanged=readProfile.map{$0.macros != draft.macros || $0.macroBindings != draft.macroBindings || $0.macroModes != draft.macroModes} ?? false
        if macroChanged{
            if draft.macroStorageLayout == .officialBindings || draft.lightingMapping != nil{guard draft.lightingMapping==mapping,mapping != nil else{throw HardwareError(message:"请重新读取键盘，核对宏映射。")}}
            var target=try draft.macroStorageLayout == .officialBindings ? draft.officialMacroReceipt(before:current).expected:draft.resolvedMacros()
            target.parameters=current.parameters;target.colors=current.colors
            for slot in 0..<126 where ![UInt8(0x70),0x71].contains(current.keymap[slot*3]) && ![UInt8(0x70),0x71].contains(target.keymap[slot*3]){target.keymap.replaceSubrange(slot*3..<slot*3+3,with:current.keymap[slot*3..<slot*3+3])}
            target=try MacroWriteAuthorization(baseline:current,target:target,allowUnbounded:true).expected
            if !target.hasSameConfiguration(as:current){phases.append(.macros(current,target));current=target}
        }
        var keymap=current.keymap
        for slot in 0..<126{
            let range=slot*3..<slot*3+3,record=Array(draft.snapshot.keymap[range])
            if draft.snapshot.keymap[range]==before.keymap[range] || [UInt8(0x70),0x71,0xA1].contains(record[0]) || [UInt8(0x70),0x71].contains(current.keymap[slot*3]){continue}
            keymap.replaceSubrange(range,with:record)
        }
        let keyTarget=try KeymapWriteAuthorization(baseline:current,keymap:keymap).expected
        if !keyTarget.hasSameConfiguration(as:current){phases.append(.keys(current,keyTarget));current=keyTarget}
        var texts:[Int:String]=[:]
        if let textData{
            guard let mapping else{throw HardwareError(message:"请先读取键盘默认键位表，再加入文本配置。")}
            let plan=try WindowsProfile.HostTextInstallation(officialJSON:textData,factoryKeymap:mapping.factoryKeymap,baseline:current)
            for slot in 0..<126 where before.keymap[slot*3..<slot*3+3] != current.keymap[slot*3..<slot*3+3] && current.keymap[slot*3..<slot*3+3] != plan.expected.keymap[slot*3..<slot*3+3]{throw HardwareError(message:"同一个按键同时设置了文本和其他功能，请保留其中一个。")}
            texts=Dictionary(uniqueKeysWithValues:plan.bindings.map{($0.physicalSlot,$0.plan.originalText)})
            phases.append(.text(plan));current=plan.expected
        }
        let labels=Dictionary(uniqueKeysWithValues:keyboardLayout().compactMap{k in CherryMatrix.slot(k).map{($0,k.label.replacingOccurrences(of:"\n",with:" / "))}})
        var rows:[WorkspaceChange]=[]
        for slot in 0..<126 where before.keymap[slot*3..<slot*3+3] != current.keymap[slot*3..<slot*3+3] || texts[slot] != nil{
            rows.append(.init(slot:slot,key:labels[slot] ?? "按键 \(slot)",before:output(Array(before.keymap[slot*3..<slot*3+3]),profile:readProfile,slot:slot),after:texts[slot].map{"文本："+$0} ?? output(Array(current.keymap[slot*3..<slot*3+3]),profile:draft,slot:slot)))
        }
        if macroChanged{
            let old=Dictionary(uniqueKeysWithValues:(readProfile?.macros ?? []).map{($0.name,$0)}),new=Dictionary(uniqueKeysWithValues:draft.macros.map{($0.name,$0)})
            for name in Set(old.keys).union(new.keys).sorted() where old[name] != new[name]{rows.append(.init(slot:nil,key:"宏：\(name)",before:macroSummary(old[name]),after:macroSummary(new[name])))}
        }
        return .init(before:before,target:current,draft:draft,textData:textData,rows:rows,phases:phases,macroChanged:macroChanged)
    }
}

final class WorkspaceTextCapture:NSView {
    var captured:(([UInt8])->Void)?
    private var recording=false,record:[UInt8]=[32,0,0]
    private let boxes=(0..<3).map{_ in NSButton(title:"",target:nil,action:nil)}
    let startButton=NSButton(title:"开始录入",target:nil,action:nil),exitButton=NSButton(title:"退出录入",target:nil,action:nil)
    override init(frame:NSRect){super.init(frame:frame)
        for (i,box) in boxes.enumerated(){box.target=self;box.action=#selector(beginCapture);box.alignment = .center;box.font = .systemFont(ofSize:15,weight:.medium);box.toolTip="点击后按下目标按键或组合键，Esc 取消";box.setAccessibilityLabel("快捷键录入框 \(i+1)");addSubview(box)}
        startButton.target=self;startButton.action=#selector(beginCapture);exitButton.target=self;exitButton.action=#selector(cancelCapture)
        addSubview(startButton);addSubview(exitButton);show(record)
    }
    required init?(coder:NSCoder){fatalError()}
    override var acceptsFirstResponder:Bool{true}
    override var isFlipped:Bool{true}
    override func layout(){super.layout();let width=(bounds.width-24)/3;for (i,box) in boxes.enumerated(){box.frame=NSRect(x:CGFloat(i)*(width+12),y:0,width:width,height:42)};startButton.frame=NSRect(x:0,y:54,width:100,height:30);exitButton.frame=NSRect(x:112,y:54,width:100,height:30)}
    static func labels(mask:UInt8,key:String)->[String]{
        var parts:[String]=[]
        for (bit,name) in [(UInt8(1),"⌃"),(2,"⇧"),(4,"⌥"),(8,"⌘")] where mask & bit != 0{parts.append(name)}
        // Keep every modifier when a shortcut needs more than three labels.
        if parts.count>2{parts=[parts.dropLast().joined(),parts.last!]}
        if !key.isEmpty{parts.append(key)}
        return Array((parts+["","",""]).prefix(3))
    }
    private func show(_ value:[UInt8]){
        let key=value[0]==32 && value[2] != 0 ? CherryMatrix.describe([32,0,value[2]]):""
        let labels=Self.labels(mask:value[0]==32 ? value[1]:0,key:key)
        for (i,box) in boxes.enumerated(){box.title=labels[i].isEmpty ? (recording ? "…":"—"):labels[i];box.setAccessibilityValue(box.title)}
        startButton.isEnabled = !recording;exitButton.isEnabled=recording
    }
    func setRecord(_ value:[UInt8]){record=value;if !recording{show(value)}}
    @objc func beginCapture(){recording=true;window?.makeFirstResponder(self);show([32,0,0])}
    @objc func cancelCapture(){recording=false;show(record);if window?.firstResponder === self{window?.makeFirstResponder(nil)}}
    override func resignFirstResponder()->Bool{recording=false;show(record);return super.resignFirstResponder()}
    override func flagsChanged(with event:NSEvent){if recording{show([32,Self.mask(event.modifierFlags),0])}}
    private static func mask(_ flags:NSEvent.ModifierFlags)->UInt8{var mask:UInt8=0;if flags.contains(.control){mask|=1};if flags.contains(.shift){mask|=2};if flags.contains(.option){mask|=4};if flags.contains(.command){mask|=8};return mask}
    override func keyDown(with event:NSEvent){guard recording,!event.isARepeat else{return};if event.keyCode==53{recording=false;show(record);return}
        guard let usage=WorkspaceKeyboardCodes.hid[event.keyCode] else{return}
        record=[32,Self.mask(event.modifierFlags),usage];recording=false;show(record);captured?(record)
    }
    override func performKeyEquivalent(with event:NSEvent)->Bool{guard recording else{return false};keyDown(with:event);return true}
}
enum WorkspaceKeyboardCodes {
    static let hid:[UInt16:UInt8]=[0:4,1:22,2:7,3:9,4:11,5:10,6:29,7:27,8:6,9:25,11:5,12:20,13:26,14:8,15:21,16:28,17:23,18:30,19:31,20:32,21:33,22:35,23:34,24:46,25:38,26:36,27:45,28:37,29:39,30:48,31:18,32:24,33:47,34:12,35:19,36:40,37:15,38:13,39:52,40:14,41:51,42:49,43:54,44:56,45:17,46:16,47:55,48:43,49:44,50:53,51:42,53:41,65:99,67:85,69:87,71:83,75:84,76:88,78:86,82:98,83:89,84:90,85:91,86:92,87:93,88:94,89:95,91:96,92:97,96:62,97:63,98:64,99:60,100:65,101:66,103:68,105:104,106:107,107:105,109:67,111:69,113:106,114:73,115:74,116:75,117:76,118:61,119:77,120:59,121:78,122:58,123:80,124:79,125:81,126:82]
}
final class WorkspaceFunctionLibrary:NSWindowController,NSSearchFieldDelegate {
    let search=NSSearchField(),category=NSPopUpButton(),gridDocument=FlippedView(),scroll=NSScrollView();let selected:(SimpleKeyPreset)->Void
    init(owner:NSWindow,selected:@escaping(SimpleKeyPreset)->Void){self.selected=selected;let w=NSWindow(contentRect:NSRect(x:0,y:0,width:880,height:570),styleMask:[.titled,.closable],backing:.buffered,defer:false);super.init(window:w);w.title="选择功能";let root=FlippedView(frame:NSRect(x:0,y:0,width:880,height:570));w.contentView=root
        search.frame=NSRect(x:24,y:20,width:585,height:32);search.placeholderString="搜索功能，例如：截图、刷新、锁屏";search.delegate=self;root.addSubview(search)
        category.frame=NSRect(x:625,y:20,width:230,height:32);category.addItem(withTitle:"全部");var seen=Set<String>();for p in SimpleKeyPreset.all where seen.insert(p.group).inserted{category.addItem(withTitle:p.group)};category.target=self;category.action=#selector(filter);root.addSubview(category)
        scroll.frame=NSRect(x:20,y:70,width:840,height:440);scroll.hasVerticalScroller=true;scroll.documentView=gridDocument;root.addSubview(scroll)
        let close=NSButton(title:"返回",target:self,action:#selector(cancel));close.frame=NSRect(x:745,y:525,width:110,height:30);root.addSubview(close);filter();owner.beginSheet(w);w.makeFirstResponder(search)
    }
    required init?(coder:NSCoder){fatalError()}
    func controlTextDidChange(_ obj:Notification){filter()}
    @objc func filter(){gridDocument.subviews.forEach{$0.removeFromSuperview()};let query=search.stringValue.trimmingCharacters(in:.whitespacesAndNewlines).lowercased(),group=category.titleOfSelectedItem ?? "全部"
        let matches=SimpleKeyPreset.all.enumerated().filter{(_,p) in (group=="全部" || p.group==group) && (query.isEmpty || (p.label+p.group+p.id).lowercased().contains(query))}
        gridDocument.frame=NSRect(x:0,y:0,width:820,height:max(430,CGFloat((matches.count+2)/3)*70))
        for (i,item) in matches.enumerated(){let b=NSButton(title:item.element.label,target:self,action:#selector(choose(_:)));b.tag=item.offset;b.frame=NSRect(x:CGFloat(i%3)*272+4,y:CGFloat(i/3)*70+5,width:260,height:56);gridDocument.addSubview(b)}
        if matches.isEmpty{let text=NSTextField(labelWithString:"没有找到，试试其他关键词。");text.frame=NSRect(x:8,y:15,width:600,height:25);gridDocument.addSubview(text)}
    }
    @objc func choose(_ sender:NSButton){let p=SimpleKeyPreset.all[sender.tag];if let w=window{w.sheetParent?.endSheet(w)};selected(p)}
    @objc func cancel(){if let w=window{w.sheetParent?.endSheet(w)}}
}
#endif
#if CHERRY_V1
final class WorkspaceRowsView:NSView,NSTableViewDataSource,NSTableViewDelegate {
    var rows:[WorkspaceChange]=[]{didSet{table.reloadData();table.noteHeightOfRows(withIndexesChanged:IndexSet(integersIn:0..<rows.count))}}
    let table=NSTableView(),scroll=NSScrollView()
    let compact:Bool
    init(frame:NSRect,headers:[String]=["按键／配置","原设置","新设置"],compact:Bool=false){self.compact=compact;super.init(frame:frame);autoresizingMask=[.width,.height]
        for (i,title) in headers.enumerated(){let column=NSTableColumn(identifier:NSUserInterfaceItemIdentifier("\(i)"));column.title=title;column.width=[140.0,240.0,400.0][i];table.addTableColumn(column)}
        table.delegate=self;table.dataSource=self;table.rowHeight=52;table.usesAlternatingRowBackgroundColors=true;table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        scroll.frame=bounds;scroll.autoresizingMask=[.width,.height];scroll.hasVerticalScroller=true;scroll.hasHorizontalScroller=true;scroll.documentView=table;addSubview(scroll)
    }
    required init?(coder:NSCoder){fatalError()}
    func numberOfRows(in tableView:NSTableView)->Int{rows.count}
    func tableView(_ tableView:NSTableView,heightOfRow row:Int)->CGFloat{if compact{return 30};let item=rows[row],lines=max(item.before.components(separatedBy:"\n").count,item.after.components(separatedBy:"\n").count);return max(52,CGFloat(lines)*17+12)}
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int)->NSView?{let item=rows[row],i=Int(tableColumn?.identifier.rawValue ?? "0") ?? 0,text=[item.key,item.before,item.after][i],label=NSTextField(wrappingLabelWithString:text);label.font = .systemFont(ofSize:12);label.maximumNumberOfLines=compact ? 1:0;label.lineBreakMode=compact ? .byTruncatingTail:.byWordWrapping;label.toolTip=text;return label}
}
final class WorkspaceReviewPanel:NSWindowController {
    let submitted:()->Void,discarded:()->Void
    init(owner:NSWindow,rows:[WorkspaceChange],submitted:@escaping()->Void,discarded:@escaping()->Void){self.submitted=submitted;self.discarded=discarded
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:900,height:540),styleMask:[.titled,.closable],backing:.buffered,defer:false);super.init(window:w);w.title="本次改动预览";let root=FlippedView(frame:NSRect(x:0,y:0,width:900,height:540));w.contentView=root
        let title=NSTextField(labelWithString:"待应用清单 · \(rows.count) 项改动");title.font = .systemFont(ofSize:20,weight:.semibold);title.frame=NSRect(x:24,y:20,width:850,height:30);root.addSubview(title)
        let table=WorkspaceRowsView(frame:NSRect(x:24,y:67,width:852,height:360));table.rows=rows;root.addSubview(table)
        let note=NSTextField(labelWithString:"确认后统一提交。请松开全部按键，完成前保持 USB 连接。");note.frame=NSRect(x:24,y:443,width:850,height:24);note.font = .systemFont(ofSize:12);root.addSubview(note)
        for (text,selector,x,width) in [("撤销全部",#selector(discard),24.0,120.0),("返回编辑",#selector(cancel),590.0,130.0),("确认并应用全部",#selector(apply),730.0,150.0)]{let b=NSButton(title:text,target:self,action:selector);b.frame=NSRect(x:x,y:485,width:width,height:32);root.addSubview(b)}
        owner.beginSheet(w)
    }
    required init?(coder:NSCoder){fatalError()}
    func finish(){if let w=window{w.sheetParent?.endSheet(w)}}
    @objc func cancel(){finish()}
    @objc func discard(){finish();discarded()}
    @objc func apply(){finish();submitted()}
}
final class WorkspaceSavedMappingsPanel:NSWindowController {
    init(owner:NSWindow,rows:[WorkspaceChange]){
        let height=max(230,min(520,CGFloat(rows.count)*32+144))
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:850,height:height),styleMask:[.titled,.closable],backing:.buffered,defer:false)
        super.init(window:w);w.title="已保存的自定义按键"
        let root=FlippedView(frame:NSRect(x:0,y:0,width:850,height:height));w.contentView=root
        let title=NSTextField(labelWithString:"已保存的自定义按键 · \(rows.count) 项");title.font = .systemFont(ofSize:18,weight:.semibold);title.frame=NSRect(x:24,y:20,width:800,height:28);root.addSubview(title)
        if rows.isEmpty{
            let empty=NSTextField(labelWithString:"当前可配置按键均与默认设置一致。");empty.frame=NSRect(x:24,y:76,width:800,height:26);root.addSubview(empty)
        }else{
            let list=WorkspaceRowsView(frame:NSRect(x:24,y:66,width:802,height:height-130),headers:["实体按键","默认功能","已保存的输出内容"],compact:true);list.rows=rows;list.scroll.hasHorizontalScroller=false;root.addSubview(list)
        }
        let close=NSButton(title:"关闭",target:self,action:#selector(finish));close.frame=NSRect(x:716,y:height-44,width:110,height:30);root.addSubview(close);owner.beginSheet(w)
    }
    required init?(coder:NSCoder){fatalError()}
    @objc func finish(){if let w=window{w.sheetParent?.endSheet(w)}}
}
final class WorkspaceVirtualKeys:NSWindowController {
    let keys:[(String,UInt8)],selected:([UInt8])->Void;var modifiers:[NSButton]=[]
    init(owner:NSWindow,keys:[(String,UInt8)],selected:@escaping([UInt8])->Void){self.keys=keys;self.selected=selected;let w=NSWindow(contentRect:NSRect(x:0,y:0,width:880,height:580),styleMask:[.titled,.closable],backing:.buffered,defer:false);super.init(window:w);w.title="点选输出按键";let root=FlippedView(frame:NSRect(x:0,y:0,width:880,height:580));w.contentView=root
        for (i,name) in ["⌘ Command","⌃ Control","⌥ Option","⇧ Shift"].enumerated(){let b=NSButton(checkboxWithTitle:name,target:nil,action:nil);b.frame=NSRect(x:24+CGFloat(i)*210,y:18,width:200,height:30);modifiers.append(b);root.addSubview(b)}
        let scroll=NSScrollView(frame:NSRect(x:20,y:65,width:840,height:445));scroll.hasVerticalScroller=true;let doc=FlippedView(frame:NSRect(x:0,y:0,width:820,height:max(440,CGFloat((keys.count+7)/8)*48)));scroll.documentView=doc;root.addSubview(scroll)
        for (i,key) in keys.enumerated(){let b=NSButton(title:key.0,target:self,action:#selector(choose(_:)));b.tag=i;b.frame=NSRect(x:CGFloat(i%8)*102+3,y:CGFloat(i/8)*48+3,width:96,height:40);doc.addSubview(b)}
        let close=NSButton(title:"返回",target:self,action:#selector(cancel));close.frame=NSRect(x:745,y:532,width:110,height:30);root.addSubview(close);owner.beginSheet(w)
    }
    required init?(coder:NSCoder){fatalError()}
    @objc func choose(_ sender:NSButton){var mask:UInt8=0;for (i,b) in modifiers.enumerated() where b.state == .on{mask |= [UInt8(8),1,4,2][i]};cancel();selected([0x20,mask,keys[sender.tag].1])}
    @objc func cancel(){if let w=window{w.sheetParent?.endSheet(w)}}
}
#endif
