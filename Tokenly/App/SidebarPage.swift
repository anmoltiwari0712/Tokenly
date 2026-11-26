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
        case .activity: "waveform.path.ecg"
        case .models: "cpu"
        case .finances: "creditcard"
        case .insights: "lightbulb"
        case .reports: "doc.text"
        case .widgets: "square.grid.2x2"
        case .settings: "gearshape"
        }
    }

    var group: String {
        switch self {
        case .overview, .providers, .projects, .activity, .models: "Workspace"
        case .finances, .insights, .reports: "Analysis"
        case .widgets, .settings: "Preferences"
        }
    }

    var breadcrumbTitle: String {
        switch self {
        case .overview: "Usage overview"
        case .providers: "Provider quotas"
        case .projects: "Project directory"
        case .activity: "Session activity"
        case .models: "Model usage"
        case .finances: "Finances & API value"
        case .insights: "Usage insights"
        case .reports: "Reports & exports"
        case .widgets: "macOS widgets"
        case .settings: "Settings & bridges"
        }
    }
}
