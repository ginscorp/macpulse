import Foundation
import IOKit

struct Sensor:Identifiable,Sendable {
    let id:String,name:String,unit:String,value:Double
}
// Only commands 5 (read), 8 (enumerate), 9 (metadata) are possible here.
// No fan writes, privileged helper or automatic retries after permission failure.
final class SensorReader {
    private var connection:io_connect_t=0
    private var info:[String:MPSMCInfo]=[:]
    private var keys:[String]=[]
    private var discovered=false
    private let m1:Bool = {
        var n=0;sysctlbyname("machdep.cpu.brand_string",nil,&n,nil,0)
        var b=[CChar](repeating:0,count:max(1,n));sysctlbyname("machdep.cpu.brand_string",&b,&n,nil,0)
        return String(cString:b).hasPrefix("Apple M1")
    }()
    deinit {if connection != 0{IOServiceClose(connection)}}
    func reset(){if connection != 0{IOServiceClose(connection)};connection=0;info=[:];keys=[];discovered=false}
    private func call(_ input:inout MPSMCData)->MPSMCData? {
        guard connection != 0,[5,8,9].contains(input.command) else{return nil}
        var output=MPSMCData(),length=MemoryLayout<MPSMCData>.size
        guard IOConnectCallStructMethod(connection,2,&input,MemoryLayout<MPSMCData>.size,&output,&length)==KERN_SUCCESS,length==MemoryLayout<MPSMCData>.size,output.result==0 else{return nil}
        return output
    }
    private func read(_ key:String)->Double? {
        guard key.utf8.count==4 else{return nil}
        var input=MPSMCData();input.key=key.utf8.reduce(0){$0<<8|UInt32($1)}
        if info[key]==nil {input.command=9;guard let out=call(&input),out.info.size>0,out.info.size<=32 else{return nil};info[key]=out.info}
        guard let metadata=info[key] else{return nil}
        input.info.size=metadata.size;input.command=5
        guard var out=call(&input) else{return nil}
        let bytes=withUnsafeBytes(of:&out.bytes){Array($0.prefix(Int(metadata.size)))}
        let type=String(bytes:[24,16,8,0].map{UInt8((metadata.type>>$0)&255)},encoding:.ascii) ?? ""
        return Self.decode(bytes,type:type)
    }
    static func decode(_ b:[UInt8],type:String)->Double? {
        var value:Double?
        switch type {
        case "flt ":if b.count==4{let bits=(0..<4).reduce(UInt32(0)){$0 | UInt32(b[$1])<<($1*8)};value=Double(Float(bitPattern:bits))}
        case "ui8 ":if b.count==1{value=Double(b[0])}
        case "ui16":if b.count==2{value=Double(UInt16(b[0])<<8|UInt16(b[1]))}
        case "ui32":if b.count==4{value=Double(b.reduce(UInt32(0)){$0<<8|UInt32($1)})}
        default:
            if b.count==2,type.count==4,let fractional=Int(String(type.last!),radix:16) {
                let raw=UInt16(b[0])<<8|UInt16(b[1])
                if type.hasPrefix("sp"){value=Double(Int16(bitPattern:raw))/pow(2,Double(fractional))}
                if type.hasPrefix("fp"){value=Double(raw)/pow(2,Double(fractional))}
            }
        }
        return value.flatMap{$0.isFinite ? $0:nil}
    }
    private func connect(){
        guard connection == 0 else{return}
        let device=IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AppleSMC"))
        guard device != 0 else{return};defer{IOObjectRelease(device)}
        _=IOServiceOpen(device,mach_task_self_,0,&connection)
    }
    private func discover(){
        guard !discovered else{return};discovered=true;connect()
        guard let total=read("#KEY"),total>0,total<=8192 else{return}
        for index in 0..<Int(total) {
            var input=MPSMCData();input.command=8;input.index=UInt32(index)
            guard let out=call(&input),let key=String(bytes:[24,16,8,0].map{UInt8((out.key>>$0)&255)},encoding:.ascii) else{continue}
            guard ["T","V","I","P"].contains(String(key.prefix(1))) || (key.hasPrefix("F") && key.hasSuffix("Ac")) else{continue}
            guard keys.count<1024 else{break}
            keys.append(key)
        }
    }
    func sample(full:Bool=true)->[Sensor] {
        connect()
        let selected:[String]
        if full {discover();selected=keys}
        else {
            let count=Int(min(8,max(0,read("FNum") ?? 0)))
            selected=(0..<count).map{"F\($0)Ac"}+["TB1T","TB2T","TH0x"]+(m1 ? Array(Self.m1Names.keys):[])
        }
        return selected.compactMap{key in
            guard let value=read(key) else{return nil}
            let unit:String,range:ClosedRange<Double>
            switch key.first{case "T":unit="°C";range=1...130;case "V":unit="V";range=0...100;case "I":unit="A";range = -100...100;case "P":unit="W";range=0...1000;case "F":unit="rpm";range=0...20000;default:return nil}
            guard range.contains(value) else{return nil}
            var name=key
            if key.hasPrefix("F"),key.hasSuffix("Ac"){name="Вентилятор "+String((Int(key.dropFirst().prefix(1)) ?? 0)+1)}
            let generic=["TB1T":"Батарея 1","TB2T":"Батарея 2","TH0x":"NAND","TW0P":"Wi-Fi","PSTR":"Система · мощность","PCPC":"CPU · мощность","PG0C":"GPU · мощность","VD0R":"Питание · напряжение","ID0R":"Питание · ток","TaLP":"Воздух слева","TaRF":"Воздух справа"]
            if let label=generic[key]{name=label}
            if m1,let label=Self.m1Names[key]{name=label}
            if UserDefaults.standard.string(forKey:"language")=="en" {
                for (ru,en) in [("Вентилятор","Fan"),("Батарея","Battery"),("Система","System"),("мощность","power"),("Питание","Power supply"),("напряжение","voltage"),("ток","current"),("Воздух слева","Airflow left"),("Воздух справа","Airflow right"),("датчик","sensor"),("Память","Memory")] {name=name.replacingOccurrences(of:ru,with:en)}
            }
            return Sensor(id:key,name:name,unit:unit,value:value)
        }.sorted{a,b in a.unit==b.unit ? a.name.localizedStandardCompare(b.name) == .orderedAscending:a.unit<b.unit}
    }
    static func hidName(_ key:String)->String {
        let prefixes=[("pACC MTR Temp Sensor","CPU · P"),("eACC MTR Temp Sensor","CPU · E"),("GPU MTR Temp Sensor","GPU"),("SOC MTR Temp Sensor","SoC"),("ANE MTR Temp Sensor","Neural Engine"),("ISP MTR Temp Sensor","Image Signal Processor"),("PMGR SOC Die Temp Sensor","Power Manager · SoC"),("PMU tdev","Power Manager · device"),("PMU tdie","Power Manager · die")]
        for (prefix,title) in prefixes where key.hasPrefix(prefix){return title+" · "+key.dropFirst(prefix.count).trimmingCharacters(in:.whitespaces)}
        if key=="gas gauge battery"{return tr("Батарея","Battery")}
        if key.hasPrefix("NAND CH"){return "SSD · "+key.dropFirst(5)}
        return key
    }
    // Model-scoped labels. Unknown keys remain visible by their real identifier.
    private static let m1Names=["Tp09":"CPU · E-датчик 1","Tp0T":"CPU · E-датчик 2","Tp01":"CPU · P-датчик 1","Tp05":"CPU · P-датчик 2","Tp0D":"CPU · P-датчик 3","Tp0H":"CPU · P-датчик 4","Tp0L":"CPU · P-датчик 5","Tp0P":"CPU · P-датчик 6","Tp0X":"CPU · P-датчик 7","Tp0b":"CPU · P-датчик 8","Tg05":"GPU 1","Tg0D":"GPU 2","Tg0L":"GPU 3","Tg0T":"GPU 4","Tm02":"Память 1","Tm06":"Память 2","Tm08":"Память 3","Tm09":"Память 4"]
}
