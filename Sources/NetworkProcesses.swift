import Foundation
import Darwin

struct NetworkProcess:Identifiable,Sendable {
    let id:String,name:String,download:Double?,upload:Double?
    var processStart:UInt64? = nil
    var pid:Int32? {id.split(separator:".").last.flatMap{Int32($0)}}
}
struct NetworkFrameParser {
    private struct Counter {let down:UInt64,up:UInt64,start:UInt64?}
    private var previous:[String:Counter]=[:]
    private var previousTime:Double?
    mutating func snapshot(_ text:String,now:Double,identity:(Int32)->UInt64?)->[NetworkProcess] {
        var frame:[String:Counter]=[:]
        for line in text.split(separator:"\n").prefix(8193) {
            let cols=line.split(separator:",",omittingEmptySubsequences:false)
            guard cols.count>=3,cols[0].utf8.count<=200,let suffix=cols[0].split(separator:".").last,let pid=Int32(suffix),pid>0,let down=UInt64(cols[1]),let up=UInt64(cols[2]),!cols[0].unicodeScalars.contains(where:{$0.value<32}) else{continue}
            frame[String(cols[0])]=Counter(down:down,up:up,start:identity(pid))
        }
        defer{previous=frame;previousTime=now}
        guard let then=previousTime else{return []}
        return frame.map{key,c in
            let old=previous[key],same=c.start != nil && c.start==old?.start
            let name=key.split(separator:".").dropLast().joined(separator:".")
            return NetworkProcess(id:key,name:name,download:same ? LiveMath.rate(c.down,old!.down,now-then):nil,upload:same ? LiveMath.rate(c.up,old!.up,now-then):nil,processStart:c.start)
        }.sorted{($0.download ?? 0)+($0.upload ?? 0)>($1.download ?? 0)+($1.upload ?? 0)}
    }
}
// One brief stock-Apple snapshot every 5 seconds, only while Network is visible.
// A continuous nettop (even its low-CPU mode with a PTY) was rejected by measured
// CPU overhead. One-shot CSV also avoids buffered frames corrupting rate timing.
// No DNS, socket addresses, packet contents or persistent logs.
final class NetworkProcesses {
    private var process:Process?,timer:DispatchSourceTimer?
    var active:Bool {timer != nil}
    private let queue=DispatchQueue(label:"local.macpulse.network",qos:.utility)
    private var generation=0,parser=NetworkFrameParser()
    var onUpdate:(([NetworkProcess])->Void)?
    var onState:((String)->Void)?
    func start(){
        guard timer==nil else{return};generation+=1
        queue.async{self.parser=NetworkFrameParser()}
        let source=DispatchSource.makeTimerSource(queue:.main)
        // Moving the pointer across Network on the way to another panel
        // should not launch a helper at all.
        source.schedule(deadline:.now() + .milliseconds(500),repeating:5,leeway:.milliseconds(200))
        source.setEventHandler{[weak self] in self?.sample()};timer=source;source.resume()
    }
    private func sample(){
        guard process==nil else{return}
        let token=generation,stamp=ProcessInfo.processInfo.systemUptime
        let child=Process(),output=Pipe();child.executableURL=URL(fileURLWithPath:"/usr/bin/nettop")
        child.arguments=["-P","-L","1","-c","-x","-n","-t","external","-J","bytes_in,bytes_out"]
        child.standardOutput=output;child.standardError=FileHandle.nullDevice;child.standardInput=FileHandle.nullDevice
        do{try child.run()}catch{onState?(tr("Счетчики процессов недоступны","Process counters unavailable"));return}
        try? output.fileHandleForWriting.close();process=child
        if stamp<5 || previousRowsEmpty{onState?(tr("Измеряем скорость…","Measuring rates…"))}
        DispatchQueue.main.asyncAfter(deadline:.now()+2){[weak child] in if let child,child.isRunning{Self.end(child)}}
        queue.async { [weak self] in
            defer{try? output.fileHandleForReading.close()}
            var buffer=Data(),overflow=false
            while true {
                let data=output.fileHandleForReading.availableData
                if data.isEmpty{break};buffer.append(data)
                if buffer.count>2_000_000{overflow=true;Self.end(child);break}
            }
            child.waitUntilExit()
            let valid = !overflow && child.terminationStatus==0 && !buffer.isEmpty
            let result=valid ? self?.parser.snapshot(String(decoding:buffer,as:UTF8.self),now:stamp,identity:{pid in
                var usage=rusage_info_v2();return ARProcessUsage(pid,&usage)==0 ? usage.ri_proc_start_abstime:nil
            }):nil
            DispatchQueue.main.async{[weak self] in
                guard let self,self.generation==token else{return};self.process=nil
                self.previousRowsEmpty=result?.isEmpty ?? true
                if let result{self.onUpdate?(Array(result.prefix(30)));self.onState?(tr("Трафик процессов · раз в 5 секунд","Process traffic · every 5 seconds"))}
                else{self.onUpdate?([]);self.onState?(tr("Счетчики процессов недоступны","Process counters unavailable"))}
            }
        }
    }
    private var previousRowsEmpty=true
    private static func end(_ child:Process){
        if child.isRunning{child.terminate()}
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+1){if child.isRunning{kill(child.processIdentifier,SIGKILL)}}
    }
    func stop(){guard timer != nil || process != nil else{return};generation+=1;timer?.cancel();timer=nil;if let child=process{Self.end(child)};process=nil;previousRowsEmpty=true;onUpdate?([]);onState?("")}
    deinit{timer?.cancel();if let process{Self.end(process)}}
}
