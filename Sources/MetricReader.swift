import Foundation
import Darwin
import IOKit

// Runtime-only values. No paths, command lines, environment, URLs, packet capture or disk writes.
final class LiveMetricReader {
    private let host=mach_host_self()
    deinit {_ = mach_port_deallocate(mach_task_self_,host)}
    private var oldCPU:[[UInt32]]=[]
    private var oldTime:Double?
    private var oldNetwork:[String:TransferCounters]=[:]
    private var oldDisks:[String:TransferCounters]=[:]
    private var linkVolumes:[String:TransferVolume]=[:],diskVolumes:[String:TransferVolume]=[:]
    private var diskModels:[UInt64:String]=[:]
    private var oldProcesses:[Int32:(UInt64,UInt64,UInt64,UInt64)]=[:]
    private var oldEnergy:[Int32:(UInt64,UInt64)]=[:]
    private var processTime:Double?
    private var processes:[LiveProcess]=[]
    private let nanosecondsPerTick:Double? = {
        var scale=mach_timebase_info_data_t()
        guard mach_timebase_info(&scale)==KERN_SUCCESS,scale.denom>0 else{return nil}
        return Double(scale.numer)/Double(scale.denom)
    }()
    func reset() {oldTime=nil;oldCPU=[];linkVolumes=[:];diskVolumes=[:];oldNetwork=[:];oldDisks=[:];oldProcesses=[:];oldEnergy=[:];processTime=nil;processes=[]}
    func sample(details:Bool = false,energy:Bool = false,includeGPU:Bool? = nil)->LiveSample {
        let now=ProcessInfo.processInfo.systemUptime,stamp=Date()
        let dt=oldTime.map{now-$0}
        if dt == nil || dt!<=0 || dt!>30 {reset()}
        let interval=oldTime.map{now-$0}
        let cpu=readCPU(),memory=readMemory(),network=readNetwork(interval),disks=readDisks(interval)
        if details {processes=readProcesses(now,energy:energy);processTime=now} else {processes=[];oldProcesses=[:];oldEnergy=[:];processTime=nil}
        oldTime=now
        let gpu=(includeGPU ?? details) ? readGPU():nil
        let internet = InternetInterface.read(from: network)
        return LiveSample(date:stamp,uptime:now,cpu:cpu,memory:memory,interfaces:network,primary:internet.systemRoute,processes:processes,disks:disks,gpu:gpu?.utilization,gpuAllocated:gpu?.allocated,gpuInUse:gpu?.inUse,internetInterface:internet.uplink)
    }
    private func readCPU()->LiveCPU? {
        var data:processor_info_array_t?,count:mach_msg_type_number_t=0,n:natural_t=0
        guard host_processor_info(host,PROCESSOR_CPU_LOAD_INFO,&n,&data,&count)==KERN_SUCCESS,let data else{return nil}
        defer{vm_deallocate(mach_task_self_,vm_address_t(UInt(bitPattern:data)),vm_size_t(count)*vm_size_t(MemoryLayout<integer_t>.size))}
        guard n>0,n<=256,count>=n*4 else{return nil}
        let cores=(0..<Int(n)).map{i in (0..<4).map{UInt32(bitPattern:data[i*4+$0])}}
        let values=cores.enumerated().map{i,current in i<oldCPU.count ? LiveMath.cpu(current,oldCPU[i]):nil}
        oldCPU=cores
        let valid=values.compactMap{$0}
        var load=[Double](repeating:0,count:3);let loaded=getloadavg(&load,3)
        return LiveCPU(total:valid.isEmpty ? nil:valid.reduce(0){$0+$1.0}/Double(valid.count),user:valid.isEmpty ? nil:valid.reduce(0){$0+$1.1}/Double(valid.count),system:valid.isEmpty ? nil:valid.reduce(0){$0+$1.2}/Double(valid.count),cores:values.map{$0?.0},load:loaded>0 ? Array(load.prefix(Int(loaded))):[])
    }
    private func readMemory()->LiveMemory? {
        var vm=vm_statistics64_data_t(),count=mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size/MemoryLayout<integer_t>.size)
        let result=withUnsafeMutablePointer(to:&vm){$0.withMemoryRebound(to:integer_t.self,capacity:Int(count)){host_statistics64(host,HOST_VM_INFO64,$0,&count)}}
        guard result==KERN_SUCCESS else{return nil}
        let page=Int64(vm_kernel_page_size),total=Int64(ProcessInfo.processInfo.physicalMemory)
        let wired=Int64(vm.wire_count)*page,compressed=Int64(vm.compressor_page_count)*page
        let cached=(Int64(vm.purgeable_count)+Int64(vm.external_page_count))*page
        let occupied=(Int64(vm.active_count)+Int64(vm.inactive_count)+Int64(vm.speculative_count))*page+wired+compressed
        let used=min(total,max(0,occupied-cached))
        var pressure:Int32=0,pressureSize=MemoryLayout<Int32>.size
        let pressureOK=sysctlbyname("kern.memorystatus_vm_pressure_level",&pressure,&pressureSize,nil,0)==0
        var swap=xsw_usage(),swapSize=MemoryLayout<xsw_usage>.size
        let swapOK=sysctlbyname("vm.swapusage",&swap,&swapSize,nil,0)==0
        return LiveMemory(total:total,used:used,wired:wired,compressed:compressed,cached:cached,swap:swapOK ? Int64(exactly:swap.xsu_used):nil,uncompressed:Int64(clamping:vm.total_uncompressed_pages_in_compressor)*page,pressure:pressureOK && [1,2,4].contains(pressure) ? Int(pressure):nil)
    }
    private func readNetwork(_ interval:Double?)->[LiveInterface] {
        var counters=[ARInterfaceCounters](repeating:ARInterfaceCounters(),count:128)
        let count=ARReadInterfaces(&counters,Int32(counters.count))
        guard count>=0 else{oldNetwork=[:];return []}
        var volumes=[String:TransferVolume]()
        var result:[LiveInterface]=[],next:[String:TransferCounters]=[:]
        for var item in counters.prefix(Int(count)) {
            let name=withUnsafePointer(to:&item.name){$0.withMemoryRebound(to:CChar.self,capacity:Int(IFNAMSIZ)){String(cString:$0)}}
            let up=item.up != 0
            let counters=TransferCounters(identity:UInt64(item.index),received:item.received,sent:item.sent,fullWidth:item.fullWidth != 0)
            let (down,upload)=counters.rates(since:up ? oldNetwork[name]:nil,interval:interval)
            if up {
                volumes[name]=TransferVolume.next(oldNetwork[name],counters,total:linkVolumes[name],interval:interval)
                next[name]=counters
            }
            result.append(LiveInterface(name:name,up:up,download:down,upload:upload,index:item.index,volume:volumes[name]))
        }
        linkVolumes=volumes;oldNetwork=next;return result.sorted{$0.name<$1.name}
    }
    private func readProcesses(_ now:Double,energy:Bool)->[LiveProcess] {
        let required=proc_listpids(UInt32(PROC_ALL_PIDS),0,nil,0)
        // A failed enumeration cannot be the baseline for the next interval.
        guard required>0 else{oldProcesses=[:];oldEnergy=[:];return []}
        let capacity=min(8192,Int(required)/MemoryLayout<Int32>.size+128)
        var pids=[Int32](repeating:0,count:capacity)
        let bytes=proc_listpids(UInt32(PROC_ALL_PIDS),0,&pids,Int32(capacity*MemoryLayout<Int32>.size))
        guard bytes>0 else{oldProcesses=[:];oldEnergy=[:];return []}
        let dt=processTime.map{now-$0};var next:[Int32:(UInt64,UInt64,UInt64,UInt64)]=[:],result:[LiveProcess]=[];var energies:[Int32:(UInt64,UInt64)]=[:]
        let count=min(capacity,Int(bytes)/MemoryLayout<Int32>.size)
        next.reserveCapacity(count);result.reserveCapacity(count)
        var nameBytes=[CChar](repeating:0,count:128)
        for pid in pids.prefix(count) where pid>0 {
            var usage=rusage_info_v2();guard ARProcessUsage(pid,&usage)==0 else{continue}
            let length=Int(proc_name(pid,&nameBytes,UInt32(nameBytes.count)))
            guard length>0,length<nameBytes.count else{continue}
            nameBytes[length]=0
            let name=String(cString:nameBytes);guard !name.unicodeScalars.contains(where:{$0.value<32}) else{continue}
            let (time,overflow)=usage.ri_user_time.addingReportingOverflow(usage.ri_system_time);guard !overflow else{continue}
            let old=oldProcesses[pid],same=old?.0==usage.ri_proc_start_abstime
            let cpu=same && dt != nil && nanosecondsPerTick != nil ? LiveMath.rate(time,old!.1,dt!).map{$0*nanosecondsPerTick!/1_000_000_000*100}:nil
            let read=same && dt != nil ? LiveMath.rate(usage.ri_diskio_bytesread,old!.2,dt!):nil
            let write=same && dt != nil ? LiveMath.rate(usage.ri_diskio_byteswritten,old!.3,dt!):nil
            next[pid]=(usage.ri_proc_start_abstime,time,usage.ri_diskio_bytesread,usage.ri_diskio_byteswritten)
            var watts:Double?
            if energy {
                var e=rusage_info_v6()
                if MPProcessEnergy(pid,&e)==0,e.ri_energy_nj>0 {
                    energies[pid]=(e.ri_proc_start_abstime,e.ri_energy_nj)
                    if let old=oldEnergy[pid],old.0==e.ri_proc_start_abstime,let dt {watts=LiveMath.rate(e.ri_energy_nj,old.1,dt).map{$0/1e9}}
                }
            }
            result.append(LiveProcess(pid:pid,name:name,cpu:cpu,memory:Int64(clamping:usage.ri_phys_footprint),read:read,write:write,energyWatts:watts,processStart:usage.ri_proc_start_abstime))
        }
        oldProcesses=next;oldEnergy=energies;return result
    }
    private func readGPU()->(utilization:Double?,allocated:Int64?,inUse:Int64?)? {
        var iterator:io_iterator_t=0;guard IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching("IOAccelerator"),&iterator)==KERN_SUCCESS else{return nil};defer{IOObjectRelease(iterator)}
        while case let item=IOIteratorNext(iterator),item != 0 {
            defer{IOObjectRelease(item)}
            guard let stats=IORegistryEntryCreateCFProperty(item,"PerformanceStatistics" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? [String:Any] else{continue}
            if let value=GPUDriverStats.read(stats){return value}
        }
        return nil
    }
    private func readDisks(_ interval:Double?)->[LiveDisk] {
        var iterator:io_iterator_t=0;guard IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching("IOBlockStorageDriver"),&iterator)==KERN_SUCCESS else{oldDisks=[:];return []};defer{IOObjectRelease(iterator)}
        var volumes=[String:TransferVolume]()
        var next:[String:TransferCounters]=[:],result:[LiveDisk]=[],seen=Set<UInt64>()
        while case let item=IOIteratorNext(iterator),item != 0 {
            defer{IOObjectRelease(item)}
            guard let name=NVMeHealthReader.wholeBSD(item),let stats=IORegistryEntryCreateCFProperty(item,"Statistics" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? [String:Any],let read=(stats["Bytes (Read)"] as? NSNumber)?.uint64Value,let write=(stats["Bytes (Write)"] as? NSNumber)?.uint64Value else{continue}
            var registryID:UInt64=0
            let identified=IORegistryEntryGetRegistryEntryID(item,&registryID)==KERN_SUCCESS
            if identified {seen.insert(registryID)}
            let model=(identified ? diskModels[registryID]:nil) ?? diskModel(item)
            if identified,let model {diskModels[registryID]=model}
            let counters=TransferCounters(identity:identified ? registryID:nil,received:read,sent:write)
            let (r,w)=counters.rates(since:oldDisks[name],interval:interval)
            if identified { volumes[name]=TransferVolume.next(oldDisks[name],counters,total:diskVolumes[name],interval:interval) }
            result.append(LiveDisk(name:name,read:r,write:w,model:model,registryID:counters.identity,volume:volumes[name]))
            next[name]=counters
        }
        diskModels=diskModels.filter{seen.contains($0.key)}
        diskVolumes=volumes;oldDisks=next;return result.sorted{$0.name<$1.name}
    }
    private func diskModel(_ driver:io_registry_entry_t)->String? {
        var current=driver,owned=false
        defer{if owned {IOObjectRelease(current)}}
        for _ in 0..<8 {
            if let properties=IORegistryEntryCreateCFProperty(current,"Device Characteristics" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? [String:Any],
               let name=DiskModelName.make(vendor:properties["Vendor Name"] as? String,product:properties["Product Name"] as? String) {return name}
            var parent:io_registry_entry_t=0
            guard IORegistryEntryGetParentEntry(current,kIOServicePlane,&parent)==KERN_SUCCESS else{break}
            if owned {IOObjectRelease(current)}
            current=parent;owned=true
        }
        return nil
    }
}
