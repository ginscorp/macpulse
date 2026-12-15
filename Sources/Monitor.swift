import AppKit
import SwiftUI

enum MonitorSection:String,CaseIterable,Identifiable {
    case cpu,memory,disks,network,sensors,battery
    var id:String{rawValue}
    var title:String{switch self{case .cpu:return "CPU & GPU";case .memory:return tr("Память","Memory");case .disks:return tr("Диски","Disks");case .network:return tr("Сеть","Network");case .sensors:return tr("Датчики","Sensors");case .battery:return tr("Батарея","Battery")}}
    var icon:String{switch self{case .cpu:return "cpu";case .memory:return "memorychip";case .disks:return "internaldrive";case .network:return "network";case .sensors:return "thermometer.medium";case .battery:return "battery.100percent"}}
    var color:Color{switch self{case .cpu:return .blue;case .memory:return .purple;case .disks:return .orange;case .network:return .cyan;case .sensors:return .red;case .battery:return .green}}
}
func tr(_ ru:String,_ en:String)->String{UserDefaults.standard.string(forKey:"language")=="en" ? en:ru}
enum Format {
    static func number(_ x:Double?,_ digits:Int=1)->String{x.map{$0.formatted(.number.precision(.fractionLength(0...digits)))} ?? "—"}
    static func percent(_ x:Double?)->String{x.map{number($0)+"%"} ?? "—"}
    static func size(_ x:Int64)->String {let gb=abs(x)>=1_000_000_000;return number(Double(x)/(gb ? 1e9:1e6))+" "+(gb ? tr("ГБ","GB"):tr("МБ","MB"))}
    static func memory(_ x:Int64)->String {let gb=abs(x)>=1_073_741_824;return number(Double(x)/(gb ? 1_073_741_824:1_048_576))+" "+(gb ? tr("ГБ","GB"):tr("МБ","MB"))}
    static func rate(_ x:Double?)->String{guard let x,x.isFinite,x>=0 else{return "—"};let mb=x>=1e6;return number(x/(mb ? 1e6:1e3))+" "+(mb ? tr("МБ/с","MB/s"):tr("КБ/с","KB/s"))}
    // Store bytes/s throughout. Only the network display converts to decimal bits.
    static func networkRate(_ bytes:Double?)->String {
        guard let bytes, bytes.isFinite, bytes>=0 else{return "—"}
        if bytes>0 && bytes<125_000 { return number(bytes/125)+" "+tr("Кбит/с","Kbps") }
        return number(bytes/125_000)+" "+tr("Мбит/с","Mbps")
    }
    static func transferred(_ count:UInt64?) -> String {
        guard let count else{return "—"}
        if count >= 1_000_000_000_000 { return number(Double(count)/1e12,2)+" "+tr("ТБ","TB") }
        if count >= 1_000_000 {return size(Int64(count))}
        if count >= 1_000 {return number(Double(count)/1_000)+" "+tr("КБ","KB")}
        return String(count)+" "+tr("Б","B")
    }
    static func duration(_ x:Double)->String{guard x.isFinite,x>=0 else{return "—"};let s=Int(x),d=s/86400,h=s%86400/3600,m=s%3600/60;return (d>0 ? "\(d) "+tr("д ","d "):"")+(h>0 || d>0 ? "\(h) "+tr("ч ","h "):"")+"\(m) "+tr("мин","min")}
    static func pressure(_ x:Int?)->String{switch x{case 1:return tr("Нормальное","Normal");case 2:return tr("Повышенное","Warning");case 4:return tr("Высокое","Critical");default:return "—"}}
}
struct ATASnapshot {
    let date: Date
    let health: ATAHealth?
}

