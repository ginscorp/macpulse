import AppKit
import SwiftUI
import ServiceManagement

final class Popup:NSPanel {
    override var canBecomeKey:Bool{true}
    override var canBecomeMain:Bool{true}
    init(title:String,size:NSSize){
        super.init(contentRect:NSRect(origin:.zero,size:size),styleMask:[.borderless],backing:.buffered,defer:false)
        self.title=title;level = .popUpMenu;isOpaque=false;backgroundColor = .clear;hasShadow=true;hidesOnDeactivate=false
        isReleasedWhenClosed=false;collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary];isMovableByWindowBackground=false
    }
    func show<V:View>(_ view:V,frame:NSRect){
        let host=NSHostingView(rootView:view);host.wantsLayer=true;host.layer?.cornerRadius=19;host.layer?.masksToBounds=true
        contentView=host;setFrame(frame,display:true);orderFrontRegardless()
    }
    func discard(){orderOut(nil);contentView=nil}
}
final class AppDelegate:NSObject,NSApplicationDelegate {
    let monitor=Monitor()
    private var item:NSStatusItem!
    private let main=Popup(title:"MacPulse",size:NSSize(width:320,height:620))
    private let detail=Popup(title:"MacPulse Details",size:NSSize(width:420,height:660))
    private var localEvent:Any?,globalEvent:Any?,observers:[NSObjectProtocol]=[]
    private var active:MonitorSection?,hoverWork:DispatchWorkItem?
    func applicationDidFinishLaunching(_ notification:Notification){
        NSApp.setActivationPolicy(.accessory)
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image=NSImage(systemSymbolName:"waveform.path.ecg",accessibilityDescription:"MacPulse")
        item.button?.image?.isTemplate=true;item.button?.toolTip="MacPulse";item.button?.target=self;item.button?.action=#selector(toggle)
        applyAppearance();monitor.start()
        let center=NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main){[weak self]_ in
            self?.monitor.batteryWillSleep()
            self?.hide()
            self?.monitor.suspend(true)
        })
        observers.append(center.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main){[weak self]_ in
            self?.monitor.batteryDidWake()
            self?.monitor.suspend(false)
        })
        observers.append(center.addObserver(forName:NSWorkspace.sessionDidResignActiveNotification,object:nil,queue:.main){[weak self]_ in self?.hide();self?.monitor.suspend(true)})
        observers.append(center.addObserver(forName:NSWorkspace.sessionDidBecomeActiveNotification,object:nil,queue:.main){[weak self]_ in self?.monitor.suspend(false)})
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(locked),name:NSNotification.Name("com.apple.screenIsLocked"),object:nil)
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(unlocked),name:NSNotification.Name("com.apple.screenIsUnlocked"),object:nil)
        // Startup, including at login, stays in the menu bar without taking focus.
        // Clicking the status item or reopening the running app opens the panel.
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool)->Bool{show();return false}
    func applicationWillTerminate(_ notification:Notification){hide();monitor.stop();for o in observers{NSWorkspace.shared.notificationCenter.removeObserver(o)};DistributedNotificationCenter.default().removeObserver(self)}
    @objc private func locked(){hide();monitor.suspend(true)}
    @objc private func unlocked(){monitor.suspend(false)}
    @objc private func toggle(){main.isVisible ? hide():show()}
    private func frame(width:CGFloat,height:CGFloat,beside:Bool=false)->NSRect {
        let screen=item.button?.window?.screen ?? NSScreen.main!
        let allowed=screen.visibleFrame
        let anchor=item.button.flatMap{b in b.window?.convertToScreen(b.convert(b.bounds,to:nil))} ?? NSRect(x:allowed.maxX-30,y:allowed.maxY,width:22,height:22)
        let x:CGFloat
        if beside {x=main.frame.minX-width-8>=allowed.minX ? main.frame.minX-width-8:main.frame.maxX+8}
        else{x=anchor.midX-width/2}
        let boundedHeight=min(height,allowed.height-16)
        return NSRect(x:min(max(allowed.minX+8,x),allowed.maxX-width-8),y:max(allowed.minY+8,anchor.minY-boundedHeight-8),width:width,height:boundedHeight)
    }
    private func show(){
        guard !main.isVisible else{return};monitor.setVisible(true);active=nil
        main.show(SummaryView(monitor:monitor,choose:{[weak self] in self?.choose($0)},settings:{[weak self] in self?.settings()},close:{[weak self] in self?.hide()},contentHeight:{[weak self] height in
            DispatchQueue.main.async {self?.resizeSummary(height)}
        }),frame:frame(width:320,height:620))
        NSApp.activate(ignoringOtherApps:true);main.makeKey();installDismissal()
    }
    private func resizeSummary(_ height:CGFloat){
        guard main.isVisible,height.isFinite else{return}
        let target=frame(width:320,height:max(100,height))
        guard abs(target.height-main.frame.height)>0.5 || abs(target.origin.y-main.frame.origin.y)>0.5 else{return}
        main.setFrame(target,display:true)
    }
    private func choose(_ section:MonitorSection){
        guard active != section else{return};hoverWork?.cancel()
        let work=DispatchWorkItem{[weak self] in
            guard let self,self.main.isVisible else{return};self.active=section;self.monitor.select(section)
            self.detail.show(DetailView(monitor:self.monitor,section:section,close:{[weak self] in self?.closeDetail()}).id(section),frame:self.frame(width:420,height:660,beside:true))
            NSApp.activate(ignoringOtherApps:true);self.detail.makeKey()
        };hoverWork=work;DispatchQueue.main.asyncAfter(deadline:.now()+0.15,execute:work)
    }
    private func settings(){
        hoverWork?.cancel();active=nil;monitor.setVisible(true)
        detail.show(SettingsView(changed:{[weak self] in self?.applyAppearance();self?.monitor.preferencesChanged()},close:{[weak self] in self?.closeDetail()}),frame:frame(width:420,height:580,beside:true));NSApp.activate(ignoringOtherApps:true);detail.makeKey()
    }
    private func applyAppearance(){
        let theme=UserDefaults.standard.string(forKey:"theme") ?? "system"
        NSApp.appearance=theme=="system" ? nil:NSAppearance(named:theme=="dark" ? .darkAqua:.aqua)
    }
    private func closeDetail(){hoverWork?.cancel();active=nil;detail.discard();monitor.setVisible(true);main.makeKey()}
    private func hide(){
        hoverWork?.cancel();active=nil;main.discard();detail.discard();monitor.setVisible(false)
        if let localEvent{NSEvent.removeMonitor(localEvent)};if let globalEvent{NSEvent.removeMonitor(globalEvent)};localEvent=nil;globalEvent=nil
    }
    private func installDismissal(){
        guard localEvent==nil else{return}
        localEvent=NSEvent.addLocalMonitorForEvents(matching:[.keyDown]){[weak self] event in
            guard let self else{return event}
            if event.type == .keyDown,event.keyCode==53{self.hide();return nil}
            if event.type == .keyDown,event.modifierFlags.contains(.command),event.charactersIgnoringModifiers=="q"{NSApp.terminate(nil);return nil}
            if event.modifierFlags.contains(.command),let key=event.charactersIgnoringModifiers {
                let commands:[String:Selector]=["c":#selector(NSText.copy(_:)),"v":#selector(NSText.paste(_:)),"x":#selector(NSText.cut(_:)),"a":#selector(NSText.selectAll(_:))]
                if let command=commands[key],NSApp.sendAction(command,to:nil,from:nil){return nil}
            }
            return event
        }
        globalEvent=NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]){[weak self]_ in
            guard let self else{return};let point=NSEvent.mouseLocation
            if !self.main.frame.contains(point) && !(self.detail.isVisible && self.detail.frame.contains(point)){self.hide()}
        }

    }
}
@main struct MacPulse {
    static func main(){
        if CommandLine.arguments.contains("--login-status") {print(SystemLoginItem().state.rawValue);return}
        if CommandLine.arguments.contains("--enable-login") {
            let controller=LoginItemController();controller.setEnabled(true)
            print("status="+controller.state.rawValue)
            if let error=controller.errorMessage {fputs("Login item: \(error)\n",stderr);exit(1)}
            if controller.state != .enabled {exit(2)}
            return
        }
        let app=NSApplication.shared,delegate=AppDelegate();app.delegate=delegate
        withExtendedLifetime(delegate){app.run()}
    }
}
