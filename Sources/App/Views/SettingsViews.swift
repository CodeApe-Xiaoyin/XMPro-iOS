import SwiftUI
import UniformTypeIdentifiers

// MARK: - Backup Document for FileExporter

public struct XMProBackupDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.json] }
    public var data: Data

    public init(data: Data) {
        self.data = data
    }

    public init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - Settings Root ("我的")

public struct SettingsRootView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.palette) private var palette

    @State private var showAccountPicker = false
    @State private var showCookieLogin = false
    @State private var showSmsLogin = false
    @State private var showRewardDiagnostics = false

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                profileCard
                statsTray
                if let acc = vm.currentAccount {
                    quotaCard(acc)
                }
                menuGroup(title: "账号与媒体") {
                    NavigationLink {
                        AccountSettingsView(vm: vm)
                    } label: {
                        menuRow(icon: "person.2.fill", title: "账号与听时", detail: vm.signedIn ? "\(vm.accounts.count) 个账号" : "未登录")
                    }
                    Divider().padding(.leading, 48)
                    NavigationLink {
                        PlaybackSettingsView(vm: vm)
                    } label: {
                        let detail = vm.forcePlaybackEnabled
                            ? "防打断 · \(Formatters.quality(vm.qualitySetting))"
                            : (vm.sourceStrategy == .auto ? Formatters.quality(vm.qualitySetting) : vm.sourceStrategy.label)
                        menuRow(icon: "slider.horizontal.3", title: "播放与源设置", detail: detail)
                    }
                    Divider().padding(.leading, 48)
                    Button {
                        vm.accountSheetOpen = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            vm.addUrlSheetOpen = true
                        }
                    } label: {
                        menuRow(
                            icon: "link.badge.plus",
                            title: "通过 URL / RSS 添加专辑",
                            detail: vm.customAlbums.isEmpty ? "导入播客源" : "\(vm.customAlbums.count) 个自定义源"
                        )
                    }
                    .buttonStyle(.plain)
                    Divider().padding(.leading, 48)
                    NavigationLink {
                        DownloadsView(vm: vm)
                    } label: {
                        let doneCount = vm.downloads.filter { $0.state == .done }.count
                        menuRow(icon: "arrow.down.circle.fill", title: "离线下载", detail: doneCount > 0 ? "已下载 \(doneCount) 集" : "暂无")
                    }
                }

                menuGroup(title: "偏好与系统") {
                    NavigationLink {
                        AppearanceSettingsView(vm: vm)
                    } label: {
                        menuRow(icon: "paintbrush.fill", title: "外观与主题", detail: themeLabel(vm.themeMode))
                    }
                    Divider().padding(.leading, 48)
                    NavigationLink {
                        BackupSettingsView(vm: vm)
                    } label: {
                        menuRow(icon: "externaldrive.fill", title: "备份与恢复", detail: "JSON")
                    }
                    Divider().padding(.leading, 48)
                    NavigationLink {
                        AboutView()
                    } label: {
                        menuRow(icon: "info.circle.fill", title: "关于 XMPro", detail: AboutView.shortVersionTag)
                    }
                }

                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
        .background((palette.isDark ? palette.background : Color(argb: 0xFFF2F2F7)).ignoresSafeArea())
        .navigationTitle("我的")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("完成") {
                    vm.accountSheetOpen = false
                }
                .fontWeight(.semibold)
            }
        }
        .sheet(isPresented: $showAccountPicker) {
            AccountPickerSheet(
                vm: vm,
                onCookieLogin: { showAccountPicker = false; showCookieLogin = true },
                onSmsLogin: { showAccountPicker = false; showSmsLogin = true }
            )
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showCookieLogin) {
            CookieLoginSheet(vm: vm)
        }
        .sheet(isPresented: $showSmsLogin) {
            SmsLoginSheet(vm: vm)
        }
        .sheet(isPresented: $showRewardDiagnostics) {
            RewardDiagnosticsSheet(vm: vm)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: Binding(
            get: { vm.socialSheetKind != nil },
            set: { if !$0 { vm.socialSheetKind = nil } }
        )) {
            SocialListSheet(vm: vm)
                .presentationDetents([.medium, .large])
        }
    }

    private var profileCard: some View {
        HStack(spacing: 14) {
            if let acc = vm.currentAccount {
                CoverImage(urlString: acc.avatarUrl, size: 58, cornerRadius: 29)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(acc.displayName)
                            .font(.headline)
                            .foregroundStyle(palette.textPrimary)
                        if acc.primary {
                            Text("主账号")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(palette.onPrimaryContainer)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(palette.primaryContainer))
                        }
                    }
                    let meta = [acc.mobile.isEmpty ? nil : acc.mobile, "UID \(acc.uid)"].compactMap { $0 }.joined(separator: " · ")
                    Text(meta)
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer()
                Button("切换") {
                    showAccountPicker = true
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.onPrimaryContainer)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(palette.primaryContainer))
                .buttonStyle(.plain)
            } else {
                Image(systemName: "person.crop.circle.badge.plus")
                    .font(.system(size: 44))
                    .foregroundStyle(palette.primary)
                VStack(alignment: .leading, spacing: 4) {
                    Text("未登录喜马拉雅账号")
                        .font(.headline)
                        .foregroundStyle(palette.textPrimary)
                    Text("登录后解锁听时领取、订阅与云历史同步")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer()
                Button("登录") {
                    showAccountPicker = true
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.primary)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(palette.card)
        )
        .onTapGesture {
            showAccountPicker = true
        }
    }

    private var statsTray: some View {
        let acc = vm.currentAccount
        return HStack(spacing: 0) {
            statCell(title: "关注", value: acc?.following.map(String.init) ?? "-") { vm.openSocial(kind: "following") }
            statCell(title: "粉丝", value: acc?.followers.map(String.init) ?? "-") { vm.openSocial(kind: "fans") }
            statCell(title: "订阅", value: "\(acc?.subscriptionCount ?? vm.subscriptions.count)") { vm.openSocial(kind: "subscriptions") }
            statCell(title: "收藏", value: "\(vm.favorites.count)") { vm.openSocial(kind: "favorites") }
        }
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(palette.card))
    }

    private func statCell(title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(value)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(palette.textSecondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private func quotaCard(_ acc: AccountSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    if let balance = acc.balance {
                        Text("本机听时 \(Formatters.listeningTime(balance.remainingSeconds))")
                            .font(.headline)
                            .foregroundStyle(palette.textPrimary)
                        let checked = Formatters.checkedTime(balance.checkedAtMs)
                        if !checked.isEmpty {
                            Text("上次核验：\(checked)")
                                .font(.caption2)
                                .foregroundStyle(palette.textSecondary)
                        }
                    } else if acc.quotaRejected {
                        Text("听时核验被拒绝")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                    } else {
                        Text("尚未核验听时")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                    }
                    let nowMs = ServerClock.shared.now()
                    if acc.rewardCooldownUntilMs > nowMs {
                        let remSec = max(60, Int((acc.rewardCooldownUntilMs - nowMs) / 1000))
                        let hint = remSec >= 3600
                            ? "风控冷却中，约 \((remSec + 1800) / 3600) 小时后自动恢复"
                            : "冷却中，约 \(max(1, (remSec + 59) / 60)) 分钟后自动恢复"
                        Text(hint)
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    } else if acc.paused {
                        Text("自动领听时已暂停，请在账号管理中恢复")
                            .font(.caption2)
                            .foregroundStyle(.red)
                    } else if acc.rewardCappedToday {
                        Text("今日已达领取上限，过 00:00 自动续领")
                            .font(.caption2)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                Spacer()
                Button {
                    showRewardDiagnostics = true
                    Task { await vm.loadRewardDiagnostics(identity: acc.identity) }
                } label: {
                    Label("福利与诊断", systemImage: "stethoscope")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
            }

            HStack(spacing: 8) {
                Button {
                    vm.queryQuota(identity: acc.identity)
                } label: {
                    Text("查询时长")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .disabled(vm.quotaBusy)

                Button {
                    vm.claimOnce(identity: acc.identity)
                } label: {
                    Text("单次领取")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.primary)
                .disabled(vm.quotaBusy)

                Button {
                    vm.setAutoClaim(!vm.autoClaim)
                } label: {
                    Text(vm.autoClaim ? "自动领 · 开" : "自动领 · 关")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .tint(vm.autoClaim ? palette.primary : palette.textSecondary)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(palette.card))
    }

    private func menuGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
                .padding(.leading, 6)
            VStack(spacing: 0) {
                content()
            }
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(palette.card))
        }
    }

    private func menuRow(icon: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundStyle(palette.primary)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(palette.primaryContainer.opacity(0.6)))
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            Text(detail)
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }

    private func themeLabel(_ mode: String) -> String {
        switch mode {
        case "light": return "浅色"
        case "dark": return vm.oledBlack ? "OLED 纯黑" : "深色"
        default: return "跟随系统"
        }
    }
}

