import Foundation
import IOKit
import IOKit.ps
import SystemConfiguration
import CoreWLAN

struct BatteryState:Sendable {
    var percent:Double?,health:Double?,full:Double?,design:Double?,cycles:Double?,temperature:Double?,watts:Double?,minutes:Double?
    var charging=false,external=false,fullCharge=false
    var condition:String="—"
}
struct VolumeState:Identifiable,Sendable {
    let id:String,name:String,total:Int64,free:Int64,internalDisk:Bool
}
struct WiFiSnapshot:Sendable {
    let interface:String,ssid:String?,bssid:String?,channel:Int?,band:String?,widthMHz:Int?,rssi:Int?,noise:Int?,transmitMbps:Double?
}
struct CPUFrequency:Sendable {let efficiencyMHz:Double?,performanceMHz:Double?,gpuMHz:Double?}
struct Details:Sendable {
    var battery:BatteryState?,sensors:[Sensor]=[],volumes:[VolumeState]=[],smart:[HardwareField]=[]
    var addresses:[String:[String]]=[:]
    var route=""
    var wifi:WiFiSnapshot?
    var cpuFrequency:CPUFrequency?
}
final class DetailReader {
    private let sensors=SensorReader()
    private var result=Details()
    private var lastFull=false
    private var batteryTime = -Double.infinity,sensorTime = -Double.infinity,diskTime = -Double.infinity,ipTime = -Double.infinity,wifiTime = -Double.infinity
    private var frequencyProbe:UnsafeMutableRawPointer?,frequencyAttempted=false,frequencyTime = -Double.infinity
    deinit{stopFrequency()}
    func sample(section:MonitorSection?,fullSensors:Bool=false,hidden:Set<String> = [],publicIP:Bool=true)->Details {
        let now=ProcessInfo.processInfo.systemUptime
        let showSensors = section == .sensors || !hidden.contains("sensors")
        if (section == .battery || !hidden.contains("battery") || showSensors) && now-batteryTime>=30 {
            batteryTime=now;result.battery=readBattery()
        }
        let full = section == .sensors && fullSensors
        if showSensors && (now-sensorTime>=5 || (full && !lastFull)) {
            sensorTime=now;lastFull=full;result.sensors=sensors.sample(full:full)
            if let values=MPCopyTemperatures()?.takeRetainedValue() as? [String:NSNumber] {
                result.sensors += values.sorted{$0.key<$1.key}.map{Sensor(id:"HID:"+$0.key,name:SensorReader.hidName($0.key),unit:"°C",value:$0.value.doubleValue)}
            }
        }
        if (section == .disks || section == .sensors) && now-diskTime>=60 {diskTime=now;result.volumes=readVolumes();result.smart=NVMeHealthReader.fields()}
        if section == .network && now-wifiTime>=15 {wifiTime=now;result.wifi=readWiFi()}
        if section == .cpu && now-frequencyTime>=5 {
            frequencyTime=now
            if !frequencyAttempted {frequencyProbe=MPFrequencyCreate();frequencyAttempted=true}
            if let probe=frequencyProbe {
                var values=MPFrequencyResult(efficiencyMHz:-1,performanceMHz:-1,gpuMHz:-1)
                let available=MPFrequencySample(probe,&values) != 0
                result.cpuFrequency=available ? CPUFrequency(efficiencyMHz:values.efficiencyMHz>=0 ? values.efficiencyMHz:nil,performanceMHz:values.performanceMHz>=0 ? values.performanceMHz:nil,gpuMHz:values.gpuMHz>=0 ? values.gpuMHz:nil):nil
            }
        }
        if (section == .network || publicIP) && now-ipTime>=10 {
            ipTime=now;result.addresses=readAddresses()
            result.route=["IPv4","IPv6"].map { family in
                let d=SCDynamicStoreCopyValue(nil,("State:/Network/Global/"+family) as CFString) as? [String:Any] ?? [:]
                return ["PrimaryInterface","Router","PrimaryService"].map{d[$0] as? String ?? ""}.joined(separator:":")
            }.joined(separator:"|") + "|" + result.addresses.keys.sorted().map{
                $0+"="+(result.addresses[$0] ?? []).sorted().joined(separator:",")
            }.joined(separator:";")
        }
        return result
    }
    func stopFrequency(){if let p=frequencyProbe{MPFrequencyDestroy(p)};frequencyProbe=nil;frequencyAttempted=false;frequencyTime = -.infinity;result.cpuFrequency=nil}
    func refreshBatteryOnNextSample(){batteryTime = -.infinity}
    func volumesChanged(){diskTime = -.infinity}
    func invalidate(){refreshBatteryOnNextSample();sensorTime = -.infinity;diskTime = -.infinity;ipTime = -.infinity;wifiTime = -.infinity;stopFrequency();MPResetTemperatures();sensors.reset()}
    private func readWiFi()->WiFiSnapshot? {
        guard let card=CWWiFiClient.shared().interface(),let name=card.interfaceName,card.powerOn() else{return nil}
        let ch=card.wlanChannel(),r=card.rssiValue(),n=card.noiseMeasurement(),rate=card.transmitRate()
        let bands=[1:"2,4 GHz",2:"5 GHz",3:"6 GHz"],widths=[1:20,2:40,3:80,4:160]
        return WiFiSnapshot(interface:name,ssid:card.ssid(),bssid:card.bssid(),channel:ch.map{Int($0.channelNumber)},band:ch.flatMap{bands[$0.channelBand.rawValue]},widthMHz:ch.flatMap{widths[$0.channelWidth.rawValue]},rssi:(-120 ... -1).contains(r) ? r:nil,noise:(-150 ... -1).contains(n) ? n:nil,transmitMbps:rate.isFinite && rate>0 ? rate:nil)
    }
    private func readBattery()->BatteryState? {
        let device=IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AppleSmartBattery"))
        guard device != 0 else{return nil};defer{IOObjectRelease(device)}
        func property(_ key:String)->Any? {IORegistryEntryCreateCFProperty(device,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue()}
        let nested=property("BatteryData") as? [String:Any] ?? [:]
        func num(_ keys:[String],_ range:ClosedRange<Double>)->Double? {
            for k in keys {for raw in [property(k),nested[k]]{if let n=raw as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID(){let v=n.doubleValue;if v.isFinite,range.contains(v){return v}}}};return nil
        }
        var value=BatteryState()
        value.full=num(["AppleRawMaxCapacity","FullChargeCapacity","NominalChargeCapacity","MaxCapacity"],500...100000)
        value.design=num(["DesignCapacity"],500...100000)
        value.cycles=num(["CycleCount"],0...100000)
        value.temperature=num(["Temperature"],-4000...10000).map{$0/100}
        if value.temperature==nil {
            let pack=IOServiceGetMatchingService(kIOMainPortDefault,IOServiceNameMatching("AppleSmartBatteryPack"))
            if pack != 0 {defer{IOObjectRelease(pack)};if let data=IORegistryEntryCreateCFProperty(pack,"BatteryData" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? [String:Any],let n=data["Temperature"] as? NSNumber,(-4000...10000).contains(n.doubleValue){value.temperature=n.doubleValue/100}}
        }
        if let full=value.full,let design=value.design{value.health=full/design*100}
        value.percent=num(["CurrentCapacity"],0...100)
        value.charging=property("IsCharging") as? Bool ?? false
        value.external=property("ExternalConnected") as? Bool ?? false
        value.fullCharge=property("FullyCharged") as? Bool ?? false
        if let voltage=num(["Voltage"],1000...30000),let n=(property("InstantAmperage") ?? property("Amperage")) as? NSNumber,(-50000...50000).contains(n.int64Value){value.watts=Double(n.int64Value)*voltage/1e6}
        value.minutes=num(value.charging ? ["AvgTimeToFull"]:["AvgTimeToEmpty","TimeRemaining"],0...10080)
        if let blob=IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),let sources=IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for source in sources {
                guard let d=IOPSGetPowerSourceDescription(blob,source)?.takeUnretainedValue() as? [String:Any],d["Type"] as? String=="InternalBattery" else{continue}
                if let c=d["Current Capacity"] as? NSNumber,let m=d["Max Capacity"] as? NSNumber,m.doubleValue>0{value.percent=c.doubleValue/m.doubleValue*100}
                let key=value.charging ? "Time to Full Charge":"Time to Empty"
                if let minutes=d[key] as? NSNumber,minutes.doubleValue>0,minutes.doubleValue<10080{value.minutes=minutes.doubleValue}
                if let condition=d["BatteryHealth"] as? String{value.condition=condition}
            }
        }
        if value.fullCharge || (value.external && !value.charging){value.minutes=nil}
        return value
    }
    private func readVolumes()->[VolumeState] {
        let keys:Set<URLResourceKey>=[.volumeNameKey,.volumeTotalCapacityKey,.volumeAvailableCapacityKey,.volumeIsLocalKey,.volumeIsInternalKey,.volumeIsBrowsableKey]
        let urls=FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys:Array(keys),options:.skipHiddenVolumes) ?? []
        return urls.prefix(32).compactMap{url in
            guard let v=try? url.resourceValues(forKeys:keys),v.volumeIsLocal==true,v.volumeIsBrowsable != false,let total=v.volumeTotalCapacity,let free=v.volumeAvailableCapacity,total>0 else{return nil}
            return VolumeState(id:url.path,name:v.volumeName ?? url.lastPathComponent,total:Int64(total),free:Int64(free),internalDisk:v.volumeIsInternal==true)
        }
    }
    private func readAddresses()->[String:[String]] {
        var first:UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first)==0,let head=first else{return [:]};defer{freeifaddrs(head)}
        var result:[String:[String]]=[:],node:UnsafeMutablePointer<ifaddrs>?=head,count=0
        while let p=node,count<1024 {
            node=p.pointee.ifa_next;count+=1
            guard let addr=p.pointee.ifa_addr,[AF_INET,AF_INET6].contains(Int32(addr.pointee.sa_family)),p.pointee.ifa_flags & UInt32(IFF_LOOPBACK)==0,p.pointee.ifa_flags & UInt32(IFF_UP) != 0 else{continue}
            var host=[CChar](repeating:0,count:Int(NI_MAXHOST))
            if getnameinfo(addr,socklen_t(addr.pointee.sa_len),&host,socklen_t(host.count),nil,0,NI_NUMERICHOST)==0 {
                let name=String(cString:p.pointee.ifa_name),ip=String(cString:host)
                if result[name,default:[]].count<16{result[name,default:[]].append(ip)}
            }
        }
        return result
    }
}
