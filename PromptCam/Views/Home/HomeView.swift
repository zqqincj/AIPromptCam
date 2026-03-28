import SwiftUI

struct HomeView: View {
    @EnvironmentObject var storage: StorageService
    @EnvironmentObject var settings: AppSettings
    @StateObject private var viewModel = HomeViewModel()
    @State private var selectedTab = 0 // 0 = 创作, 1 = 成片
    
    var body: some View {
        NavigationStack {
            ZStack {
                Color.bgPrimary.ignoresSafeArea()
                
                VStack(spacing: 0) {
                    // Top Tab Bar
                    topTabBar
                    
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 24) {
                            // Feature Cards
                            featureCards
                            
                            // Quick Action Icons
                            quickActions
                            
                            Divider()
                                .background(Color.bgTertiary)
                                .padding(.horizontal)
                            
                            // My Scripts Section
                            myScriptsSection
                        }
                        .padding(.bottom, 32)
                    }
                }
            }
            .navigationDestination(isPresented: $viewModel.navigateToRecording) {
                if let script = viewModel.recordingScript {
                    RecordingView(script: script)
                        .environmentObject(settings)
                        .environmentObject(storage)
                }
            }
            .sheet(item: $viewModel.editingScript) { script in
                ScriptEditorView(script: script, isNew: false)
                    .environmentObject(storage)
            }
            .sheet(isPresented: $viewModel.showNewScriptEditor) {
                ScriptEditorView(
                    script: Script(),
                    isNew: true
                )
                .environmentObject(storage)
            }
        }
    }
    
    // MARK: - Top Tab Bar
    
    private var topTabBar: some View {
        HStack {
            // Profile icon
            Button(action: {}) {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 24))
                    .foregroundColor(.textSecondary)
            }
            
            Spacer()
            
            // Tab selector
            HStack(spacing: 32) {
                TabButton(title: "创作", isSelected: selectedTab == 0) {
                    selectedTab = 0
                }
                TabButton(title: "成片", isSelected: selectedTab == 1) {
                    selectedTab = 1
                }
            }
            
            Spacer()
            
            // Pro/VIP icon
            Button(action: {}) {
                Image(systemName: "diamond")
                    .font(.system(size: 22))
                    .foregroundColor(.textSecondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
    
    // MARK: - Feature Cards
    
    private var featureCards: some View {
        HStack(spacing: 12) {
            // Main card: 拍摄提词
            GradientCard(gradient: Color.cardGradient1) {
                VStack(spacing: 12) {
                    Image(systemName: "text.viewfinder")
                        .font(.system(size: 36))
                        .foregroundColor(.white)
                    
                    Text("拍摄提词")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 180)
            }
            .onTapGesture {
                // If there are scripts, use first one; otherwise create new
                if let firstScript = storage.scripts.first {
                    viewModel.startRecording(with: firstScript)
                } else {
                    let script = viewModel.createNewScript(storage: storage)
                    viewModel.startRecording(with: script)
                }
            }
            
            // Side cards
            VStack(spacing: 12) {
                GradientCard(gradient: Color.cardGradient2) {
                    HStack(spacing: 8) {
                        Image(systemName: "text.bubble")
                            .font(.system(size: 22))
                            .foregroundColor(.white)
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text("悬浮提词")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                            Text("可直播、搭配任意App")
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.7))
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 84)
                }
                
                GradientCard(gradient: Color.cardGradient2) {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 22))
                            .foregroundColor(.white)
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text("全屏提词")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                            Text("专业提词，更大更清晰")
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.7))
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 84)
                }
            }
        }
        .padding(.horizontal, 16)
    }
    
    // MARK: - Quick Actions
    
    private var quickActions: some View {
        HStack(spacing: 0) {
            FeatureIconButton(icon: "person.wave.2", title: "AI 对口型") {}
            Spacer()
            FeatureIconButton(icon: "doc.text.magnifyingglass", title: "提取文字") {}
            Spacer()
            FeatureIconButton(icon: "sparkles.rectangle.stack", title: "AI 写台词") {}
            Spacer()
            FeatureIconButton(icon: "flame", title: "热门台词") {}
        }
        .padding(.horizontal, 24)
    }
    
    // MARK: - My Scripts
    
    private var myScriptsSection: some View {
        VStack(spacing: 16) {
            // Header
            HStack {
                Text("我的台词")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.textPrimary)
                
                Spacer()
                
                Button(action: {
                    viewModel.showNewScriptEditor = true
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .semibold))
                        Text("新建台词")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .foregroundColor(.textPrimary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .stroke(Color.textTertiary, lineWidth: 1)
                    )
                }
            }
            .padding(.horizontal, 16)
            
            // Search bar
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.textTertiary)
                    
                    TextField("搜索我的台词", text: $viewModel.searchText)
                        .foregroundColor(.textPrimary)
                        .font(.system(size: 15))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.bgTertiary)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                
                // Sort button
                Button(action: {}) {
                    Image(systemName: "arrow.up.arrow.down.circle")
                        .font(.system(size: 22))
                        .foregroundColor(.textSecondary)
                }
                
                // Select button
                Button(action: {
                    viewModel.isSelectionMode.toggle()
                    if !viewModel.isSelectionMode {
                        viewModel.selectedScriptIds.removeAll()
                    }
                }) {
                    Image(systemName: viewModel.isSelectionMode ? "checkmark.circle.fill" : "checkmark.circle")
                        .font(.system(size: 22))
                        .foregroundColor(viewModel.isSelectionMode ? .brandBlue : .textSecondary)
                }
            }
            .padding(.horizontal, 16)
            
            // Script List
            let groups = storage.groupedScripts(viewModel.searchText)
            
            if groups.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 40))
                        .foregroundColor(.textTertiary)
                    Text("还没有台词，点击「+新建台词」开始")
                        .font(.system(size: 14))
                        .foregroundColor(.textTertiary)
                }
                .padding(.top, 60)
            } else {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(groups, id: \.0) { group, scripts in
                        Section {
                            ForEach(scripts) { script in
                                ScriptCard(
                                    script: script,
                                    isSelected: viewModel.selectedScriptIds.contains(script.id),
                                    isSelectionMode: viewModel.isSelectionMode,
                                    onTap: {
                                        if viewModel.isSelectionMode {
                                            if viewModel.selectedScriptIds.contains(script.id) {
                                                viewModel.selectedScriptIds.remove(script.id)
                                            } else {
                                                viewModel.selectedScriptIds.insert(script.id)
                                            }
                                        } else {
                                            viewModel.startRecording(with: script)
                                        }
                                    },
                                    onLongPress: {
                                        viewModel.editingScript = script
                                    }
                                )
                            }
                        } header: {
                            Text(group)
                                .font(.system(size: 14))
                                .foregroundColor(.textTertiary)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

// MARK: - Tab Button

struct TabButton: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 18, weight: isSelected ? .bold : .regular))
                    .foregroundColor(isSelected ? .textPrimary : .textSecondary)
                
                Rectangle()
                    .fill(isSelected ? Color.brandBlue : Color.clear)
                    .frame(width: 24, height: 3)
                    .clipShape(Capsule())
            }
        }
    }
}