// MARK: - Account Picker & Account Settings

private struct AccountPickerSheet: View {
    @ObservedObject var vm: MainViewModel
    let onCookieLogin: () -> Void
    let onSmsLogin: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            List {
                if !vm.accounts.isEmpty {
                    Section("已保存账号（点击即切换）") {
                        ForEach(vm.accounts) { acc in
                            Button {
                                vm.switchAccount(identity: acc.identity)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    CoverImage(urlString: acc.avatarUrl, size: 40, cornerRadius: 20)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(acc.displayName).font(.subheadline.weight(.semibold))
                                        Text("UID \(acc.uid) · 设备 \(acc.deviceHint)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if acc.active {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(palette.primary)
                                    }
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                }
                Section("添加或登录账号") {
                    Button(action: onSmsLogin) {
                        Label("手机号短信登录（含极验验证）", systemImage: "message.fill")
                    }
                    Button(action: onCookieLogin) {
                        Label("导入 Cookie / 凭据 JSON 登录", systemImage: "doc.on.clipboard.fill")
                    }
                }
            }
            .navigationTitle("账号切换")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
            }
        }
    }
}

public struct AccountSettingsView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.palette) private var palette
    @State private var showCookieLogin = false
    @State private var showSmsLogin = false
    @State private var renameTarget: AccountSummary?
    @State private var renameText = ""

    public var body: some View {
        List {
            if let acc = vm.currentAccount {
                Section("当前账号") {
                    HStack(spacing: 12) {
                        CoverImage(urlString: acc.avatarUrl, size: 48, cornerRadius: 24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(acc.displayName).font(.headline)
                            Text("UID \(acc.uid) · 设备 \(acc.deviceHint)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 10) {
                        Button("改名") {
                            renameTarget = acc
                            renameText = acc.nickname
                        }
                        .buttonStyle(.bordered)
                        Button("同步资料") {
                            Task { await vm.syncProfiles(manual: true) }
                        }
                        .buttonStyle(.bordered)
                        Button("复制 Cookie") {
                            vm.copyCookie(identity: acc.identity)
                        }
                        .buttonStyle(.bordered)
                    }
                }

                Section("听时与自动领取") {
                    Toggle("自动领取听时", isOn: Binding(
                        get: { vm.autoClaim },
                        set: { vm.setAutoClaim($0) }
                    ))
                    Button("刷新听时余额") { vm.queryQuota(identity: acc.identity) }
                        .disabled(vm.quotaBusy)
                    let nowMs = ServerClock.shared.now()
                    if acc.rewardCooldownUntilMs > nowMs {
                        let remSec = max(60, Int((acc.rewardCooldownUntilMs - nowMs) / 1000))
                        let hint = remSec >= 3600
                            ? "风控冷却中（约 \((remSec + 1800) / 3600) 小时后自动恢复）"
                            : "冷却中（约 \(max(1, (remSec + 59) / 60)) 分钟后自动恢复）"
                        Text(hint)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else {
                        Button("手动领取一次") { vm.claimOnce(identity: acc.identity) }
                            .disabled(vm.quotaBusy)
                    }
                    if acc.paused {
                        HStack {
                            Text("自动领取已暂停").foregroundStyle(.red)
                            Spacer()
                            Button("恢复") { vm.resumeRewards(identity: acc.identity) }
                                .buttonStyle(.bordered)
                        }
                    }
                }
            }

            if vm.accounts.count > 1 {
                Section("全部已保存账号") {
                    ForEach(vm.accounts) { acc in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(acc.displayName).font(.subheadline.weight(.semibold))
                                if acc.active {
                                    Text("使用中").font(.caption2).foregroundStyle(palette.primary)
                                }
                                if acc.primary {
                                    Text("主号").font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("UID \(acc.uid)").font(.caption2).foregroundStyle(.secondary)
                            }
                            HStack(spacing: 8) {
                                if !acc.active {
                                    Button("切换") { vm.switchAccount(identity: acc.identity) }
                                        .font(.caption).buttonStyle(.bordered)
                                }
                                if !acc.primary {
                                    Button("设为主号") { vm.setPrimaryAccount(identity: acc.identity) }
                                        .font(.caption).buttonStyle(.bordered)
                                }
                                Button("复制 Cookie") { vm.copyCookie(identity: acc.identity) }
                                    .font(.caption).buttonStyle(.bordered)
                                Spacer()
                                Button(role: .destructive) {
                                    vm.removeAccount(identity: acc.identity)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            Section("添加账号") {
                Button("短信验证码登录") { showSmsLogin = true }
                Button("导入 Cookie 登录") { showCookieLogin = true }
            }

            if vm.signedIn {
                Section {
                    Button("退出当前账号", role: .destructive) {
                        vm.signOutCurrent()
                    }
                }
            }
        }
        .navigationTitle("账号与听时")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showCookieLogin) { CookieLoginSheet(vm: vm) }
        .sheet(isPresented: $showSmsLogin) { SmsLoginSheet(vm: vm) }
        .alert("修改本地备注名", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("输入新名称（最多24字）", text: $renameText)
            Button("取消", role: .cancel) { renameTarget = nil }
            Button("保存") {
                if let target = renameTarget {
                    vm.renameAccount(identity: target.identity, nickname: String(renameText.prefix(24)))
                }
                renameTarget = nil
            }
        }
    }
}

private struct RewardDiagnosticsSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if vm.quotaBusy {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
                if !vm.rewardTiers.isEmpty {
                    Section("福利听时档位") {
                        ForEach(vm.rewardTiers) { tier in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(tier.label).font(.subheadline.weight(.semibold))
                                    if tier.receiveTime > 0 {
                                        Text("最近到账：\(Formatters.checkedTime(tier.receiveTime))")
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Text("+\(tier.seconds / 60) 分钟")
                                    .font(.caption.monospacedDigit())
                            }
                        }
                    }
                }
                if !vm.rewardDiagnostics.isEmpty {
                    Section("接口返回诊断（已脱敏）") {
                        Text(vm.rewardDiagnostics)
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("听时福利与诊断")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
            }
        }
    }
}

// MARK: - Playback Settings

public struct PlaybackSettingsView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.palette) private var palette
    @State private var showEffectSheet = false
    @State private var localVolume: Double = 1.0

    private let qualities = [
        ("auto", "自动（最高可用）"),
        ("m4a_128", "高清 · AAC 128k"),
        ("m4a_64", "标准 · AAC 64k"),
        ("mp3_64", "省流 · MP3 64k"),
        ("mp3_32", "流畅 · MP3 32k"),
    ]

    public var body: some View {
        Form {
            Section {
                Picker("负载均衡策略", selection: Binding(
                    get: { vm.sourceStrategy },
                    set: { vm.setSourceStrategy($0) }
                )) {
                    ForEach(PlaybackSourceStrategy.allCases) { item in
                        Text(item.label).tag(item)
                    }
                }
                Text(vm.sourceStrategy.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Text("喜马拉雅主源")
                    Spacer()
                    let inAccountCooldown = vm.container.isAccountInCooldown(vm.container.activeAccount)
                    let xOk = vm.sourceHealth.ximalayaHealthy && !inAccountCooldown
                    Text(xOk ? "正常" : (inAccountCooldown ? "风控冷却中（已分流）" : "暂缓中（自动恢复）"))
                        .font(.caption)
                        .foregroundStyle(xOk ? .green : .orange)
                }

                HStack {
                    Text("听友听书备用源")
                    Spacer()
                    Text(vm.sourceHealth.tingyouHealthy ? "就绪" : "暂缓中（自动恢复）")
                        .font(.caption)
                        .foregroundStyle(vm.sourceHealth.tingyouHealthy ? .green : .orange)
                }

                Button("重置线路健康与匹配缓存") {
                    vm.resetSourceHealth()
                }
                .font(.subheadline)
            } header: {
                Text("播放源与容灾均衡")
            }

            Section {
                Toggle("提前预加载下一集", isOn: Binding(
                    get: { vm.preloadNextEnabled },
                    set: { vm.setPreloadNextEnabled($0) }
                ))
                Text("播放时自动提前解析并轻量化缓冲下一集（单槽位约 100KB），实现切集秒播；喜马拉雅 VIP 剧集仅在接近播完时预加载，兼顾省流、低内存与账号安全。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("切集加速")
            }

            Section {
                Toggle("强制持续播放（防其他 App 打断）", isOn: Binding(
                    get: { vm.forcePlaybackEnabled },
                    set: { vm.setForcePlaybackEnabled($0) }
                ))
                Text("开启后音频会话采用混音防打断模式，切换至微信、短视频、游戏或其他音频 App 时不会自动暂停；受 iOS 系统限制，开启期间锁屏/灵动岛媒体控制卡片可能暂时隐藏，关闭后立即恢复。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("强制播放与音频独占")
            }

            Section("音质偏好") {
                Picker("默认播放音质", selection: Binding(
                    get: { vm.qualitySetting },
                    set: { vm.setQuality($0) }
                )) {
                    ForEach(qualities, id: \.0) { q in
                        Text(q.1).tag(q.0)
                    }
                }
            }

            Section("音效与音量") {
                Button {
                    showEffectSheet = true
                } label: {
                    HStack {
                        Text("音效预设")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(vm.effectPreset == .off ? "关闭" : "\(vm.effectPreset.label) (\(vm.effectStrength)%)")
                            .foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading) {
                    HStack {
                        Text("应用内音量")
                        Spacer()
                        Text("\(Int(localVolume * 100))%").monospacedDigit()
                    }
                    Slider(value: $localVolume, in: 0...1, onEditingChanged: { editing in
                        if !editing { vm.setVolume(Float(localVolume)) }
                    })
                    .tint(palette.primary)
                }
            }

            Section("跳过头尾") {
                Toggle("启用跳过头尾", isOn: Binding(
                    get: { vm.skipTrimEnabled },
                    set: { vm.setSkipTrim(enabled: $0) }
                ))
                Picker("模式", selection: Binding(
                    get: { vm.skipTrimMode },
                    set: { vm.setSkipTrim(enabled: vm.skipTrimEnabled, mode: $0) }
                )) {
                    Text("智能推荐").tag("smart")
                    Text("手动设置").tag("manual")
                }
                .pickerStyle(.segmented)

                Stepper("跳过片头：\(vm.introSkipSeconds) 秒", value: Binding(
                    get: { vm.introSkipSeconds },
                    set: { vm.setSkipTrim(enabled: vm.skipTrimEnabled, intro: $0) }
                ), in: 0...180, step: 5)

                Stepper("跳过片尾：\(vm.outroSkipSeconds) 秒", value: Binding(
                    get: { vm.outroSkipSeconds },
                    set: { vm.setSkipTrim(enabled: vm.skipTrimEnabled, outro: $0) }
                ), in: 0...180, step: 5)
            }

            Section("互动显示") {
                Toggle("封面评论弹幕", isOn: Binding(
                    get: { vm.danmakuEnabled },
                    set: { vm.setDanmakuEnabled($0) }
                ))
            }
        }
        .onAppear { localVolume = Double(vm.playVolume) }
        .navigationTitle("播放设置")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showEffectSheet) {
            EffectSheet(vm: vm).presentationDetents([.medium, .large])
        }
    }
}

// MARK: - Downloads View

public struct DownloadsView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.palette) private var palette
    @State private var showClearAll = false

    public var body: some View {
        let doneCount = vm.downloads.filter { $0.state == .done }.count
        let totalSize = vm.container.downloads.totalBytes()

        List {
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("已下载 \(doneCount) 集 · \(Formatters.bytes(totalSize))")
                            .font(.subheadline.weight(.semibold))
                        Text("离线音频自动优先播放，无需消耗流量")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !vm.downloads.isEmpty {
                        Button("清空", role: .destructive) {
                            showClearAll = true
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            if vm.downloads.isEmpty {
                Section {
                    Text("暂无下载任务，可在专辑页或播放页右上角下载声音。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("任务列表（\(vm.downloads.count)）") {
                    ForEach(vm.downloads) { task in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                CoverImage(urlString: task.track.coverUrl, size: 46, cornerRadius: 8)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(task.track.title)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    statusLine(task)
                                }
                                Spacer()
                                actionButtons(task)
                            }
                            if task.state == .running || task.state == .paused {
                                ProgressView(value: max(0, min(1, task.progress)))
                                    .tint(palette.primary)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if task.state == .done {
                                vm.playSingle(task.track)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("离线下载")
        .navigationBarTitleDisplayMode(.inline)
        .alert("清空全部下载", isPresented: $showClearAll) {
            Button("取消", role: .cancel) {}
            Button("全部删除", role: .destructive) {
                vm.container.downloads.clearAll()
            }
        } message: {
            Text("将删除所有已下载的离线音频文件与队列任务，是否继续？")
        }
    }

    @ViewBuilder
    private func statusLine(_ task: DownloadTaskItem) -> some View {
        switch task.state {
        case .done:
            Text("\(Formatters.bytes(task.total)) · \(task.quality.isEmpty ? "离线文件" : Formatters.quality(task.quality))")
                .font(.caption2)
                .foregroundStyle(.secondary)
        case .running:
            Text("下载中 \(Formatters.bytes(task.received)) / \(task.total > 0 ? Formatters.bytes(task.total) : "未知")")
                .font(.caption2)
                .foregroundStyle(palette.primary)
        case .paused:
            Text("已暂停 · \(Int(task.progress * 100))%")
                .font(.caption2)
                .foregroundStyle(.secondary)
        case .queued:
            Text("等待下载…")
                .font(.caption2)
                .foregroundStyle(.secondary)
        case .failed:
            Text(task.error ?? "下载失败")
                .font(.caption2)
                .foregroundStyle(.red)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func actionButtons(_ task: DownloadTaskItem) -> some View {
        HStack(spacing: 10) {
            switch task.state {
            case .done:
                Button {
                    vm.playSingle(task.track)
                } label: {
                    Image(systemName: "play.circle.fill")
                        .font(.title3)
                        .foregroundStyle(palette.primary)
                }
                .buttonStyle(.borderless)
            case .running:
                Button {
                    vm.container.downloads.pause(id: task.id)
                } label: {
                    Image(systemName: "pause.circle")
                        .font(.title3)
                }
                .buttonStyle(.borderless)
            case .paused, .queued:
                Button {
                    vm.container.downloads.resume(id: task.id)
                } label: {
                    Image(systemName: "play.circle")
                        .font(.title3)
                }
                .buttonStyle(.borderless)
            case .failed:
                Button {
                    vm.container.downloads.retry(id: task.id)
                } label: {
                    Image(systemName: "arrow.clockwise.circle")
                        .font(.title3)
                }
                .buttonStyle(.borderless)
            }

            Button(role: .destructive) {
                vm.container.downloads.remove(id: task.id)
            } label: {
                Image(systemName: "trash")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
        }
    }
}

// MARK: - Appearance Settings

public struct AppearanceSettingsView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.palette) private var palette

    public var body: some View {
        Form {
            Section("明暗模式") {
                Picker("主题模式", selection: Binding(
                    get: { vm.themeMode },
                    set: { vm.setThemeMode($0) }
                )) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
                .pickerStyle(.segmented)

                Toggle("OLED 纯黑背景（深色模式下生效）", isOn: Binding(
                    get: { vm.oledBlack },
                    set: { vm.setOledBlack($0) }
                ))
            }

            Section("预设主题色（7 套）") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 14) {
                    ForEach(ThemePreset.presets) { preset in
                        let selected = vm.seedColor == preset.argb
                        Button {
                            vm.setSeedColor(preset.argb)
                        } label: {
                            VStack(spacing: 6) {
                                ZStack {
                                    Circle()
                                        .fill(preset.color)
                                        .frame(width: 44, height: 44)
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.subheadline.bold())
                                            .foregroundStyle(.white)
                                    }
                                }
                                Text(preset.name)
                                    .font(.caption2.weight(selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? palette.primary : palette.textSecondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 8)
            }
        }
        .navigationTitle("外观与主题")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Backup & Restore Settings

public struct BackupSettingsView: View {
    @ObservedObject var vm: MainViewModel
    @State private var includeCredentials = true
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var exportDoc = XMProBackupDocument(data: Data())

    public var body: some View {
        Form {
            Section("导出备份") {
                Toggle("包含登录凭据（Token 与设备 ID）", isOn: $includeCredentials)
                if includeCredentials {
                    Text("安全提示：导出的 JSON 将包含明文登录令牌，请妥善保管，切勿分享给他人。")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Button("导出 XMPro 备份文件 (.json)") {
                    do {
                        let data = try BackupManager(container: vm.container).exportData(includeCredentials: includeCredentials)
                        exportDoc = XMProBackupDocument(data: data)
                        showExporter = true
                    } catch {
                        vm.showToast(error.localizedDescription)
                    }
                }
            }

            Section("从备份恢复") {
                Button("选择备份文件恢复") {
                    showImporter = true
                }
                Text("与 Android 版 XMPro 备份格式 100% 互通，导入将覆盖当前配置与本地书签，并恢复备份中包含的账号。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("备份与恢复")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: $showExporter,
            document: exportDoc,
            contentType: .json,
            defaultFilename: "xmpro-backup.json"
        ) { result in
            switch result {
            case .success:
                vm.showToast("备份已导出")
            case .failure(let err):
                vm.showToast("导出失败：\(err.localizedDescription)")
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json, .plainText, .data]
        ) { result in
            switch result {
            case .success(let url):
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    let res = try vm.restoreBackup(data)
                    vm.showToast("恢复成功（\(res.accounts) 个账号）")
                    Task { await vm.refreshListening() }
                } catch {
                    vm.showToast("恢复失败：\(error.localizedDescription)")
                }
            case .failure(let err):
                vm.showToast("选择文件失败：\(err.localizedDescription)")
            }
        }
    }
}

// MARK: - Social List Sheet & User Page

private struct SocialListSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss

    private var title: String {
        switch vm.socialSheetKind {
        case "following": return "关注"
        case "fans": return "粉丝"
        case "subscriptions": return "订阅专辑"
        case "favorites": return "收藏声音"
        default: return "列表"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if vm.socialLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if vm.socialSheetKind == "following" || vm.socialSheetKind == "fans" {
                    if vm.socialUsers.isEmpty {
                        Text("暂无数据").foregroundStyle(.secondary)
                    }
                    ForEach(vm.socialUsers) { user in
                        Button {
                            vm.socialSheetKind = nil
                            vm.accountSheetOpen = false
                            vm.openUser(uid: user.uid)
                        } label: {
                            HStack(spacing: 12) {
                                CoverImage(urlString: user.avatarUrl, size: 42, cornerRadius: 21)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(user.nickname.isEmpty ? "用户 \(user.uid)" : user.nickname)
                                        .font(.subheadline.weight(.semibold))
                                    Text("粉丝 \(user.followers) · 专辑 \(user.albums)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                } else if vm.socialSheetKind == "subscriptions" {
                    ForEach(vm.subscriptions) { item in
                        Button {
                            vm.socialSheetKind = nil
                            vm.accountSheetOpen = false
                            vm.openAlbum(albumId: item.album.id, seed: item.album)
                        } label: {
                            HStack(spacing: 12) {
                                CoverImage(urlString: item.album.coverUrl, size: 44, cornerRadius: 8)
                                VStack(alignment: .leading) {
                                    Text(item.album.title).font(.subheadline.weight(.medium)).lineLimit(1)
                                    Text(item.latestTitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                } else {
                    ForEach(vm.favorites) { track in
                        Button {
                            vm.socialSheetKind = nil
                            vm.accountSheetOpen = false
                            vm.playInAlbum(track)
                        } label: {
                            HStack(spacing: 12) {
                                CoverImage(urlString: track.coverUrl, size: 44, cornerRadius: 8)
                                VStack(alignment: .leading) {
                                    Text(track.title).font(.subheadline.weight(.medium)).lineLimit(1)
                                    Text(track.album).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
            }
        }
    }
}

public struct UserPageView: View {
    @ObservedObject var vm: MainViewModel
    public let uid: String
    @Environment(\.palette) private var palette

    @State private var userPage: UserPage?
    @State private var albums: [Album] = []
    @State private var totalAlbums: Int = 0
    @State private var page: Int = 1
    @State private var loading: Bool = true
    @State private var loadingMore: Bool = false
    @State private var errorMsg: String?

    public init(vm: MainViewModel, uid: String) {
        self.vm = vm
        self.uid = uid
    }

    private var hasMoreAlbums: Bool {
        albums.count < totalAlbums
    }

    public var body: some View {
        Group {
            if loading && userPage == nil {
                VStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
            } else if let user = userPage {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 14) {
                            CoverImage(urlString: user.avatarUrl, size: 74, cornerRadius: 37)
                                .shadow(color: .black.opacity(palette.isDark ? 0.35 : 0.12), radius: 8, y: 4)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(user.nickname.isEmpty ? "主播 \(user.uid)" : user.nickname)
                                    .font(.title3.bold())
                                    .foregroundStyle(palette.textPrimary)
                                Text("UID \(user.uid)")
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                                HStack(spacing: 14) {
                                    Text("关注 \(user.following)").font(.caption)
                                    Text("粉丝 \(Formatters.playCount(Int64(user.followers)))").font(.caption)
                                    Text("专辑 \(max(totalAlbums, albums.count))").font(.caption)
                                }
                                .foregroundStyle(palette.textSecondary)
                            }
                        }
                        if !user.intro.isEmpty {
                            Text(user.intro)
                                .font(.footnote)
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(4)
                        }

                        HStack {
                            Text("TA 的全部专辑")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            let shownTotal = max(totalAlbums, albums.count)
                            if shownTotal > 0 {
                                Text("共 \(shownTotal) 张")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(palette.textSecondary)
                            }
                        }
                        .padding(.top, 4)

                        if albums.isEmpty {
                            Text("该主播暂无公开专辑")
                                .font(.subheadline)
                                .foregroundStyle(palette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 24)
                        } else {
                            ForEach(Array(albums.enumerated()), id: \.element.id) { idx, album in
                                Button {
                                    vm.openAlbum(albumId: album.id, seed: album)
                                } label: {
                                    HStack(spacing: 12) {
                                        CoverImage(urlString: album.coverUrl, size: 66, cornerRadius: 12)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(album.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(palette.textPrimary)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                            if !album.intro.isEmpty {
                                                Text(album.intro)
                                                    .font(.caption)
                                                    .foregroundStyle(palette.textSecondary)
                                                    .lineLimit(1)
                                            }
                                            if album.total > 0 {
                                                Text("共 \(album.total) 集")
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(palette.primary)
                                            }
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(palette.textSecondary.opacity(0.6))
                                    }
                                    .padding(.vertical, 10)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .onAppear {
                                    if idx >= albums.count - 4 && hasMoreAlbums && !loadingMore {
                                        Task { await loadMoreAlbums() }
                                    }
                                }
                                Divider().padding(.leading, 78).opacity(0.55)
                            }
                        }

                        if loadingMore {
                            HStack { Spacer(); ProgressView(); Spacer() }.padding(.vertical, 8)
                        } else if hasMoreAlbums {
                            Button("加载更多专辑") {
                                Task { await loadMoreAlbums() }
                            }
                            .frame(maxWidth: .infinity)
                            .buttonStyle(.bordered)
                        }

                        PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
                    }
                    .padding()
                }
                .refreshable {
                    await loadUser()
                }
            } else {
                VStack(spacing: 12) {
                    Spacer()
                    Text(errorMsg ?? "无法加载主播主页")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                    Button("重试") {
                        Task { await loadUser() }
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle(userPage?.nickname ?? "主播主页")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: uid) {
            await loadUser()
        }
    }

    private func loadUser() async {
        loading = true
        errorMsg = nil
        do {
            let client = try vm.container.client(vm.container.activeAccount)
            let exp = XmlyExperience(client: client)
            async let pageReq = exp.userPage(uid: uid)
            async let pubReq = try? exp.userAlbums(uid: uid, page: 1, pageSize: 30)

            let loaded = try await pageReq
            userPage = loaded
            if let pub = await pubReq, !pub.albums.isEmpty {
                albums = pub.albums
                totalAlbums = max(pub.total, loaded.totalAlbums, pub.albums.count)
                page = 1
            } else {
                albums = loaded.albums
                totalAlbums = max(loaded.totalAlbums, loaded.albums.count)
                page = 1
            }
        } catch {
            errorMsg = error.localizedDescription
        }
        loading = false
    }

    private func loadMoreAlbums() async {
        guard !loadingMore, hasMoreAlbums else { return }
        loadingMore = true
        let nextPage = page + 1
        do {
            let client = try vm.container.client(vm.container.activeAccount)
            let exp = XmlyExperience(client: client)
            let res = try await exp.userAlbums(uid: uid, page: nextPage, pageSize: 30)
            let existing = Set(albums.map { $0.id })
            let fresh = res.albums.filter { !existing.contains($0.id) }
            if !fresh.isEmpty {
                albums.append(contentsOf: fresh)
                page = nextPage
            }
            if res.total > totalAlbums {
                totalAlbums = res.total
            }
            if fresh.isEmpty {
                totalAlbums = albums.count
            }
        } catch {}
        loadingMore = false
    }
}

// MARK: - About View

public struct AboutView: View {
    @Environment(\.palette) private var palette

    public static var shortVersionTag: String {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.24"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty ? "v\(ver)" : "v\(ver) (b\(build))"
    }

    public var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(palette.primary)
                    Text("XMPro for iOS")
                        .font(.title2.bold())
                    Text("\(Self.shortVersionTag) · 原生 SwiftUI 移植版")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("基于 angusdevgo/XMPro 开源协议与功能完整移植")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            }

            Section("开源与协议") {
                if let url = URL(string: "https://github.com/angusdevgo/XMPro") {
                    Link("上游开源仓库 (angusdevgo/XMPro)", destination: url)
                }
                HStack {
                    Text("许可证")
                    Spacer()
                    Text("AGPL-3.0-or-later").foregroundStyle(.secondary)
                }
                HStack {
                    Text("最低系统要求")
                    Spacer()
                    Text("iOS 16.0+").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
    }
}
