import SwiftUI

/// Local-only walkthrough. Its examples never invoke the vehicle service.
struct DIYGuideView: View {
    @Environment(\.appAccent) private var themeAccent
    static let completedKey = "chery.diyGuide.completed.v1"
    @AppStorage(Self.completedKey) private var completed = false
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    private let steps: [(icon: String, title: String, body: String, tip: String)] = [
        ("square.grid.3x3", "整个首页也能自由搭建", "在首页布局菜单选择“自定义首页”，点“编辑主页”进入独立编辑器。底部添加组件，点卡片调整，长按拖动排序。组件支持宽度、高度、外观、车况标签及条件样式；编辑后点保存，取消会放弃本次布局调整。", "重要告警保留在画布外。原 DIY 功能区和车控参数独立保存，取消主页编辑不会撤销车控参数修改。"),
        ("rectangle.2.swap", "选择你喜欢的首页", "首页可随时切换原版布局与 DIY 布局。DIY 的按钮和布局按车辆分别保存，切换车辆时会读取对应配置。", "切换布局只改变界面，不会发送车控指令。"),
        ("square.grid.2x2", "添加自己的常用功能", "点“自定义 → 添加功能”，按分类选择操作，再设置名称、参数和大小。也可以从首页“完整功能”进入。分类显示开关只改变功能库的展示。", "功能取决于车型、账号权限和所选车辆服务。"),
        ("arrow.triangle.2.circlepath", "按钮会跟着车况变化", "锁车、空调、发动机和开关窗卡片可根据最近车况切换下一步操作。例如已锁车时，点按将解锁。自定义名称保持不变，说明文字会标明实际操作。", "编辑单张卡片，可关闭“根据车况切换操作”。状态未知时保留原操作；通风、尾门等不会凭空猜测反向操作。"),
        ("hand.draw", "拖到喜欢的位置和大小", "进入“自定义”，长按卡片中部拖动排序，拖动角落手柄改变宽高。尺寸按细网格吸附，松手保存，不受统一列数限制。", "编辑画布不会触发车控。辅助功能大字号可能采用单列显示。"),
        ("rectangle.3.group", "留白与外观，也由你决定", "开启“自动补位”会紧凑排列；关闭后可拖到指定空白位置，保留留白，碰到的卡片会局部让位。外观与密度里的间距、圆角、字号等会实时更新。", "卡片大小和空白位置可以分别调整，不需要重新添加功能。"),
        ("checkmark.bubble", "看清下一步，再确认操作", "点按操作卡片后，先看确认弹窗里的真实指令。若车况变化导致操作反转，会要求重新确认。QQ 预约充电卡片只打开设置页，确认替换后才修改预约。", "车况是最近一次云端快照。查询回执或刷新后再判断结果；本引导的示例不发送任何车辆指令。")
    ]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text("第 \(page + 1) / \(steps.count) 步").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Text("DIY 使用引导").font(.subheadline.weight(.medium))
                }
                ProgressView(value: Double(page + 1), total: Double(steps.count)).tint(themeAccent)
                Image(systemName: steps[page].icon)
                    .font(.system(size: 52, weight: .light)).foregroundStyle(themeAccent)
                    .frame(maxWidth: .infinity).padding(.vertical, 22).accessibilityHidden(true)
                Text(steps[page].title).font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(steps[page].body).font(.body).lineSpacing(6).fixedSize(horizontal: false, vertical: true)
                if page == 2 {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("已锁车", systemImage: "lock.fill").font(.headline)
                        Text("点按解锁").font(.subheadline)
                        Text("示例卡片 · 不可执行").font(.caption).foregroundStyle(.secondary)
                    }.foregroundStyle(themeAccent).padding(20).frame(maxWidth: .infinity, alignment: .leading)
                        .background(themeAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 18))
                }
                Label(steps[page].tip, systemImage: "info.circle")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if page > 0 { Button("上一步") { page -= 1 } }
                    Spacer()
                    Button(page == steps.count - 1 ? "开始使用" : "下一步") {
                        if page == steps.count - 1 { finish() } else { page += 1 }
                    }.buttonStyle(.borderedProminent).tint(themeAccent).foregroundStyle(themeAccent.legibleForeground)
                }.padding(.top, 8)
                Text("以后可从“我的功能”旁的问号，或“设置 → 使用帮助”重新打开。")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(24)
        }
        .navigationTitle("DIY 使用引导").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("跳过 / 关闭", action: finish) } }
        .interactiveDismissDisabled()
    }
    private func finish() { completed = true; dismiss() }
}
