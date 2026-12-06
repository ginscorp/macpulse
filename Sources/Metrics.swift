import Foundation

struct LiveCPU:Sendable {
    let total:Double?,user:Double?,system:Double?,cores:[Double?],load:[Double]
}
struct LiveMemory:Sendable {
    let total:Int64,used:Int64,wired:Int64,compressed:Int64,cached:Int64,swap:Int64?,uncompressed:Int64
    let pressure:Int?
    var percent:Double {total>0 ? Double(used)/Double(total)*100:0}
}
struct LiveInterface:Identifiable,Sendable {
    let name:String,up:Bool,download:Double?,upload:Double?
    var id:String{name}
}
struct LiveProcess:Identifiable,Sendable {
    let pid:Int32,name:String,cpu:Double?,memory:Int64,read:Double?,write:Double?,energyWatts:Double?
    var processStart:UInt64? = nil
    var id:Int32{pid}
}
struct LiveDisk:Identifiable,Sendable {
    let name:String,read:Double?,write:Double?
    var model:String? = nil
    var id:String{name}
    var displayName:String { model.map{"\($0) · \(name)"} ?? name }
}
enum DiskModelName {
    static func make(vendor:String?,product:String?)->String? {
        func clean(_ value:String?)->String? {
            guard let value else{return nil}
            let text=value.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !text.isEmpty, text.count<=120, !text.unicodeScalars.contains(where:{$0.value<32}) else{return nil}
            return text
        }
        guard let product=clean(product) else{return clean(vendor)}
        guard let vendor=clean(vendor), !product.lowercased().hasPrefix(vendor.lowercased()) else{return product}
        return vendor+" "+product
    }
}
struct LiveSample:Sendable {
    let date:Date,uptime:Double,cpu:LiveCPU?,memory:LiveMemory?,interfaces:[LiveInterface],primary:String?
    let processes:[LiveProcess],disks:[LiveDisk],gpu:Double?
    var gpuAllocated:Int64? = nil,gpuInUse:Int64? = nil
    var internetInterface:String? = nil
}
struct LivePoint:Identifiable,Sendable {
    let id:Int,segment:Int,date:Date,cpu:Double?,memory:Double?,download:Double?,upload:Double?,read:Double?,write:Double?
    let cpuUser:Double?,cpuSystem:Double?
}
enum GPUDriverStats {
    static func read(_ stats:[String:Any])->(utilization:Double?,allocated:Int64?,inUse:Int64?)? {
        func number(_ key:String)->NSNumber? {
            guard let n=stats[key] as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID() else{return nil}
            return n
        }
        let raw=number("Device Utilization %")?.doubleValue
        let percent=raw.flatMap{$0.isFinite && (0...100).contains($0) ? $0:nil}
        func bytes(_ key:String)->Int64? {guard let n=number(key),n.int64Value>=0 else{return nil};return n.int64Value}
        let allocated=bytes("Alloc system memory"),inUse=bytes("In use system memory")
        guard percent != nil || allocated != nil || inUse != nil else{return nil}
        return(percent,allocated,inUse)
    }
}
enum HistoryWindow {
    static let maxPoints=2000
    static func trim(_ values:[LivePoint],at now:Date)->[LivePoint] {
        Array(values.filter{$0.date>=now.addingTimeInterval(-3600)}.suffix(maxPoints))
    }
}
enum ChartHit {
    // The horizontal axis ends at the latest displayed point, just like the graph.
    // Reject gaps rather than inventing a measurement or borrowing a distant one.
    static func nearest(_ points:[LivePoint],fraction:Double,minutes:Int)->LivePoint? {
        guard let end=points.last?.date,fraction.isFinite,(0...1).contains(fraction),minutes>0 else{return nil}
        let target=end.addingTimeInterval((fraction-1)*Double(minutes)*60)
        guard let point=points.min(by:{abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target))}),abs(point.date.timeIntervalSince(target)) <= 6 else{return nil}
        return point
    }
}
enum LiveMath {
    static func cpu(_ current:[UInt32],_ old:[UInt32])->(Double,Double,Double)? {
        guard current.count==4,old.count==4 else{return nil}
        let d=zip(current,old).map{UInt64($0 &- $1)},total=d.reduce(0,+)
        guard total>0 else{return nil}
        let user=Double(d[0]+d[3])/Double(total)*100,system=Double(d[1])/Double(total)*100
        return(user+system,user,system)
    }
    static func rate(_ value:UInt64,_ old:UInt64,_ seconds:Double)->Double? {
        guard seconds>0,seconds<=30,value>=old else{return nil}
        return Double(value-old)/seconds
    }
}
