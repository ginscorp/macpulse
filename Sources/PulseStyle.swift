import SwiftUI
import AppKit

// Window metrics are shared by AppKit, SwiftUI and the layout regression tests.
enum PulseLayout {
    static let overview: CGFloat = 362
    static let detail: CGFloat = 428
    static let height: CGFloat = 666
    static let radius: CGFloat = 22
    static let gap: CGFloat = 8
}

private extension Color {
    init(_ hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: 1)
    }
}

// Colours are chosen for each appearance independently. In particular neon
// graph colours on graphite need a darker ink on paper.
struct PulseInk {
    let dark: Bool
    init(_ scheme: ColorScheme) { dark = scheme == .dark }
    var base: Color { Color(dark ? 0x10141D : 0xEFF3F9) }
    var panel: Color { Color(dark ? 0x1C222F : 0xFFFFFF) }
    var text: Color { Color(dark ? 0xF5F8FF : 0x111828) }
    var label: Color { Color(dark ? 0xABB8CD : 0x53617A) }
    var faint: Color { text.opacity(dark ? 0.11 : 0.09) }
    var down: Color { Color(dark ? 0x43DDF5 : 0x006887) }
    var up: Color { Color(dark ? 0xFFB36C : 0xA14800) }
    var green: Color { Color(dark ? 0x54E4AC : 0x067655) }
    var violet: Color { Color(dark ? 0xC0A2FF : 0x6C40C5) }
    func tint(_ section: MonitorSection) -> Color {
        switch section {
        case .cpu: return Color(dark ? 0x71BAFF : 0x1F60C8)
        case .memory: return violet
        case .network: return down
        case .disks: return up
        case .sensors: return Color(dark ? 0xFF8A96 : 0xBD344B)
        case .battery: return green
        }
    }
    func ramp(_ section: MonitorSection) -> [Color] {
        switch section {
        case .cpu: return [Color(0x446CFF), Color(0x179EFB), Color(dark ? 0x5EF3FC : 0x00AFCB)]
        case .memory: return [Color(0x7654F8), Color(0xB674FF), Color(dark ? 0xFCA5F9 : 0xC753AC)]
        case .battery: return [Color(0x0CBA92), Color(dark ? 0x9CEF92 : 0x47BA55)]
        default: return [tint(section).opacity(0.75),tint(section)]
        }
    }
}

struct PanelPaper: View {
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceTransparency) private var solid
    var accent: MonitorSection = .cpu
    var body: some View {
        let ink = PulseInk(scheme)
        let shape = RoundedRectangle(cornerRadius: PulseLayout.radius, style: .continuous)
        ZStack {
            ink.base
            if !solid {
                RadialGradient(colors: [ink.tint(accent).opacity(scheme == .dark ? 0.15 : 0.11), .clear],
                               center: UnitPoint(x: 0.14, y: -0.07), startRadius: 2, endRadius: 308)
                RadialGradient(colors: [ink.violet.opacity(0.09), .clear], center: .topTrailing, startRadius: 0, endRadius: 235)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(ink.text.opacity(0.16), lineWidth: 0.65))
        .allowsHitTesting(false)
    }
}

