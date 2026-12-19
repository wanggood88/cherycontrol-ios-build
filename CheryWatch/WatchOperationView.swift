import SwiftUI

struct WatchConfirmView: View {
    var proposal: WatchConfirmation
    var confirm: () -> Void
    var cancel: () -> Void
    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: proposal.button.icon).watchFont(19, weight: .medium)
                        .foregroundStyle(WatchDesign.mint).frame(width: 34, height: 34)
                        .background(WatchDesign.mint.opacity(0.12), in: Circle())
                    Text(proposal.button.title).watchFont(19, weight: .semibold, design: .rounded)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Text(proposal.vehicleName + " · " + proposal.suffix).watchFont(12).foregroundStyle(WatchDesign.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(proposal.vehicleName + "，车辆尾号" + proposal.suffix)
                if proposal.button.id == "airOn" {
                    Text(proposal.notice).watchFont(15, weight: .medium, design: .rounded).foregroundStyle(WatchDesign.mint)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("请确认周围环境适合操作").watchFont(10).foregroundStyle(WatchDesign.secondary).frame(maxWidth: .infinity, alignment: .leading)
                WatchPrimaryButton(title: "确认发送", icon: "arrow.up") { confirm() }
                    .accessibilityLabel("确认对尾号" + proposal.suffix + "的车辆" + proposal.button.title)
                Button("取消", role: .cancel, action: cancel).watchFont(13).foregroundStyle(WatchDesign.secondary)
                    .frame(maxWidth: .infinity, minHeight: 40).buttonStyle(.plain)
            }.padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 10)
        }.background(Color.black)
    }
}

struct WatchOperationView: View {
    @EnvironmentObject var model: WatchModel
    var acknowledge: () -> Void
    var close: () -> Void
    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let feedback = model.feedback {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle().fill(feedback.kind.color.opacity(0.12))
                            if feedback.kind == .sending { ProgressView().tint(WatchDesign.mint).controlSize(.small) }
                            else { Image(systemName: feedback.kind.icon).watchFont(19, weight: .medium).foregroundStyle(feedback.kind.color) }
                        }.frame(width: 36, height: 36)
                        Text(feedback.kind.title).watchFont(19, weight: .semibold, design: .rounded)
                            .accessibilityAddTraits(.updatesFrequently)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                    if !feedback.action.isEmpty {
                        Text(feedback.action + " · " + feedback.suffix).watchFont(12).foregroundStyle(WatchDesign.secondary)
                    }
                    if feedback.kind == .pending {
                        WatchPrimaryButton(title: model.busy ? "正在查询…" : "查询原回执", icon: "arrow.clockwise") { model.receipt() }.disabled(model.busy)
                    }
                    Text(feedback.message).watchFont(12).foregroundStyle(WatchDesign.secondary).frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
                    if feedback.kind == .pending {
                        Button("已在手机核实结果", action: acknowledge).watchFont(11).foregroundStyle(WatchDesign.secondary)
                            .frame(maxWidth: .infinity, minHeight: 40).disabled(model.busy)
                    } else if feedback.kind == .offline {
                        WatchPrimaryButton(title: "重新连接", icon: "iphone") { model.sync() }.disabled(model.busy)
                        Text("本次操作没有发送，也不会稍后补发。").watchFont(10).foregroundStyle(WatchDesign.secondary).frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
                    } else if feedback.kind != .sending {
                        WatchPrimaryButton(title: "完成") { close() }
                    }
                    if feedback.kind == .pending || feedback.kind == .sending || feedback.kind == .offline {
                        Button(feedback.kind == .sending ? "收起，等待结果" : "返回", action: close)
                            .watchFont(13).foregroundStyle(WatchDesign.secondary).frame(maxWidth: .infinity, minHeight: 40)
                    }
                } else {
                    Image(systemName: "clock").watchFont(28).foregroundStyle(WatchDesign.amber)
                    Text("查询原指令").watchFont(19, weight: .semibold)
                    Text("原指令的结果仍待确认，请先查询回执。").watchFont(12).foregroundStyle(WatchDesign.secondary)
                    WatchPrimaryButton(title: "查询原回执") { model.receipt() }.disabled(model.busy)
                    Button("已在手机核实结果", action: acknowledge).watchFont(11).frame(minHeight: 40)
                }
            }.padding(.horizontal, 12).padding(.bottom, 10)
        }.background(Color.black)
    }
}