final class Monitor:ObservableObject {
    @Published private(set) var current:LiveSample?
    @Published private(set) var diskVolumeNames:[String:[String]]=[:]
    @Published private(set) var details=Details()
    @Published private(set) var ataSnapshots: [UInt64: ATASnapshot] = [:]
    @Published private(set) var ataRequest: UInt64?
    @Published private(set) var batterySession:BatterySession?
    // Published together with current. Never let a manual detail selection
    // change the summary or destroy the history of the main connection.
    private(set) var history:[LivePoint]=[]
    private var adapterHistory:[LivePoint]=[]
    @Published private(set) var network:[NetworkProcess]=[]
    @Published private(set) var networkStatus=""
    @Published private(set) var publicAddress:PublicAddress?
    @Published private(set) var publicAddressStatus=""
    @Published private(set) var publicAddressLoading=false
    @Published var fullSensors=false
    @Published var section:MonitorSection?
    @Published private(set) var measurement=LinkMeasurement()
    func measureLink() {
        guard !paused,!suspended,let link=current?.network(),link.volume != nil else{return}
        measurement.begin(on:link)
    }
    func resetMeasurement(){measurement=LinkMeasurement()}
    @Published var paused=false {didSet{if paused{measurement.interrupt();segment+=1};configure()}}
    @Published var interface="auto" {didSet{if interface != oldValue{adapterHistory=[]}}}
    private(set) var visible=false,suspended=false
    private let queue=DispatchQueue(label:"local.macpulse.collector",qos:.utility)
    private let publicReader=PublicAddressReader()
    private let fast=LiveMetricReader(),slow=DetailReader(),networkReader=NetworkProcesses()
    private var visibleList:MonitorSection?
    var networkReaderActive:Bool {networkReader.active}
    private let diskVolumeReader=DiskVolumeReader()
    private let ataQueue = DispatchQueue(label: "local.macpulse.ata-smart", qos: .utility)
    private let batteryObserver=BatterySessionObserver()
    private var timer:DispatchSourceTimer?,inFlight=false,sequence=0,pointID=0,segment=0
    // Diagnostic counters describe work only, never measured user data.
    private(set) var fastReads=0,detailReads=0
    init(){networkReader.onUpdate={[weak self] in self?.network=$0};networkReader.onState={[weak self] in self?.networkStatus=$0};publicReader.onUpdate={[weak self] in self?.publicAddress=$0;self?.publicAddressStatus=$1;self?.publicAddressLoading=$2}}
    #if MACPULSE_PREVIEW
    // Only compiled into the isolated, synthetic-data renderer, never the app.
    func preview(sample:LiveSample,details:Details,history:[LivePoint],network:[NetworkProcess],address:PublicAddress?) {
        var sample = sample
        let configuration = sample.primary.map { ["State:/Network/Global/IPv4": ["PrimaryInterface": $0]] } ?? [:]
        sample.internetInterface = sample.internetInterface ?? InternetInterface.resolve(configuration, interfaces: sample.interfaces).uplink
        self.current=sample;self.details=details;self.history=history;self.network=network;self.publicAddress=address
        diskVolumeNames=["disk0":["Macintosh HD"],"disk4":[tr("Внешний диск","External drive")]]
        let now=BatteryClockSample.now()
        if now.uptime>3_000_000_000_000 {
            batterySession=BatterySession(start:BatteryClockSample(continuous:now.continuous-2_880_000_000_000,
                                                                 uptime:now.uptime-2_040_000_000_000),partial:false)
        }
    }
    #endif
    var selectedNetwork:LiveInterface? { current?.network(interface) }
    var selectedNetworkHistory:[LivePoint] { interface == "auto" ? history:adapterHistory }
    func record(_ sample: LiveSample) {
        if let old=current, sample.uptime-old.uptime>30 || sample.date < old.date {segment+=1}
        if interface != "auto" {
            if sample.network(interface) == nil {
                interface="auto"
            } else if current?.network(interface)?.index != sample.network(interface)?.index {
                adapterHistory=[]
            }
        }
        let network=sample.network()
        if measurement.active {measurement.observe(network,at:sample.uptime)}
        if let old=current?.network(),let network,old.name != network.name || old.index != network.index {
            // Keep the main connection's earlier samples and break the line at a handover.
            segment+=1
        }
        pointID+=1
        let io=sample.diskTotals
        func point(_ link:LiveInterface?) -> LivePoint {
            LivePoint(id:pointID,segment:segment,date:sample.date,cpu:sample.cpu?.total,memory:sample.memory?.percent,
                      download:link?.download,upload:link?.upload,read:io.read,write:io.write,
                      cpuUser:sample.cpu?.user,cpuSystem:sample.cpu?.system)
        }
        let main=point(network)
        HistoryWindow.append(main,to:&history)
        if interface != "auto" {
            let manual=point(sample.network(interface))
            HistoryWindow.append(manual,to:&adapterHistory)
        }
        current=sample
    }
    func start(){
        batteryObserver.onChange = { [weak self] session in
            guard let self else { return }
            self.batterySession = session
            self.queue.async { self.slow.refreshBatteryOnNextSample() }
        }
        batteryObserver.start()
        configure()
    }
    func batteryWillSleep(){batteryObserver.willSleep()}
    func batteryDidWake(){batteryObserver.didWake()}
    func setVisible(_ value:Bool,section:MonitorSection?=nil){visible=value;self.section=section;fullSensors=false;if !value || section != .cpu {queue.async{self.slow.stopFrequency()}};configure()}
    func select(_ value:MonitorSection){fullSensors=false;section=value;if value != .cpu {queue.async{self.slow.stopFrequency()}};configure()}
    func setFullSensors(_ value:Bool){fullSensors=value;if value{configure()}}
    func refreshPublicAddress(){publicReader.refresh()}
    func refreshATA(for disk: LiveDisk) {
        guard visible, section == .disks, !paused, !suspended, ataRequest == nil,
              let id = disk.registryID, current?.disks.contains(where: { $0.registryID == id }) == true else { return }
        ataRequest = id
        ataQueue.async { [weak self] in
            let health = ATAHealthReader.read(driverID: id, model: disk.model)
            let snapshot = ATASnapshot(date: Date(), health: health)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.ataRequest = nil
                if self.current?.disks.contains(where: { $0.registryID == id }) == true {
                    self.ataSnapshots[id] = snapshot
                }
            }
        }
    }
    func preferencesChanged(){configure()}
    func setListVisible(_ value:Bool, in panel:MonitorSection) {
        guard visible,section == panel,(visibleList == panel) != value else{return}
        visibleList=value ? panel:nil
        if panel == .network {configureNetworkList()}
        else if value {configure()}
    }
    private func configureNetworkList() {
        if !visible || visibleList != section {visibleList=nil}
        if visibleList == .network && !paused && !suspended {networkReader.start()}
        else {networkReader.stop()}
    }
    func volumesChanged(){
        diskVolumeReader.invalidate()
        if !diskVolumeNames.isEmpty {diskVolumeNames=[:]}
        queue.async {self.slow.volumesChanged()}
    }
    func suspend(_ value:Bool){suspended=value;if value{measurement.interrupt()};segment+=1;configure()}
    func stop(){batteryObserver.stop();batterySession=nil;timer?.cancel();timer=nil;networkReader.stop();publicReader.setActive(false);sequence+=1}
    private func configure(){
        sequence+=1;timer?.cancel();timer=nil
        if (!visible || section != .network) && interface != "auto" {interface="auto"}
        publicReader.setActive(visible && !paused && !suspended,enabled:UserDefaults.standard.object(forKey:"publicIP") as? Bool ?? true)
        configureNetworkList()
        guard !paused && !suspended else{queue.async{self.fast.reset();self.slow.invalidate()};return}
        let source=DispatchSource.makeTimerSource(queue:.main)
        // Opening a panel immediately after a tick must not turn a few
        // milliseconds of buffered I/O into a peak on the next chart.
        let elapsed=ProcessInfo.processInfo.systemUptime-(current?.uptime ?? 0)
        let delay=max(0,min(0.5,0.5-elapsed))
        source.schedule(deadline:.now()+delay,repeating:visible ? 2:5,leeway:.milliseconds(visible ? 100:750))
        source.setEventHandler{[weak self] in self?.tick()};source.resume();timer=source
    }
    private func tick(){
        guard !inFlight,!paused,!suspended else{return};inFlight=true
        let token=sequence,isVisible=visible,selected=section,fullSensors=self.fullSensors
        let processDetails=isVisible && visibleList == selected && [.cpu,.memory,.disks,.battery].contains(selected)
        let hidden=isVisible ? MenuLayout.hidden(UserDefaults.standard.string(forKey:"menuHidden") ?? "") : []
        let wantPublicIP=isVisible && (selected == .network || !hidden.contains("network")) && (UserDefaults.standard.object(forKey:"publicIP") as? Bool ?? true)
        queue.async { [weak self] in
            guard let self else{return}
            let sample=self.fast.sample(details:processDetails,energy:selected == .battery,includeGPU:isVisible && selected == .cpu)
            let detail=isVisible ? self.slow.sample(section:selected,fullSensors:fullSensors,hidden:hidden,publicIP:wantPublicIP):nil
            DispatchQueue.main.async{[weak self] in
                guard let self else{return};self.inFlight=false
                guard token==self.sequence,!self.paused,!self.suspended else{return}
                self.fastReads+=1;if processDetails{self.detailReads+=1}
                if !self.ataSnapshots.isEmpty {
                    let connected = Set(sample.disks.compactMap(\.registryID))
                    let retained = self.ataSnapshots.filter { connected.contains($0.key) }
                    if retained.count != self.ataSnapshots.count { self.ataSnapshots = retained }
                }
                self.record(sample)
                if let detail {
                    self.details=detail
                }
                if let detail, wantPublicIP {
                    let route=(sample.primary ?? "")+"|"+detail.route
                    self.publicReader.consider(route:route)
                }
                if self.visible && self.section == .disks {
                    self.diskVolumeReader.request(disks:sample.disks){[weak self] names in
                        if self?.diskVolumeNames != names {self?.diskVolumeNames=names}
                    }
                }
            }
        }
    }
}
