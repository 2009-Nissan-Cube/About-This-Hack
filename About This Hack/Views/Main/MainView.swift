import SwiftUI

struct MainView: View {
    @ObservedObject var viewModel: MainViewModel

    var body: some View {
        if #available(macOS 26.0, *) {
            // Hide the toolbar's shared glass platter: the segmented picker
            // already draws its own liquid glass, and nesting both doubles it.
            mainContent.toolbar {
                ToolbarItem(placement: .principal) {
                    tabPicker
                }
                .sharedBackgroundVisibility(.hidden)
            }
        } else {
            mainContent.toolbar {
                ToolbarItem(placement: .principal) {
                    tabPicker
                }
            }
        }
    }

    /// No opaque background, so the window's vibrancy and Liquid Glass show through.
    private var mainContent: some View {
        selectedContent
            .frame(minWidth: 580, maxWidth: .infinity, minHeight: 322, maxHeight: .infinity, alignment: .topLeading)
            .padding(EdgeInsets(top: 12, leading: 24, bottom: 16, trailing: 24))
    }

    /// Sized to its content, so the longest translation ("Almacenamiento") is never truncated.
    private var tabPicker: some View {
        Picker(L("menu.view", comment: "View picker label"), selection: $viewModel.selectedTab) {
            ForEach(MainViewModel.Tab.allCases, id: \.rawValue) { tab in
                Text(L(tab.titleKey, comment: "Tab title")).tag(tab.rawValue)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    @ViewBuilder
    private var selectedContent: some View {
        switch MainViewModel.Tab(rawValue: viewModel.selectedTab) ?? .overview {
        case .overview:
            OverviewView(viewModel: viewModel)
        case .displays:
            DisplaysView(viewModel: viewModel)
        case .storage:
            StorageView(viewModel: viewModel)
        case .support:
            SupportView()
        }
    }
}
