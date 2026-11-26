enum SidebarPage: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case providers = "Providers"
    case projects = "Projects"
    case activity = "Activity"
    case models = "Models"
    case finances = "Finances"
    case insights = "Insights"
    case reports = "Reports"
    case widgets = "Widgets"
    case settings = "Settings"

    var id: Self { self }
    var title: String { rawValue }

    var symbol: String {
        switch self {
        case .overview: "chart.bar.xaxis"
        case .providers: "point.3.connected.trianglepath.dotted"
        case .projects: "folder"
        case .activity: "waveform.path"
        case .models: "cpu"
        case .finances: "creditcard"
        case .insights: "lightbulb"
        case .reports: "doc.text"
        case .widgets: "square.grid.2x2"
        case .settings: "gearshape"
        }
    }

    var placeholder: String {
        switch self {
        case .overview: "Know what you burn. Usage analytics will appear here."
        case .providers: "View connected providers, usage allowances, and reset times here."
        case .projects: "Review token usage across your workspaces here."
        case .activity: "Browse recorded coding sessions here."
        case .models: "Compare usage by model here."
        case .finances: "Review AI spending, plans, and API-equivalent value here."
        case .insights: "Find usage trends and changes here."
        case .reports: "Review and export usage over a selected date range here."
        case .widgets: "Configure Tokenly’s desktop widgets here."
        case .settings: "Manage preferences and privacy controls here."
        }
    }
}
