import SwiftUI

/// Rear view and a separate enlarged view of the left side, both facing the user.
struct FlashDiagram: View {
    let family: FlashFamily
    let control: GuideControl
    private var pro: Bool { family == .pro }
    private var roundHead: Bool { family == .it32r || family == .mid }
    private var usb: Bool { control == .port || control == .setAndPort || control == .checkUSB }

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                if pro {
                    dial.frame(width: 57, height: 20).offset(x: 41)
                } else {
                    housing(roundHead ? 102 : 112, family.tall ? 42 : 64, roundHead ? 30 : 10)
                        .overlay(housing(76, 16, 5).offset(y: family.tall ? 7 : 17))
                    housing(70, 7, 2)
                }
                if family.tall {
                    housing(118, 141, 14).overlay {
                        VStack(spacing: 5) {
                            screen.frame(width: 96, height: 81)
                            HStack(spacing: 8) {
                                key("bolt.fill", false)
                                key("SET", false).padding(5).overlay(Circle().stroke(Theme.inkMuted, lineWidth: 3))
                                key("power", control == .power || control == .powerOff)
                            }
                        }
                    }
                } else {
                    housing(pro ? 174 : 160, 110, 15).overlay(alignment: .trailing) {
                        if !pro { dial.frame(width: 22, height: 56).offset(x: 18) }
                    }.overlay {
                        HStack(spacing: 9) {
                            screen.frame(width: pro ? 106 : 96, height: 81)
                            VStack(spacing: 5) {
                                if pro { setKey }
                                key("MENU", control == .menu)
                                if !pro { setKey }
                                key("power", control == .power || control == .powerOff)
                            }
                        }
                    }
                    .offset(x: pro ? 0 : -8)
                }
                if family.tall || pro {
                    housing(54, 8, 3)
                    housing(36, 6, 1)
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "arrow.up.left")
                    .foregroundStyle(usb ? Theme.accent : Theme.inkMuted)
                let layout = pro ? AnyLayout(HStackLayout(spacing: 9)) : AnyLayout(VStackLayout(spacing: 6))
                layout {
                    if family != .it32r {
                        Circle().stroke(Theme.inkMuted, lineWidth: 2).frame(width: 10, height: 10)
                    }
                    Capsule(style: .circular).fill(.black)
                        .frame(width: pro ? 26 : 10, height: pro ? 10 : 26)
                        .overlay(Capsule(style: .circular).stroke(usb ? Theme.accent : Theme.inkMuted, lineWidth: usb ? 3 : 1))
                }
                .frame(width: 62, height: 48)
                .background(Theme.surfaceHi, in: RoundedRectangle(cornerRadius: 8))
                Text(copyText("Left side\nUSB-C", "左侧\nUSB-C")).font(.callout.bold())
                    .foregroundStyle(usb ? Theme.accent : Theme.inkMuted)
            }
            .padding(.top, 4)
        }
        .frame(width: 198, height: 310)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityHidden(true)
    }

    private func housing(_ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .circular)
            .fill(LinearGradient(colors: [Color(white: 0.24), Theme.surfaceHi], startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .circular).stroke(Color(white: 0.42)))
            .frame(width: w, height: h)
    }

    private var dial: some View {
        Ellipse().fill(Theme.surfaceHi)
            .overlay(Ellipse().strokeBorder(Theme.inkMuted, lineWidth: 2))
            .overlay(Ellipse().strokeBorder(Color.gray, style: StrokeStyle(lineWidth: 3, dash: [1, 2])).padding(3))
    }

    private var setKey: some View { key("SET", control == .setAndPort) }

    private func key(_ name: String, _ active: Bool) -> some View {
        ZStack {
            if name == "power" && !family.tall {
                HStack(spacing: 0) {
                    Image(systemName: "bolt.fill")
                    Image(systemName: "power")
                }.font(.system(size: 10, weight: .bold))
            } else if name == "power" || name == "bolt.fill" {
                Image(systemName: name).font(.system(size: 13, weight: .bold))
            } else {
                Text(name).font(.system(size: 8, weight: .heavy))
            }
        }
        .frame(width: pro ? 38 : 27, height: pro ? 21 : 27)
        .foregroundStyle(active ? Color.black : Theme.ink)
        .background(active ? Theme.accent : Theme.surface, in: Capsule(style: .circular))
        .overlay(Capsule(style: .circular).stroke(active ? Theme.accent : Theme.inkMuted))
    }

    private var screen: some View {
        RoundedRectangle(cornerRadius: 7).fill(Color(white: 0.055))
            .overlay {
                switch control {
                case .power:
                    VStack(spacing: 5) {
                        Image(systemName: "lock.open")
                        if pro || family == .it32r {
                            Image(systemName: pro ? "arrow.right" : "arrow.up").font(.title2)
                        }
                    }
                case .powerOff:
                    Text(copyText("Power off", "关机")).foregroundStyle(Theme.inkMuted)
                case .checkUSB:
                    Image(systemName: "cable.connector").font(.title)
                case .swipe:
                    VStack {
                        Image(systemName: "arrow.right").font(.title)
                        Label(copyText("Menu", "菜单"), systemImage: "list.bullet")
                    }
                case .port where family != .mid, .menu:
                    Text(copyText("Device Info", "设备信息"))
                case .upgrade:
                    Text(copyText("Firmware\nUpgrade", "固件升级")).multilineTextAlignment(.center)
                        .padding(6).overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.accent))
                default: EmptyView()
                }
            }
            .font(.callout.bold()).foregroundStyle(Theme.accent)
    }
}
