import SwiftUI
import AppKit
import ServiceManagement

private final class CopyIPAddressState:ObservableObject {
    @Published var copied=false
    private var generation=0
    func copy(_ address:String) {
        guard IPClipboard.copy(address) else {copied=false;return}
        generation+=1
        let previous=generation
        copied=true
        DispatchQueue.main.asyncAfter(deadline:.now()+2) { [weak self] in
            guard let self,self.generation==previous else{return}
            self.copied=false
        }
    }
}
struct CopyIPAddressButton:View {
    let address:String
    @StateObject private var state=CopyIPAddressState()
    var body:some View {
        Button {state.copy(address)} label: {Image(systemName:state.copied ? "checkmark":"doc.on.doc").frame(width:26,height:26).background(Color.primary.opacity(0.06),in:Circle()).contentShape(Circle())}
            .buttonStyle(.plain)
            .foregroundStyle(state.copied ? .green:.secondary)
            .help(state.copied ? tr("Скопировано","Copied"):tr("Скопировать IP-адрес","Copy IP address"))
            .accessibilityLabel(state.copied ? tr("Скопировано","Copied"):tr("Скопировать IP-адрес","Copy IP address"))
    }
}

final class PanelFields:ObservableObject {
    @Published var minutes=2
    @Published var diskMode=0
    @Published var sensorFilter=""
    @Published var sensorTab=0
}
private extension View {
    func monitorList(_ monitor:Monitor, _ panel:MonitorSection) -> some View {
        onGeometryChange(for:Bool.self) { proxy in
            guard let viewport=proxy.bounds(of:.scrollView) else{return false}
            return viewport.intersects(CGRect(origin:.zero,size:proxy.size))
        } action: { visible in
            monitor.setListVisible(visible,in:panel)
        }
        .onDisappear { monitor.setListVisible(false,in:panel) }
    }
}
struct DetailView:View {
    @ObservedObject var monitor:Monitor
    let section:MonitorSection
    var close:()->Void
    @StateObject private var fields=PanelFields()
    @StateObject private var wifiPermission=WiFiPermission()
    @Environment(\.colorScheme) var scheme
    private var ink:PulseInk {PulseInk(scheme)}
    #if MACPULSE_PREVIEW
    var rendering=false
    var previewContents:Self { var v=self;v.rendering=true;return v }
    #endif
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                SectionHeading(section:section,large:true)
                Spacer()
                PulseStatus(paused:monitor.paused)
                ToolButton(icon:"xmark",label:tr("Закрыть раздел","Close details"),action:close)
            }.padding(.horizontal,18).frame(height:52)
            #if MACPULSE_PREVIEW
            if rendering {
                VStack(alignment:.leading,spacing:10) { panelContents }.padding(.horizontal,13)
            } else { scrolling }
            #else
            scrolling
            #endif
            HStack(spacing:5) {
                Image(systemName:"clock")
                Text(tr("Последний замер","Last reading"))
                Spacer()
                Text(monitor.current?.date.formatted(date:.omitted,time:.standard) ?? "—").monospacedDigit()
            }.font(.system(size:11,weight:.medium)).foregroundStyle(ink.label).padding(.horizontal,18).frame(height:35)
        }.frame(width:PulseLayout.detail).background(PanelPaper(accent:section)).foregroundStyle(ink.text)
    }
    private var scrolling:some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:10) { panelContents }
                .padding(.horizontal,13).padding(.bottom,1)
        }.scrollBounceBehavior(.basedOnSize)
    }
    @ViewBuilder private var panelContents:some View {
        switch section {
        case .cpu: graph;cpu
        case .memory: graph;memory
        case .disks: graph;disks
        case .network: graph;network
        case .sensors:sensors
        case .battery:battery
        }
    }

    private var graph:some View {
        let isLink=section == .network
        let isIO=section == .disks || isLink
        let sample=monitor.current
        let points=isLink ? monitor.selectedNetworkHistory:monitor.history
        let recent=HistoryWindow.recent(points,minutes:fields.minutes)
        let peaks=HistoryWindow.peaks(recent)
        return Surface(tint:ink.tint(section)) {
            VStack(alignment:.leading,spacing:11) {
                if isLink {
                    Picker(tr("Источник","Source"),selection:$monitor.interface) {
                        Text(internetInterfaceLabel).tag("auto")
                        ForEach(monitor.current?.interfaces.filter(\.up) ?? []) { i in Text(i.name).tag(i.name) }
                    }.font(.system(size:12))
                }
                HStack(spacing:10) {
                    if isIO {
                        Text(isLink ? tr("Скорость сети","Network speed"):tr("Все диски","All disks"))
                            .font(.system(size:14,weight:.semibold))
                    } else {
                        VStack(alignment:.leading,spacing:1) {
                            Text(section == .cpu ? tr("Загрузка CPU","CPU usage"):tr("Занято памяти","Memory used"))
                                .font(.system(size:12,weight:.medium)).foregroundStyle(ink.label)
                            Text(Format.percent(section == .cpu ? sample?.cpu?.total:sample?.memory?.percent))
                                .font(.system(size:32,weight:.semibold,design:.rounded)).monospacedDigit()
                        }
                    }
                    Spacer(minLength:0)
                    intervalPicker
                }
                if isIO {
                    HStack(spacing:12) {
                        speed(true,isLink ? monitor.selectedNetwork?.download:sample?.diskTotals.write)
                        Rectangle().fill(ink.faint).frame(width:1,height:isLink ? 54:35)
                        speed(false,isLink ? monitor.selectedNetwork?.upload:sample?.diskTotals.read)
                    }
                }
                if section == .cpu {
                    CPUHistoryChart(points:recent,minutes:fields.minutes)
                } else {
                    MiniGraph(points:recent,section:section,minutes:fields.minutes)
                }
                HStack {
                    Text("−"+period)
                    Spacer()
                    Text(monitor.paused ? tr("Пауза","Paused"):tr("Сейчас","Now"))
                }.font(.system(size:10.5,weight:.medium)).foregroundStyle(ink.label)
                if section == .cpu {
                    HStack {
                        Text("●  "+tr("Пользователь","User")+"   "+Format.percent(sample?.cpu?.user)).foregroundStyle(ink.tint(.cpu))
                        Spacer()
                        Text("●  "+tr("Система","System")+"   "+Format.percent(sample?.cpu?.system)).foregroundStyle(ink.up)
                    }.font(.system(size:12,weight:.medium)).monospacedDigit()
                }
                if isLink {
                    Divider()
                    HStack {
                        Text(tr("Пик","Peak")).foregroundStyle(ink.label)
                        Spacer()
                        Text("↓ "+Format.networkRate(peaks.download)).foregroundStyle(ink.down)
                        Spacer()
                        Text("↑ "+Format.networkRate(peaks.upload)).foregroundStyle(ink.up)
                    }.font(.system(size:13,weight:.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.82)
                    .help(tr("Самый быстрый замер за выбранный период","Fastest sample in this time range"))
                }
            }
        }
    }

    private func speed(_ down:Bool,_ value:Double?) -> some View {
        let link=section == .network
        let title=link ? (down ? tr("Загрузка","Download"):tr("Отправка","Upload"))
                       : (down ? tr("Запись","Write"):tr("Чтение","Read"))
        let color=down ? ink.down:ink.up
        return VStack(alignment:.leading,spacing:2) {
            HStack(spacing:4) {
                Image(systemName:down ? "arrow.down":"arrow.up").foregroundStyle(color)
                Text(title).foregroundStyle(ink.label)
            }.font(.system(size:12,weight:.medium))
            Text(link ? Format.networkRate(value):Format.rate(value))
                .font(.system(size:23,weight:.semibold,design:.rounded)).foregroundStyle(color)
            if link {Text(Format.rate(value)).font(.system(size:12,weight:.medium)).foregroundStyle(ink.label)}
        }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth:.infinity,alignment:.leading).accessibilityElement(children:.combine)
    }
    private var period:String { fields.minutes == 60 ? tr("1 ч","1 hr") : String(fields.minutes)+tr(" мин"," min") }
    private var intervalPicker:some View {
        let choices=[2,10,60]
        return PulsePicker(labels:[tr("2 мин","2 min"),tr("10 мин","10 min"),tr("1 ч","1 hr")],
                             index:Binding(get:{choices.firstIndex(of:fields.minutes) ?? 0},set:{fields.minutes=choices[$0]}),
                             title:tr("Интервал графика","Chart interval")).frame(width:174)
    }
    private var cpu:some View {
        VStack(spacing:12){
            Surface{VStack(alignment:.leading,spacing:9){
                Text(tr("Частоты","Frequencies")).font(.system(size:14,weight:.semibold))
                row(tr("Энергоэффективные ядра","Efficiency cores"),monitor.details.cpuFrequency?.efficiencyMHz.map{Format.number($0/1000,2)+" GHz"} ?? "—")
                row(tr("Производительные ядра","Performance cores"),monitor.details.cpuFrequency?.performanceMHz.map{Format.number($0/1000,2)+" GHz"} ?? "—")
                row(tr("Частота GPU · оценка","GPU frequency · estimate"),monitor.details.cpuFrequency?.gpuMHz.map{Format.number($0/1000,2)+" GHz"} ?? "—")
                Text(tr("Средняя частота активных ядер. Оценка GPU экспериментальная и зависит от модели Mac.","Mean frequency while active over the interval; GPU is an experimental estimate. Availability depends on Mac model.")).font(.system(size:11)).foregroundStyle(ink.label).fixedSize(horizontal:false,vertical:true)
            }}
            Surface{VStack(alignment:.leading,spacing:9){row("GPU",Format.percent(monitor.current?.gpu));row(tr("GPU · используется системной памяти","GPU · system memory in use"),monitor.current?.gpuInUse.map(Format.memory) ?? "—");row(tr("GPU · выделено системной памяти","GPU · system memory allocated"),monitor.current?.gpuAllocated.map(Format.memory) ?? "—");Text(tr("На Apple Silicon графика использует общую память Mac.","GPU driver counters: Apple silicon uses unified memory; these are not dedicated VRAM capacity.")).font(.system(size:11)).foregroundStyle(ink.label).fixedSize(horizontal:false,vertical:true);row("Load · 1 / 5 / 15",monitor.current?.cpu?.load.map{Format.number($0,2)}.joined(separator:" / ") ?? "—");row(tr("С последнего включения","Uptime"),monitor.current.map{Format.duration($0.uptime)} ?? "—")}}
            Surface{VStack(alignment:.leading,spacing:11){
                Text(tr("Логические процессоры","Logical processors")).font(.system(size:13,weight:.semibold))
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:4),spacing:12){ForEach(Array((monitor.current?.cpu?.cores ?? []).enumerated()),id:\.offset){i,value in
                    VStack(spacing:4){
                        ZStack {Circle().stroke(Color.primary.opacity(0.08),lineWidth:4);Circle().trim(from:0,to:CGFloat(min(1,max(0,(value ?? 0)/100)))).stroke(ink.tint(.cpu),style:StrokeStyle(lineWidth:4,lineCap:.round)).rotationEffect(.degrees(-90));Text("\(i+1)").font(.system(size:10,weight:.medium)).foregroundStyle(.secondary)}.frame(width:34,height:34)
                        Text(Format.percent(value)).font(.system(size:10,weight:.medium)).monospacedDigit()
                    }.frame(maxWidth:.infinity).accessibilityLabel(tr("Логический процессор ","Logical processor ")+"\(i+1): "+Format.percent(value))
                }}
            }}
            cpuProcesses.monitorList(monitor,.cpu)
        }
    }
    private var cpuProcesses:some View {
        let list=(monitor.current?.processes ?? []).sorted{($0.cpu ?? -1)>($1.cpu ?? -1)}
        return Surface{VStack(alignment:.leading,spacing:9){
            HStack{Text(tr("Процессы","Processes")).font(.system(size:13,weight:.semibold));Spacer();Text("CPU").font(.system(size:10)).foregroundStyle(.secondary)}
            if list.isEmpty {Text(tr("Ожидаем данные процессов…","Waiting for process data…")).font(.caption).foregroundStyle(.secondary)}
            ForEach(list.prefix(12)){p in
                VStack(spacing:4){HStack{ProcessIcon(pid:p.pid,start:p.processStart);Text(p.name).lineLimit(1).truncationMode(.middle);Spacer(minLength:10);Text(Format.percent(p.cpu)).monospacedDigit()}.font(.system(size:11));GeometryReader{g in ZStack(alignment:.leading){Capsule().fill(Color.primary.opacity(0.06));if let v=p.cpu,v.isFinite,v>=0 {Capsule().fill(ink.tint(.cpu).opacity(0.7)).frame(width:g.size.width*CGFloat(min(1,v/100)))}}}.frame(height:3)}
            }
            Text(tr("100% процесса соответствует одному логическому процессору; при работе на нескольких значение может быть выше.","100% process CPU equals one logical processor; a multicore process can exceed 100%.")).font(.system(size:11)).foregroundStyle(ink.label)
        }}
    }
    private var memory:some View {
        VStack(spacing:12){
            if let m=monitor.current?.memory {
                HStack(spacing:8){MetricTile(title:tr("Используется","In use"),value:Format.memory(m.used),icon:"memorychip",color:ink.violet);MetricTile(title:tr("Всего RAM","Physical memory"),value:Format.memory(m.total),icon:"square.stack.3d.up",color:ink.violet)}
                Surface{VStack(alignment:.leading,spacing:12){
                    Text(tr("Состав и давление","Memory details & pressure")).font(.system(size:13,weight:.semibold))
                    MetricBar(title:tr("Используется","In use"),value:Format.memory(m.used)+" / "+Format.memory(m.total),fraction:m.total>0 ? Double(m.used)/Double(m.total):nil,color:ink.violet)
                    row(tr("Давление памяти","Memory pressure"),Format.pressure(m.pressure))
                    row(tr("Сжато в памяти","Compressed footprint"),Format.memory(m.compressed))
                    row(tr("До сжатия","Before compression"),Format.memory(m.uncompressed))
                    row(tr("Степень сжатия","Compression ratio"),m.compressed>0 ? Format.number(Double(m.uncompressed)/Double(m.compressed))+"×":"—")
                    row(tr("Закреплено системой","Wired"),Format.memory(m.wired))
                    row(tr("Кеш файлов","Cached files"),Format.memory(m.cached))
                    row("Swap",m.swap.map(Format.memory) ?? "—")
                }}
            } else {Surface{Text(tr("Ожидаем данные памяти…","Waiting for memory data…")).font(.caption).foregroundStyle(.secondary)}}
            processList(.memory).monitorList(monitor,.memory)
        }
    }
    private var disks:some View {
        VStack(spacing:12){
            PhysicalDisksView(disks:monitor.current?.disks ?? [],names:monitor.diskVolumeNames,mode:$fields.diskMode)
            Surface {
                VStack(alignment:.leading,spacing:13) {
                    Text(tr("Свободное место","Free space")).font(.system(size:14,weight:.semibold))
                    if monitor.details.volumes.isEmpty {
                        Text(tr("Тома пока не обнаружены","No volumes available yet")).font(.caption).foregroundStyle(ink.label)
                    }
                    ForEach(monitor.details.volumes) { v in
                        VStack(spacing:7) {
                            HStack(spacing:8) {
                                Image(systemName:v.internalDisk ? "internaldrive.fill":"externaldrive.fill")
                                    .foregroundStyle(ink.tint(.disks))
                                Text(v.name).font(.system(size:12,weight:.medium)).lineLimit(1).truncationMode(.middle).help(v.name)
                                Spacer(minLength:4)
                                Text(Format.size(v.free)).font(.system(size:14,weight:.semibold,design:.rounded))
                                Text(tr("из ","of ")+Format.size(v.total)).font(.system(size:11)).foregroundStyle(ink.label)
                            }.monospacedDigit()
                            PulseBar(fraction:v.total>0 ? Double(v.free)/Double(v.total):nil,colors:ink.ramp(.disks))
                        }.accessibilityElement(children:.combine)
                    }
                    Text(tr("Тома одного контейнера APFS делят свободное место.","APFS volumes share container free space."))
                        .font(.system(size:11)).foregroundStyle(ink.label)
                }
            }
            let smart=monitor.details.smart.filter{$0.key.hasSuffix("PercentageUsed") || $0.key.hasSuffix("TemperatureC") || $0.key.hasSuffix("CriticalWarning")}
            if !smart.isEmpty {Surface{VStack(alignment:.leading,spacing:9){Text("SMART").font(.system(size:13,weight:.semibold));ForEach(smart,id:\.key){f in row(smartTitle(f),smartValue(f))}}}}
            ataSmart
            Text(tr("SMART доступен только если его передает накопитель и USB-мост. Отсутствие данных не означает исправность.","SMART availability depends on the drive and USB bridge. Missing data does not mean healthy.")).font(.system(size:11)).foregroundStyle(ink.label)
            processList(.disks).monitorList(monitor,.disks)
        }
    }
    @ViewBuilder private var ataSmart: some View {
        let disks = (monitor.current?.disks ?? []).filter { disk in
            disk.registryID != nil && !monitor.details.smart.contains { $0.key.hasPrefix("NVMe." + disk.name + ".") }
        }
        if !disks.isEmpty {
            Surface {
                VStack(alignment: .leading, spacing: 10) {
                    Text("ATA SMART").font(.system(size: 12, weight: .semibold))
                    Text(tr("Проверка по запросу. Спящий диск может проснуться.",
                            "Checked on request. A sleeping drive may wake up."))
                        .font(.system(size:11)).foregroundStyle(ink.label)
                    ForEach(disks) { disk in
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                let names = monitor.diskVolumeNames[disk.name] ?? []
                                Text((names + [disk.name]).joined(separator: " · ")).font(.caption.bold())
                                Spacer()
                                Button(tr("Проверить", "Check")) { monitor.refreshATA(for: disk) }
                                    .disabled(monitor.ataRequest != nil || monitor.paused || monitor.suspended)
                            }
                            if let id = disk.registryID {
                                if monitor.ataRequest == id {
                                    ProgressView().controlSize(.small)
                                } else if let snapshot = monitor.ataSnapshots[id] {
                                    ataReading(snapshot)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func ataReading(_ snapshot: ATASnapshot) -> some View {
        if let health = snapshot.health {
            let status = health.thresholdExceeded.map {
                $0 ? tr("Превышен порог", "Threshold exceeded") : tr("Порог не превышен", "Threshold not exceeded")
            } ?? tr("Нет данных", "Unavailable")
            row(tr("Состояние SMART", "SMART status"), status)
            if let values = health.attributes {
                if let temperature = values.temperature {
                    row(tr("Температура", "Temperature"), "\(temperature) °C")
                }
                if let hours = values.powerOnHours {
                    row(tr("Наработка, ч", "Power-on hours"), hours.formatted())
                }
                if let count = values.reallocatedSectors {
                    row(tr("Переназначенные секторы", "Reallocated sectors"), count.formatted())
                }
                if let count = values.pendingSectors {
                    row(tr("Секторы в ожидании переназначения", "Pending sectors"), count.formatted())
                }
                if let count = values.offlineUncorrectable {
                    row(tr("Неисправимые секторы", "Uncorrectable sectors"), count.formatted())
                }
            }
        } else {
            Text(tr("ATA SMART недоступен через это подключение.", "ATA SMART unavailable over this connection."))
                .font(.caption).foregroundStyle(.secondary)
        }
        Text(snapshot.date.formatted(date: .omitted, time: .standard))
            .font(.system(size:11)).foregroundStyle(ink.label)
    }

    private func smartTitle(_ f:HardwareField)->String {
        let disk=f.key.split(separator:".").dropFirst().first.map(String.init) ?? "SSD"
        let label=f.key.hasSuffix("PercentageUsed") ? tr("Износ SSD","SSD endurance used"):f.key.hasSuffix("TemperatureC") ? tr("Температура SSD","SSD temperature"):tr("Состояние SMART","SMART status")
        return label+" · "+disk
    }
    private func smartValue(_ f:HardwareField)->String{if f.key.hasSuffix("PercentageUsed"){return f.value+tr("% ресурса использовано","% endurance used")};if f.key.hasSuffix("TemperatureC"){return Format.number(Double(f.value))+" °C"};return f.value=="0" ? tr("Нет предупреждений","No critical warnings"):f.value}
    private var internetInterfaceLabel: String {
        let title = tr("Основное подключение", "Main connection")
        return monitor.current?.internetInterface.map { title + " · " + $0 } ?? title
    }
    private var network:some View {
        VStack(spacing:12){
            if monitor.interface == "auto" {
                LinkComparisonView(monitor:monitor)
            } else {
                Text(tr("Здесь показан выбранный адаптер. В сводке остаётся основное подключение.","This graph follows the selected adapter. Overview still shows the main link."))
                    .font(.system(size:11.5)).foregroundStyle(ink.label).fixedSize(horizontal:false,vertical:true)
            }
            if let link=monitor.selectedNetwork {
                Surface {
                    VStack(alignment:.leading,spacing:10) {
                        HStack {
                            Text(tr("Трафик за сеанс","Session traffic")).font(.system(size:14,weight:.semibold))
                            Spacer()
                            Text(link.name).font(.system(size:12,design:.monospaced)).foregroundStyle(ink.label)
                        }
                        TransferTable(first:tr("Получено","Received"),second:tr("Отправлено","Sent"),
                                      incoming:Format.transferred(link.volume?.incoming),outgoing:Format.transferred(link.volume?.outgoing))
                        Text(tr("По этому адаптеру с начала наблюдения. Пауза, сон и переподключение сбрасывают счётчик.","On this adapter since observation began. Pause, sleep and reconnect reset the count."))
                            .font(.system(size:11)).foregroundStyle(ink.label).fixedSize(horizontal:false,vertical:true)
                    }
                }
            }
            Surface {
                VStack(alignment:.leading,spacing:9) {
                    HStack {
                        Text(tr("Внешний IP","Public IP")).font(.system(size:14,weight:.semibold))
                        Spacer()
                        if let address=monitor.publicAddress {
                            Text(tr("Проверен ","Checked ")+address.checked.formatted(date:.omitted,time:.shortened))
                                .font(.system(size:11)).foregroundStyle(ink.label)
                        }
                        ToolButton(icon:"arrow.clockwise",label:tr("Обновить внешний IP","Refresh public IP")) {
                            monitor.refreshPublicAddress()
                        }.disabled(monitor.publicAddressLoading)
                    }
                    if let address=monitor.publicAddress {
                        HStack {
                            Text(address.flag+"  "+address.ip).font(.system(size:16,weight:.medium,design:.monospaced))
                                .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                            Spacer(minLength:0)
                            CopyIPAddressButton(address:address.ip)
                        }
                    }
                    if !monitor.publicAddressStatus.isEmpty {
                        Text(monitor.publicAddressStatus).font(.caption).foregroundStyle(ink.label)
                    }
                    Text(tr("Страна выхода в интернет с учётом VPN. Проверка через ipwho.is при открытом меню, кеш на 15 минут.","Exit country including VPN. Checked via ipwho.is while open, cached for 15 minutes."))
                        .font(.system(size:11)).foregroundStyle(ink.label).fixedSize(horizontal:false,vertical:true)
                    if let name=monitor.selectedNetwork?.name,let ips=monitor.details.addresses[name],!ips.isEmpty {
                        Divider()
                        Text(tr("Локальные адреса · ","Local addresses · ")+name).font(.system(size:12,weight:.medium))
                        ForEach(ips,id:\.self) { ip in
                            HStack(spacing:8) {
                                row(ip.contains(":") ? "IPv6":"IPv4",ip)
                                CopyIPAddressButton(address:ip)
                            }
                        }
                    }
                }
            }
            if let wifi=monitor.details.wifi {Surface{VStack(alignment:.leading,spacing:9){
                Label("Wi‑Fi · "+wifi.interface,systemImage:"wifi").font(.system(size:13,weight:.semibold)).foregroundStyle(ink.down)
                row(tr("Имя сети","Network name"),wifi.ssid ?? "—")
                row("BSSID",wifi.bssid ?? "—")
                row(tr("Канал / диапазон","Channel / band"),(wifi.channel.map{String($0)} ?? "—")+" / "+(wifi.band ?? "—"))
                row(tr("Ширина канала","Channel width"),wifi.widthMHz.map{"\($0) MHz"} ?? "—")
                row(tr("Сигнал / шум","Signal / noise"),(wifi.rssi.map{"\($0) dBm"} ?? "—")+" / "+(wifi.noise.map{"\($0) dBm"} ?? "—"))
                row(tr("Скорость соединения Wi‑Fi","Wi‑Fi link rate"),wifi.transmitMbps.map{Format.number($0)+" "+tr("Мбит/с","Mbps")} ?? "—")
                Text(tr("Скорость Wi‑Fi не равна скорости интернета. Имя сети и BSSID могут требовать разрешения геолокации macOS. MacPulse не запрашивает координаты и не сохраняет их.","Wi-Fi link rate is not internet throughput. SSID and BSSID may require macOS location permission. MacPulse does not request or save coordinates.")).font(.system(size:11)).foregroundStyle(ink.label).fixedSize(horizontal:false,vertical:true)
                if wifi.ssid == nil || wifi.bssid == nil {
                    Button(tr("Разрешить имя сети и BSSID…","Allow Wi-Fi name and BSSID…")){wifiPermission.request()}.disabled(wifiPermission.state == .requesting)
                    if wifiPermission.state == .denied {Text(tr("Доступ запрещён. Измени его в настройках macOS: Конфиденциальность и безопасность → Службы геолокации.","Access denied. Change it in macOS System Settings: Privacy & Security → Location Services.")).font(.system(size:11)).foregroundStyle(ink.label).fixedSize(horizontal:false,vertical:true)}
                    if wifiPermission.state == .authorized {Text(tr("Разрешение получено. Данные появятся при следующем обновлении, если macOS их отдаст.","Permission granted. Values appear on refresh if macOS provides them.")).font(.system(size:11)).foregroundStyle(ink.label).fixedSize(horizontal:false,vertical:true)}
                }
            }}}
            Surface {
                VStack(alignment:.leading,spacing:10) {
                    HStack {
                        Text(tr("Приложения в сети","Network applications")).font(.system(size:13,weight:.semibold))
                        Spacer()
                        Text("↓ / ↑").font(.system(size:10)).foregroundStyle(.secondary)
                    }
                    ForEach(monitor.network.prefix(12)) { p in
                        HStack(spacing:8) {
                            ProcessIcon(pid:p.pid,start:p.processStart)
                            Text(p.name).font(.system(size:11,weight:.medium)).lineLimit(1)
                            Spacer(minLength:4)
                            Text("↓ "+Format.rate(p.download)).foregroundStyle(ink.down)
                            Text("↑ "+Format.rate(p.upload)).foregroundStyle(ink.up)
                        }.font(.system(size:10)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                        Divider()
                    }
                    if monitor.network.isEmpty {
                        Text(monitor.networkStatus.isEmpty ? tr("Измеряем скорость…","Measuring rates…"):monitor.networkStatus)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(tr("Замер раз в 5 секунд, пока виден список. Учитываются все внешние интерфейсы, поэтому сумма может отличаться от графика.","Sampled every 5 seconds while this list is visible. All external interfaces are included, so the total may differ from the chart."))
                        .font(.system(size:11)).foregroundStyle(ink.label).fixedSize(horizontal:false,vertical:true)
                }
            }
            .monitorList(monitor,.network)
        }
    }
    private var sensors:some View {
        VStack(alignment:.leading,spacing:12){
            sensorTabs
            if fields.sensorTab==0 {
                Surface{VStack(alignment:.leading,spacing:10){
                    HStack{Text(tr("Основные показатели","Key readings")).font(.system(size:13,weight:.semibold));Spacer();Image(systemName:"thermometer.medium").foregroundStyle(ink.tint(.sensors))}
                    ForEach(SensorGuide.compact(monitor.details)){s in SensorLine(reading:s)}
                }}
                let extra=SensorGuide.readings(monitor.details).filter{!["ane","battery","cpu-e","cpu-p"].contains($0.id) && $0.unit != "rpm"}
                if !extra.isEmpty{Surface{VStack(alignment:.leading,spacing:10){Text(tr("Другие температуры","More temperatures")).font(.system(size:13,weight:.semibold));ForEach(extra){s in SensorLine(reading:s)}}}}
                Text(tr("Наведи курсор на значение, чтобы увидеть источник. Для групп показано среднее. Полосы обозначают величину показания. MacPulse не управляет вентилятором.","Hover a reading to see its source. CPU, ANE, SoC and power groups show the average of available probes. Bars show a scale, not a health verdict. Fan control is not changed.")).font(.system(size:11)).foregroundStyle(ink.label)
            } else {
                TextField(tr("Название, код или назначение","Name, code or purpose"),text:$fields.sensorFilter).textFieldStyle(.roundedBorder)
                if fields.sensorTab==2 {
                    Text(tr("Как составлена сводка","How the overview is calculated")).font(.subheadline.bold())
                    ForEach(SensorGuide.readings(monitor.details).filter{matches($0.title+" "+$0.sources.joined(separator:" ")+" "+$0.explanation)}){s in
                        Surface{VStack(alignment:.leading,spacing:6){Text(s.title).font(.caption.bold());Text(s.explanation).font(.caption);Text(s.sources.isEmpty ? tr("Источник пока недоступен","Source currently unavailable"):s.sources.joined(separator:" · ")).font(.system(size:9,design:.monospaced)).foregroundStyle(.secondary).textSelection(.enabled)}}
                    }
                    Text(tr("Аппаратные датчики","Hardware probes")).font(.subheadline.bold())
                }
                Text(tr("Известные назначения сверены с именами Apple HID и справочником Stats (MIT). Неизвестные коды отмечены явно. Нумерация датчиков не означает нумерацию ядер.","Known mappings follow Apple HID names and the Stats reference (MIT). Unknown codes are identified explicitly. Probe indices do not identify CPU cores.")).font(.system(size:11)).foregroundStyle(ink.label)
                ForEach(["°C","rpm","W","V","A"],id:\.self){unit in
                    let list=monitor.details.sensors.filter{$0.unit==unit && matches($0.name+" "+$0.id+" "+SensorGuide.description($0))}
                    if !list.isEmpty {
                        Surface {
                            LazyVStack(alignment:.leading,spacing:10){
                                Text(unitTitle(unit)).font(.caption.bold()).foregroundStyle(ink.down)
                                ForEach(list){s in rawSensor(s)}
                            }
                        }
                    }
                }
                if !fields.sensorFilter.isEmpty && !monitor.details.sensors.contains(where:{matches($0.name+" "+$0.id+" "+SensorGuide.description($0))}){Text(tr("Аппаратных совпадений нет","No hardware matches")).font(.caption).foregroundStyle(.secondary)}
            }
        }
    }
    private var sensorTabs:some View {
        PulsePicker(labels:[tr("Главное","Overview"),tr("Все датчики","All sensors"),tr("Справочник","Guide")],
                    index:$fields.sensorTab,title:tr("Режим датчиков","Sensor mode"))
            .onChange(of:fields.sensorTab) { _,tab in monitor.setFullSensors(tab != 0) }
    }
    private func rawSensor(_ s:Sensor)->some View {
        VStack(alignment:.leading,spacing:4){
            HStack{
                VStack(alignment:.leading,spacing:2){Text(s.name).font(.caption);Text(s.id).font(.system(size:9,design:.monospaced)).foregroundStyle(.secondary)}
                Spacer();Text(Format.number(s.value)+" "+s.unit).font(.caption).monospacedDigit()
            }.help(SensorGuide.description(s))
            if fields.sensorTab==2{Text(SensorGuide.description(s)).font(.system(size:11)).foregroundStyle(ink.label)}
        }
    }
    private func matches(_ value:String)->Bool{fields.sensorFilter.isEmpty || value.localizedCaseInsensitiveContains(fields.sensorFilter)}
    private func unitTitle(_ unit:String)->String{switch unit{case "°C":return tr("Температура","Temperature");case "rpm":return tr("Вентиляторы · только чтение","Fans · read only");case "W":return tr("Мощность","Power");case "V":return tr("Напряжение","Voltage");default:return tr("Ток","Current")}}
    private var battery:some View {
        VStack(spacing:12){if let b=monitor.details.battery{
            Surface(tint:ink.green) {
                HStack(spacing:17) {
                    PulseDial(section:.battery,percent:b.percent,caption:tr("Заряд","Charge"))
                    VStack(alignment:.leading,spacing:5) {
                        Label(b.status,systemImage:b.charging ? "bolt.fill":"battery.75percent")
                            .font(.system(size:13,weight:.semibold)).foregroundStyle(ink.green)
                        if !b.fullCharge && (!b.external || b.charging) {
                            Text(b.minutes.map{Format.duration($0*60)} ?? "—")
                                .font(.system(size:24,weight:.semibold,design:.rounded)).monospacedDigit()
                            Text(b.charging ? tr("До полной зарядки","Until fully charged"):tr("Осталось по оценке macOS","Remaining, estimated by macOS"))
                                .font(.system(size:11.5)).foregroundStyle(ink.label)
                        } else {
                            Text(tr("Питание от адаптера","Power adapter connected")).font(.system(size:12)).foregroundStyle(ink.label)
                        }
                    }
                    Spacer(minLength:0)
                }
            }
            if let session = monitor.batterySession {
                let durations = session.durations(at: .now())
                Surface {
                    VStack(alignment: .leading, spacing: 10) {
                        row(tr("На батарее всего", "Total on battery"), Format.duration(durations.total))
                            .help(tr("Включая время сна Mac", "Includes time Mac spent asleep"))
                        row(tr("Работа без сна", "Awake on battery"), Format.duration(durations.awake))
                            .help(tr("Время, пока Mac не спал", "Time Mac was awake"))
                        if session.partial {
                            Text(tr("С начала наблюдения", "Since tracking began"))
                                .font(.system(size:11)).foregroundStyle(ink.label)
                        }
                    }
                }
            }
            HStack(spacing:8){MetricTile(title:tr("Состояние","Health"),value:Format.percent(b.health),icon:"heart.fill",color:ink.green);MetricTile(title:tr("Циклы","Cycles"),value:Format.number(b.cycles,0),icon:"arrow.triangle.2.circlepath",color:ink.green);MetricTile(title:tr("Температура","Temperature"),value:b.temperature.map{Format.number($0)+" °C"} ?? "—",icon:"thermometer.medium",color:ink.up)}
            Surface{VStack(alignment:.leading,spacing:10){Text(tr("Подробнее о батарее","Battery details")).font(.system(size:13,weight:.semibold));row(tr("Осталось от исходной ёмкости","Health · relative to design"),Format.percent(b.health));row(tr("Ёмкость / заводская","Full / design capacity"),Format.number(b.full,0)+" / "+Format.number(b.design,0)+" mAh");row(tr("Мощность батареи","Battery power"),b.watts.map{Format.number($0)+" W"} ?? "—");row(tr("Состояние macOS","macOS condition"),b.condition=="Good" ? tr("Нормальное","Normal"):b.condition)}}
            Text(tr("Время оценивает macOS. Ёмкость сообщает контроллер. Плюс означает зарядку, минус — разряд.","Time remaining is a macOS estimate and may be unavailable. Capacity comes from the controller. Signed battery power: charge / discharge.")).font(.system(size:11)).foregroundStyle(ink.label)
            processList(.battery).monitorList(monitor,.battery)
        }else{Surface{Text(tr("Встроенная батарея не обнаружена","No internal battery found")).font(.caption).foregroundStyle(.secondary)}}}
    }
    private func processList(_ mode:MonitorSection)->some View {
        let all=monitor.current?.processes ?? []
        let energyAvailable=mode == .battery && all.contains{$0.energyWatts != nil}
        func score(_ p:LiveProcess)->Double? {
            if energyAvailable{return p.energyWatts}
            if mode == .memory{return Double(p.memory)}
            if mode == .disks{return p.read == nil && p.write == nil ? nil : (p.read ?? 0)+(p.write ?? 0)}
            return p.cpu
        }
        let list=all.sorted{(score($0) ?? -1)>(score($1) ?? -1)}
        let peak=max(1,list.first.flatMap(score) ?? 1)
        let tint=ink.tint(mode)
        return Surface{VStack(alignment:.leading,spacing:10){
            HStack{Text(energyAvailable ? tr("Энергия процессов · CPU","Process energy · CPU"):mode == .battery ? tr("Нагрузка приложений · CPU","Application activity · CPU"):tr("Процессы","Processes")).font(.system(size:13,weight:.semibold));Spacer();Text(mode == .memory ? tr("Память","Memory"):mode == .disks ? "↓ / ↑":energyAvailable ? "W":"CPU").font(.system(size:10)).foregroundStyle(.secondary)}
            if list.isEmpty{Text(tr("Ожидаем данные процессов…","Waiting for process data…")).font(.caption).foregroundStyle(.secondary)}
            ForEach(list.prefix(12)){p in
                VStack(spacing:4){
                    HStack{ProcessIcon(pid:p.pid,start:p.processStart);Text(p.name).lineLimit(1).truncationMode(.middle);Spacer(minLength:8);Text(energyAvailable ? p.energyWatts.map{Format.number($0,3)+" W"} ?? "—":mode == .memory ? Format.memory(p.memory):mode == .disks ? "↓ "+Format.rate(p.write)+"  ↑ "+Format.rate(p.read):Format.percent(p.cpu)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)}.font(.system(size:11))
                    GeometryReader{g in ZStack(alignment:.leading){Capsule().fill(Color.primary.opacity(0.06));if let v=score(p),v.isFinite,v>=0{Capsule().fill(tint.opacity(0.7)).frame(width:g.size.width*CGFloat(min(1,v/peak)))}}}.frame(height:3)
                }
            }
            Text(energyAvailable ? tr("Оценка macOS для CPU процесса. Не включает весь расход GPU, экрана и сети; это не доля общего разряда батареи.","macOS estimate for process CPU energy. It excludes total GPU, display and network power; it is not a share of battery drain."):mode == .battery ? tr("CPU помогает найти активные приложения, но не измеряет их расход батареи. Отдельная оценка энергии пока недоступна.","CPU identifies active apps; it does not measure their battery use. Per-app energy estimate is not available yet."):tr("Доступные процессы, включая помощники приложений. Длина полосы относительно самого активного процесса.","Available processes, including app helpers. Bars are relative to the most active process.")).font(.system(size:11)).foregroundStyle(ink.label)
        }}
    }
    private func row(_ title:String,_ value:String)->some View {HStack(alignment:.firstTextBaseline,spacing:12){Text(title).foregroundStyle(ink.label).lineLimit(2);Spacer(minLength:8);Text(value).fixedSize(horizontal:false,vertical:true).multilineTextAlignment(.trailing).monospacedDigit().textSelection(.enabled).fontWeight(.medium)}.font(.system(size:12))}
}

struct SensorLine:View {
    let reading:SensorReading
    var compact=false
    @Environment(\.colorScheme) var scheme
    private var ink:PulseInk { PulseInk(scheme) }
    var body:some View {
        HStack(spacing:7){
            VStack(alignment:.leading,spacing:2){Text(reading.title).lineLimit(1);if reading.unit=="rpm"{Text(reading.fanState).font(.system(size:9)).foregroundStyle(.secondary)}}
            Spacer(minLength:2)
            Text(reading.text).monospacedDigit().foregroundStyle(reading.value==nil ? .secondary:.primary)
            if !compact {PulseBar(fraction:reading.value.map{$0/(reading.unit=="rpm" ? 6000:100)},colors:reading.unit=="rpm" ? ink.ramp(.battery):ink.ramp(.sensors)).frame(width:58)}
        }.font(.system(size:compact ? 11:12)).help(reading.explanation+"\n"+reading.sources.joined(separator:" · ")).accessibilityElement(children:.combine)
    }
}
