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
    static func duration(_ x:Double)->String{guard x.isFinite,x>=0 else{return "—"};let s=Int(x),d=s/86400,h=s%86400/3600,m=s%3600/60;return (d>0 ? "\(d) "+tr("д ","d "):"")+(h>0 || d>0 ? "\(h) "+tr("ч ","h "):"")+"\(m) "+tr("мин","min")}
    static func pressure(_ x:Int?)->String{switch x{case 1:return tr("Нормальное","Normal");case 2:return tr("Повышенное","Warning");case 4:return tr("Высокое","Critical");default:return "—"}}
}
final class Monitor:ObservableObject {
    @Published private(set) var current:LiveSample?
    @Published private(set) var diskVolumeNames:[String:[String]]=[:]
    @Published private(set) var details=Details()
    @Published private(set) var batterySession:BatterySession?
    @Published private(set) var history:[LivePoint]=[]
    @Published private(set) var network:[NetworkProcess]=[]
    @Published private(set) var networkStatus=""
    @Published private(set) var publicAddress:PublicAddress?
    @Published private(set) var publicAddressStatus=""
    @Published private(set) var publicAddressLoading=false
    @Published var fullSensors=false
    @Published var section:MonitorSection?
    @Published var paused=false {didSet{configure()}}
    @Published var interface="auto" {didSet{if interface != oldValue{clearNetworkHistory()}}}
    private(set) var visible=false,suspended=false
    private let queue=DispatchQueue(label:"local.macpulse.collector",qos:.utility)
    private let publicReader=PublicAddressReader()
    private let fast=LiveMetricReader(),slow=DetailReader(),networkReader=NetworkProcesses()
    private let diskVolumeReader=DiskVolumeReader()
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
    }
    #endif
    var selectedNetwork:LiveInterface? {
        guard let c=current else{return nil}
        let name = interface == "auto" ? c.internetInterface : interface
        return c.interfaces.first { $0.name == name }
    }
    private func clearNetworkHistory() {
        // Keep CPU, memory and disk history when the network adapter changes.
        history=history.map{p in LivePoint(id:p.id,segment:p.segment,date:p.date,cpu:p.cpu,memory:p.memory,download:nil,upload:nil,read:p.read,write:p.write,cpuUser:p.cpuUser,cpuSystem:p.cpuSystem)}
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
    func setFullSensors(_ value:Bool){fullSensors=value;if value{tick()}}
    func refreshPublicAddress(){publicReader.refresh()}
    func preferencesChanged(){configure()}
    func suspend(_ value:Bool){suspended=value;segment+=1;configure()}
    func stop(){batteryObserver.stop();batterySession=nil;timer?.cancel();timer=nil;networkReader.stop();publicReader.setActive(false);sequence+=1}
    private func configure(){
        sequence+=1;timer?.cancel();timer=nil
        publicReader.setActive(visible && !paused && !suspended,enabled:UserDefaults.standard.object(forKey:"publicIP") as? Bool ?? true)
        if visible && section == .network && !paused && !suspended{networkReader.start()}else{networkReader.stop()}
        guard !paused && !suspended else{queue.async{self.fast.reset();self.slow.invalidate()};return}
        let source=DispatchSource.makeTimerSource(queue:.main)
        source.schedule(deadline:.now(),repeating:visible ? 2:5,leeway:.milliseconds(visible ? 100:750))
        source.setEventHandler{[weak self] in self?.tick()};source.resume();timer=source
    }
    private func tick(){
        guard !inFlight,!paused,!suspended else{return};inFlight=true
        let token=sequence,isVisible=visible,selected=section,fullSensors=self.fullSensors
        let processDetails=isVisible && [.cpu,.memory,.disks,.battery].contains(selected)
        queue.async { [weak self] in
            guard let self else{return}
            let sample=self.fast.sample(details:processDetails,energy:selected == .battery)
            let detail=isVisible ? self.slow.sample(section:selected,fullSensors:fullSensors):nil
            DispatchQueue.main.async{[weak self] in
                guard let self else{return};self.inFlight=false
                guard token==self.sequence,!self.paused,!self.suspended else{return}
                self.fastReads+=1;if processDetails{self.detailReads+=1}
                if let old=self.current,sample.uptime-old.uptime>30{self.segment+=1}
                if self.interface == "auto", let old = self.current, old.internetInterface != sample.internetInterface {
                    self.clearNetworkHistory()
                }
                self.current=sample;if let detail{
                    self.details=detail
                    let route=(sample.primary ?? "")+"|"+detail.route+"|"+detail.addresses.keys.sorted().map{key in key+"="+(detail.addresses[key] ?? []).sorted().joined(separator:",")}.joined(separator:";")
                    self.publicReader.consider(route:route)
                }
                if self.visible && self.section == .disks {self.diskVolumeReader.request(disks:sample.disks){[weak self] names in self?.diskVolumeNames=names}}
                let network=self.selectedNetwork
                self.pointID+=1
                let r=sample.disks.compactMap(\.read),w=sample.disks.compactMap(\.write)
                self.history.append(LivePoint(id:self.pointID,segment:self.segment,date:sample.date,cpu:sample.cpu?.total,memory:sample.memory?.percent,download:network?.download,upload:network?.upload,read:r.isEmpty ? nil:r.reduce(0,+),write:w.isEmpty ? nil:w.reduce(0,+),cpuUser:sample.cpu?.user,cpuSystem:sample.cpu?.system))
                self.history=HistoryWindow.trim(self.history,at:sample.date)
            }
        }
    }
}
