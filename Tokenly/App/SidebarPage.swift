enum SidebarPage: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case providers = "Providers"
    case projects = "Projects"
    case activity = "Activity"
    case models = "Models"
    case costs = "Costs"
    case subscriptions = "Subscriptions"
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
        case .costs: "creditcard"
        case .subscriptions: "calendar"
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
        case .costs: "Review actual spending and API-equivalent estimates here."
        case .subscriptions: "Manage AI plans and renewal dates here."
        case .insights: "Find usage trends and changes here."
        case .reports: "Review and export usage over a selected date range here."
        case .widgets: "Configure Tokenly’s desktop widgets here."
        case .settings: "Manage preferences and privacy controls here."
        }
    }
}
