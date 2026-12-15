import Foundation

enum DiskVolumeMapping {
    static func resolve(_ plist:[String:Any], visiblePaths:Set<String>)->[String:[String]] {
        let disks=plist["AllDisksAndPartitions"] as? [[String:Any]] ?? []
        var result:[String:Set<String>]=[:]
        func whole(_ value:String)->String? {
            guard let range=value.range(of:"^disk[0-9]+",options:.regularExpression) else{return nil}
            return String(value[range])
        }
        func add(_ rows:[[String:Any]],to devices:[String]) {
            for row in rows {
                guard let path=row["MountPoint"] as? String,visiblePaths.contains(path),
                      let raw=row["VolumeName"] as? String else{continue}
                let name=raw.trimmingCharacters(in:.whitespacesAndNewlines)
                guard !name.isEmpty,name.count<=255,!name.unicodeScalars.contains(where:{$0.value<32}) else{continue}
                for disk in devices {result[disk,default:[]].insert(name)}
            }
        }
        for disk in disks {
            guard let id=disk["DeviceIdentifier"] as? String else{continue}
            if let stores=disk["APFSPhysicalStores"] as? [[String:Any]] {
                let devices=stores.compactMap{($0["DeviceIdentifier"] as? String).flatMap(whole)}
                add(disk["APFSVolumes"] as? [[String:Any]] ?? [],to:devices)
            } else if let physical=whole(id),physical==id {
                add(disk["Partitions"] as? [[String:Any]] ?? [],to:[physical])
            }
        }
        return result.mapValues{$0.sorted{ $0.localizedStandardCompare($1) == .orderedAscending }}
    }
}

// This runs only while the disk panel is open, on a separate utility queue.
// It reads the system's device map, never file contents.
final class DiskVolumeReader {
    private let queue=DispatchQueue(label:"local.macpulse.disk-volume-map",qos:.utility)
    private var running=false,nextRequest = -Double.infinity,signature=""
    private var generation=0
    func invalidate() {
        generation+=1
        nextRequest = -.infinity
    }
    func request(disks:[LiveDisk],completion:@escaping ([String:[String]])->Void) {
        let key=disks.map{$0.name+":"+($0.registryID.map(String.init) ?? $0.model ?? "")}.sorted().joined(separator:"|")
        let now=ProcessInfo.processInfo.systemUptime
        if key != signature {signature=key;invalidate();completion([:])}
        // Mount, rename and removal events invalidate immediately. A slow
        // fallback covers a missed notification without polling diskutil every 15s.
        guard !disks.isEmpty,!running,now>=nextRequest else{return}
        let request=generation
        running=true
        queue.async { [weak self] in
            let task=Process(),pipe=Pipe()
            task.executableURL=URL(fileURLWithPath:"/usr/sbin/diskutil")
            task.arguments=["list","-plist"];task.standardOutput=pipe;task.standardError=FileHandle.nullDevice
            var map:[String:[String]]=[:]
            do {
                try task.run()
                let timeout=DispatchWorkItem {if task.isRunning {task.terminate()}}
                DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+5,execute:timeout)
                let data=pipe.fileHandleForReading.readDataToEndOfFile();task.waitUntilExit();timeout.cancel()
                if task.terminationStatus==0, data.count<=8_000_000,
                   let plist=(try? PropertyListSerialization.propertyList(from:data,options:[],format:nil)) as? [String:Any] {
                    let urls=FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys:nil,options:.skipHiddenVolumes) ?? []
                    map=DiskVolumeMapping.resolve(plist,visiblePaths:Set(urls.map{$0.standardizedFileURL.path}))
                }
            } catch { }
            DispatchQueue.main.async { [weak self] in
                guard let self else{return};self.running=false
                guard self.generation==request else{return}
                self.nextRequest=now+(map.isEmpty ? 15:120)
                completion(map)
            }
        }
    }
}
