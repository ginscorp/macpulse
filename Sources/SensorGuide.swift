import Foundation

struct SensorReading:Identifiable {
    let id:String,title:String,unit:String,value:Double?,sources:[String],explanation:String
    var text:String {guard let value else{return "—"};return Format.number(value,unit=="rpm" ? 0:1)+" "+unit}
    var fanState:String {guard let value else{return tr("Нет показания","No reading")};return value>0 ? tr("Вращается","Running"):tr("Остановлен","Stopped")}
}

enum SensorGuide {
    // HID product names and model-scoped SMC labels follow the bundled Stats MIT reference.
    // Probe suffixes are hardware identifiers, not a count or topology of CPU cores.
    static func readings(_ d:Details,compactOnly:Bool=false)->[SensorReading] {
        let raw=d.sensors.filter{$0.value.isFinite}
        func group(_ prefix:String,_ fallback:(Sensor)->Bool={_ in false})->[Sensor] {
            let hid=raw.filter{$0.id.hasPrefix("HID:"+prefix) && $0.unit=="°C"}
            return hid.isEmpty ? raw.filter{!$0.id.hasPrefix("HID:") && $0.unit=="°C" && fallback($0)}:hid
        }
        var rows:[SensorReading]=[]
        func add(_ id:String,_ title:String,_ probes:[Sensor],_ explanation:String,required:Bool=false){
            guard required || !probes.isEmpty else{return}
            rows.append(SensorReading(id:id,title:title,unit:probes.first?.unit ?? "°C",value:probes.isEmpty ? nil:probes.map(\.value).reduce(0,+)/Double(probes.count),sources:probes.map(\.id),explanation:explanation+(probes.count>1 ? tr(" Среднее арифметическое доступных датчиков группы."," Arithmetic mean of available probes in this group."):"")))
        }
        add("ane","Apple Neural Engine",group("ANE MTR Temp Sensor"),tr("Блок вычислений машинного обучения.","Machine learning accelerator."),required:true)
        let battery=group("gas gauge battery",{$0.id=="TB1T" || $0.id=="TB2T"})
        if !battery.isEmpty{add("battery",tr("Батарея","Battery"),battery,tr("Температура аккумулятора.","Battery temperature."))}
        else {rows.append(SensorReading(id:"battery",title:tr("Батарея","Battery"),unit:"°C",value:d.battery?.temperature,sources:d.battery?.temperature == nil ? []:["AppleSmartBattery.Temperature"],explanation:tr("Температура контроллера аккумулятора.","Battery controller temperature.")))}
        add("cpu-e",tr("CPU · экономичные ядра","CPU · efficiency cores"),group("eACC MTR Temp Sensor",{$0.name.hasPrefix("CPU · E")}),tr("Датчики группы энергоэффективных ядер CPU. Номер датчика не равен номеру ядра.","Probes for the CPU efficiency cluster. A probe index is not a CPU core number."),required:true)
        add("cpu-p",tr("CPU · мощные ядра","CPU · performance cores"),group("pACC MTR Temp Sensor",{$0.name.hasPrefix("CPU · P")}),tr("Датчики группы производительных ядер CPU. Номер датчика не равен номеру ядра.","Probes for the CPU performance cluster. A probe index is not a CPU core number."),required:true)
        for fan in raw.filter({$0.unit=="rpm"}).sorted(by:{$0.id<$1.id}) {
            rows.append(SensorReading(id:fan.id,title:fan.name,unit:"rpm",value:fan.value,sources:[fan.id],explanation:tr("Фактические обороты в минуту. Ноль означает остановку, а не ошибку. MacPulse только читает показание и не меняет управление.","Measured revolutions per minute. Zero means stopped, not a read error. MacPulse reads only; it does not control the fan.")))
        }
        if !raw.contains(where:{$0.unit=="rpm"}) {rows.append(SensorReading(id:"fan-unavailable",title:tr("Вентилятор","Fan"),unit:"rpm",value:nil,sources:[],explanation:tr("Обороты не получены. Mac может быть без вентилятора; отсутствие показания не означает 0 rpm.","No speed reading. This Mac may be fanless; missing data does not mean 0 rpm.")))}
        if compactOnly {return rows}
        let gpu=group("GPU MTR Temp Sensor",{$0.name.hasPrefix("GPU")})
        for (i,s) in gpu.sorted(by:{$0.id.localizedStandardCompare($1.id) == .orderedAscending}).enumerated(){add("gpu-\(i)","GPU · \(i+1)",[s],tr("Температурная точка графического процессора. Нумерация строк не означает номер графического ядра.","GPU temperature probe. Row numbering does not identify a GPU core."))}
        add("isp","Image Signal Processor",group("ISP MTR Temp Sensor"),tr("Блок обработки изображения, в том числе камеры.","Image processing block, including camera processing."))
        let soc=group("SOC MTR Temp Sensor")
        for (i,s) in soc.sorted(by:{$0.id.localizedStandardCompare($1.id) == .orderedAscending}).enumerated(){add("soc-\(i)","SoC Die · \(i+1)",[s],tr("Температурная точка на кристалле системы на чипе. Это не отдельный процессор.","System-on-chip die temperature probe, not a separate processor."))}
        add("soc-average",tr("SoC · среднее","SoC · average"),soc,tr("Средняя температура доступных SOC MTR датчиков.","Average of available SOC MTR probes."))
        add("pmgr","Power Manager · SoC",group("PMGR SOC Die Temp Sensor"),tr("Температурные точки подсистемы управления питанием SoC.","SoC power management temperature probes."))
        add("pmu","Power Manager · Dies",group("PMU tdie"),tr("Датчики кристаллов контроллеров питания PMU. Не смешиваются с PMU tdev.","Power management unit die probes. PMU tdev readings are not mixed in."))
        add("ssd","SSD · NAND",group("NAND CH",{$0.id=="TH0x"}),tr("Датчики каналов флеш-памяти. Могут отличаться от общей температуры NVMe SMART.","Flash channel temperatures. They may differ from the NVMe SMART composite reading."))
        for f in d.smart.filter({$0.key.hasSuffix("TemperatureC")}) {
            guard let v=Double(f.value),v.isFinite,(-40...130).contains(v) else{continue}
            rows.append(SensorReading(id:f.key,title:"SSD · SMART",unit:"°C",value:v,sources:[f.key],explanation:tr("Общая температура из отчета NVMe SMART. Обновляется раз в минуту, пока открыты датчики или диски.","NVMe SMART composite temperature. Refreshed once a minute while sensors or disks are open.")))
        }
        return rows
    }
    static func compact(_ d:Details)->[SensorReading] {readings(d,compactOnly:true)}
    static func description(_ s:Sensor)->String {
        if s.unit=="rpm" {return tr("Фактическая скорость вентилятора; 0 rpm — остановлен. Управление не меняется.","Actual fan speed; 0 rpm means stopped. Control is not changed.")}
        let key=s.id.replacingOccurrences(of:"HID:",with:"")
        let known:[(String,String,String)]=[
            ("eACC MTR Temp","Датчик энергоэффективного кластера CPU.","CPU efficiency cluster probe."),
            ("pACC MTR Temp","Датчик производительного кластера CPU.","CPU performance cluster probe."),
            ("GPU MTR Temp","Температурная точка GPU.","GPU temperature probe."),
            ("ANE MTR Temp","Ускоритель машинного обучения Neural Engine.","Neural Engine machine learning accelerator."),
            ("ISP MTR Temp","Блок обработки изображений.","Image signal processor."),
            ("SOC MTR Temp","Температурная точка кристалла SoC.","System-on-chip die temperature probe."),
            ("PMGR SOC Die","Подсистема управления питанием SoC.","SoC power management subsystem."),
            ("PMU tdie","Температура кристалла контроллера питания.","Power management unit die temperature."),
            ("PMU tdev","Датчик PMU tdev. Точная физическая точка не документирована.","PMU tdev sensor. Exact physical location is undocumented."),
            ("gas gauge battery","Датчик аккумулятора.","Battery temperature probe."),
            ("NAND CH","Канал флеш-памяти SSD.","SSD flash memory channel.")]
        if let entry=known.first(where:{key.hasPrefix($0.0)}){return tr(entry.1,entry.2)+tr(" Индекс — аппаратная метка, не номер ядра. Источник: имя HID / справочник Stats."," The index is a hardware label, not a core number. Source: HID name / Stats reference.")}
        if !s.id.hasPrefix("HID:"),s.name != s.id {return s.name+tr(". Назначение по справочнику SMC Stats; для CPU/GPU привязка ограничена семейством M1.",". Label from the Stats SMC reference; CPU/GPU mappings are scoped to M1.")}
        return tr("Назначение этого аппаратного кода не подтверждено. Известна только величина по формату SMC: ","This hardware code has no verified component mapping. Only the SMC measurement type is known: ")+s.unit+tr(". В основную сводку не включается.",". Excluded from the curated overview.")
    }
}
