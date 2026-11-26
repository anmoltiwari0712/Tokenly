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
}