struct PanelPlate: View {
    @Environment(\.colorScheme) var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    var tint: Color? = nil
    var selected = false
    var body: some View {
        let ink=PulseInk(scheme)
        let shape=RoundedRectangle(cornerRadius: 15, style: .continuous)
        let high=contrast == .increased
        shape.fill(ink.panel)
            .overlay {
                if let tint {
                    shape.fill(LinearGradient(colors: [tint.opacity(selected ? 0.17 : (ink.dark ? 0.085 : 0.055)),
                                                       tint.opacity(selected ? 0.065 : 0)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .overlay(shape.strokeBorder(selected ? (tint ?? ink.text).opacity(0.82)
                                      : ink.text.opacity(high ? 0.32 : (ink.dark ? 0.10 : 0.085)),
                                        lineWidth: selected || high ? 1.15 : 0.6))
    }
}

struct Surface<Content: View>: View {
    var tint: Color? = nil
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(15).frame(maxWidth: .infinity, alignment: .leading).background(PanelPlate(tint: tint))
    }
}

struct PulseMark: View {
    var body: some View {
        Canvas { context,size in
            let r=size.width/2
            let line=StrokeStyle(lineWidth: r*0.155,lineCap:.round,lineJoin:.round)
            var path=Path()
            path.addArc(center: CGPoint(x:r,y:r), radius:r*0.87, startAngle:.degrees(18), endAngle:.degrees(342), clockwise:false)
            path.move(to:CGPoint(x:0.14*r,y:1.04*r))
            for (x,y) in [(0.56,1.04),(0.76,0.69),(0.98,1.51),(1.21,0.44),(1.42,1.04),(1.87,1.04)] {
                path.addLine(to:CGPoint(x:x*r,y:y*r))
            }
            context.stroke(path, with:.linearGradient(Gradient(colors:[Color(0x37E0EF),Color(0x2995F5),Color(0x705DFF)]),
                                                        startPoint:.zero, endPoint:CGPoint(x:size.width,y:size.height)), style:line)
        }.frame(width:26,height:26).accessibilityHidden(true)
    }
}

struct ToolButton: View {
    let icon:String
    let label:String
    var action:()->Void
    @State private var hovered=false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let ink=PulseInk(scheme)
        Button(action: action) {
            Image(systemName:icon).font(.system(size:12, weight:.semibold)).foregroundStyle(hovered ? ink.text : ink.label)
                .frame(width:27,height:27).background(Circle().fill(ink.text.opacity(hovered ? 0.15 : 0.06)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { hovered=$0 }.accessibilityLabel(label).help(label)
    }
}

struct PulseStatus: View {
    let paused:Bool
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let ink=PulseInk(scheme)
        HStack(spacing:6) {
            Circle().fill(paused ? ink.up:ink.green).frame(width:6,height:6)
            Text(paused ? tr("Пауза","Paused") : tr("Сейчас","Live"))
                .font(.system(size:11,weight:.medium)).foregroundStyle(ink.label)
        }.accessibilityElement(children:.combine)
    }
}

struct SectionHeading: View {
    let section: MonitorSection
    var large=false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let ink=PulseInk(scheme)
        HStack(spacing:large ? 9:6) {
            Image(systemName:section.icon).font(.system(size:large ? 17:13,weight:.semibold))
                .foregroundStyle(ink.tint(section)).frame(width:large ? 21:17).accessibilityHidden(true)
            Text(section.title).font(.system(size:large ? 18:13,weight:.semibold)).lineLimit(1).foregroundStyle(ink.text)
        }
    }
}

struct PulseBar: View {
    let fraction:Double?
    let colors:[Color]
    var height:CGFloat=6
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let ink=PulseInk(scheme)
        Canvas { ctx,size in
            let bounds=CGRect(origin:.zero,size:size)
            ctx.fill(Path(roundedRect:bounds,cornerRadius:size.height/2),with:.color(ink.faint))
            if let fraction, fraction.isFinite, fraction>0, !colors.isEmpty {
                let w=size.width*CGFloat(min(fraction,1))
                ctx.fill(Path(roundedRect:CGRect(x:0,y:0,width:w,height:size.height),cornerRadius:min(size.height,w)/2),
                         with:.linearGradient(Gradient(colors:colors),startPoint:.zero,endPoint:CGPoint(x:w,y:0)))
            }
        }.frame(height:height).accessibilityHidden(true)
    }
}

struct MetricTile: View {
    let title:String,value:String,icon:String,color:Color
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:5) {
                Image(systemName:icon).foregroundStyle(color)
                Text(title).lineLimit(1).minimumScaleFactor(0.85)
            }.font(.system(size:11,weight:.medium)).foregroundStyle(.secondary)
            Text(value).font(.system(size:18,weight:.semibold,design:.rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.72)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(11)
            .background(PanelPlate(tint:color)).accessibilityElement(children:.combine)
    }
}
struct MetricBar: View {
    let title:String,value:String,fraction:Double?,color:Color
    var body:some View {
        VStack(spacing:7) {
            HStack {Text(title).foregroundStyle(.secondary);Spacer();Text(value).monospacedDigit()}.font(.system(size:12))
            PulseBar(fraction:fraction,colors:[color.opacity(0.72),color])
        }.accessibilityElement(children:.combine)
    }
}

struct PulsePicker: View {
    let labels:[String]
    @Binding var index:Int
    let title:String
    @Environment(\.colorScheme) var scheme
    var body:some View {
        let ink=PulseInk(scheme)
        HStack(spacing:1) {
            ForEach(labels.indices,id:\.self) { i in
                Button {index=i} label: {
                    Text(labels[i]).font(.system(size:11.5,weight:i==index ? .semibold:.medium))
                        .lineLimit(1).minimumScaleFactor(0.85)
                        .frame(maxWidth:.infinity,minHeight:24).contentShape(Rectangle())
                        .foregroundStyle(i==index ? ink.text:ink.label)
                        .background(i==index ? (ink.dark ? Color(0x444F62):.white):.clear,
                                    in:RoundedRectangle(cornerRadius:7,style:.continuous))
                }.buttonStyle(.plain).accessibilityAddTraits(i == index ? .isSelected:[])
            }
        }.padding(3).background(ink.text.opacity(0.075),in:RoundedRectangle(cornerRadius:10,style:.continuous))
            .accessibilityElement(children:.contain).accessibilityLabel(title)
    }
}
