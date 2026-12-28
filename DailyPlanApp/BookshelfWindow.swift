import SwiftUI

extension Notification.Name {
    static let showPlanToday = Notification.Name("DailyPlan.showPlanToday")
}

/// 书架始终在主窗口。桌面、单独书窗口和这里共享同一个 PlanStore。
struct BookshelfWindow: View {
    @EnvironmentObject private var store: PlanStore
    @State private var page: Page = .today
    @State private var managing = false
    @State private var archived = false
    @State private var adding: String?
    @State private var search = ""

    private var books: [Plan] {
        store.plans.filter { $0.archived == archived && (search.isEmpty ||
            $0.name.localizedStandardContains(search) || $0.alias.localizedStandardContains(search)) }
    }

    private var selection: Plan? {
        if !search.isEmpty {
            let found = books
            return found.first { $0.id == store.currentPlanID } ?? found.first
        }
        if let selected = store.currentPlan, selected.archived == archived { return selected }
        return store.plans.first { $0.archived == archived }
    }

    private func select(_ plan: Plan) {
        managing = false
        archived = plan.archived
        search = ""
        page = .today
        if store.currentPlanID != plan.id { store.currentPlanID = plan.id }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            Group {
                if managing {
                    LibraryView(onBack: { managing = false }, onOpen: select)
                        .padding(.top, 14)
                } else if let plan = selection {
                    BookWorkspace(plan: plan, page: $page, add: { adding = $0 })
                        .id(plan.id)
                        .sheet(isPresented: Binding(get: { adding != nil }, set: { if !$0 { adding = nil } })) {
                            TaskEditor(plan: plan, date: adding ?? store.today,
                                       row: nil, scope: .future) { adding = nil }
                        }
                } else {
                    ContentUnavailableView {
                        Label(search.isEmpty ? (archived ? "还没有归档的书" : "书架是空的") : "没有找到这本书",
                              systemImage: "books.vertical")
                    } actions: {
                        if !search.isEmpty { Button("清除搜索") { search = "" } }
                        else if archived { Button("返回书架") { archived = false } }
                        else { Button("导入第一本书", action: PlanActions.openImport).buttonStyle(.borderedProminent) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
        }
        .onReceive(NotificationCenter.default.publisher(for: .showPlanToday)) { event in
            if let id = event.object as? UUID, let plan = store.plans.first(where: { $0.id == id }) { select(plan) }
        }
        .onChange(of: selection?.id) { _, _ in page = .today }
        .onChange(of: store.currentPlanID) { _, id in
            if let plan = store.plans.first(where: { $0.id == id }) { select(plan) }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "books.vertical.fill").foregroundStyle(Color.accentColor)
                Text("我的书架").font(.title3.bold())
                Spacer()
                Button(action: PlanActions.openImport) { Image(systemName: "plus") }.help("新书")
            }
            TextField("搜索书名或简称", text: $search).textFieldStyle(.roundedBorder)
            Picker("书架", selection: $archived) {
                Text("在学").tag(false)
                Text("已归档").tag(true)
            }
            .labelsHidden().pickerStyle(.segmented)
            .onChange(of: archived) { _, _ in managing = false }
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(books) { book in
                        Button { select(book) } label: {
                            HStack(spacing: 10) {
                                BookCover(plan: book, width: 33)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(book.name).fontWeight(.semibold).lineLimit(2)
                                    Text(store.status(book).rawValue + " · \(store.completedCount(book))/\(book.days.count) 天")
                                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal, 9)
                            .background(!managing && selection?.id == book.id ? Color.accentColor.opacity(0.14) : .clear,
                                        in: RoundedRectangle(cornerRadius: 4))
                            .overlay(alignment: .leading) {
                                if !managing && selection?.id == book.id {
                                    RoundedRectangle(cornerRadius: 1)
                                        .fill(Color.accentColor)
                                        .frame(width: 3)
                                        .padding(.vertical, 4)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .contextMenu { BookActions(plan: book) }
                    }
                }
            }
            Divider()
            Button { managing.toggle() } label: {
                Label(managing ? "返回书架" : "计划书管理", systemImage: "books.vertical")
            }
            Button { AppDelegate.shared.showPanel() } label: {
                Label("显示今天组件", systemImage: "rectangle.on.rectangle")
            }
            Button { AppDelegate.shared.showNoteManager() } label: {
                Label("便签管理", systemImage: "note.text")
            }
            Menu { AppMenuItems() } label: { Label("设置", systemImage: "gearshape") }
                .menuStyle(.borderlessButton).fixedSize()
        }
        .buttonStyle(.plain)
        .padding(16)
        .frame(width: 210)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct BookCover: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan
    let width: CGFloat

    var body: some View {
        ZStack {
            Rectangle().fill(store.tint(plan))
            Rectangle().fill(.black.opacity(0.22)).frame(width: max(3, width * 0.10))
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: plan.days.contains(where: { !$0.leetcode.isEmpty }) ? "chevron.left.forwardslash.chevron.right" : "book")
                .font(.system(size: width * 0.44, weight: .semibold)).foregroundStyle(.white)
                .padding(.leading, width * 0.08)
        }
        .frame(width: width, height: width * 1.32)
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

private struct BookWorkspace: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan
    @Binding var page: Page
    let add: (String) -> Void

    var body: some View {
        let done = store.completedCount(plan)
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                BookCover(plan: plan, width: 64)
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(plan.name).font(.title.bold()).lineLimit(2).help(plan.name)
                        Spacer(minLength: 6)
                        Menu { BookActions(plan: plan) } label: { Image(systemName: "ellipsis.circle").font(.title2) }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                            .help("编辑、暂停、归档或单独打开")
                    }
                    HStack {
                        Text("已完成 \(done) / \(plan.days.count) 天").monospacedDigit()
                        Text("·")
                        StreakLabel(plan: plan)
                    }.font(.subheadline).foregroundStyle(.secondary)
                    ProgressView(value: Double(done), total: Double(max(1, plan.days.count)))
                        .progressViewStyle(.linear)
                        .tint(store.tint(plan))
                }
            }
            .padding(22)
            HStack(spacing: 22) {
                tab("今天", .today)
                tab("学习计划", .overview)
                tab("错题本", .wrongBook)
                tab("书中备注", .bookNote)
                Spacer(minLength: 0)
                if let date = taskDate {
                    Button { add(date) } label: { Label("加任务", systemImage: "plus") }
                        .help("给 \(DateUtil.short(date)) 添加任务")
                        .buttonStyle(.borderless)
                }
            }.padding(.horizontal, 22)
            Divider()
            if case .day = page {
                Button { page = .overview } label: { Label("学习计划", systemImage: "chevron.left") }
                    .buttonStyle(.borderless).padding(.top, 12)
            }
            BookPages(plan: plan, page: $page, showHeader: false)
        }
    }

    private var taskDate: String? {
        if case .day(let id) = page { return plan.days.first { $0.id == id }?.date }
        if page == .today { return store.state(for: plan).day?.date }
        return nil
    }

    private func tab(_ title: String, _ value: Page) -> some View {
        let selected = page == value || (value == .overview && isDay)
        return Button { page = value } label: {
            Text(title).fontWeight(selected ? .semibold : .medium)
                .foregroundStyle(selected ? Color.accentColor : .secondary)
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { if selected { Rectangle().fill(Color.accentColor).frame(height: 2.5) } }
        }.buttonStyle(.plain)
    }

    private var isDay: Bool {
        if case .day = page { return true }
        return false
    }
}
