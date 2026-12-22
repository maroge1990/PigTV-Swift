import DeveloperToolsSupport
import Foundation
import SwiftUI
import UIKit

// Restructure (phase 2): the asset catalog stays in the app target (PigTV/Assets.xcassets, read from Bundle.main as
// before the move), so Xcode generates its colour symbols (GeneratedAssetSymbols.swift) in the app's module, not here.
// These are the same symbols for every colour set but AccentColor (Color("AccentColor") reads it by name), in the shape
// Xcode generates them: a ColorResource from the main bundle, and Color, ShapeStyle and UIColor members.
// A new colour set needs its lines here (AssetSymbolsTests).
extension ColorResource {
    nonisolated package static let launchEdge = ColorResource(name: "LaunchEdge", bundle: .main)
    nonisolated package static let leagueAFL = ColorResource(name: "LeagueAFL", bundle: .main)
    nonisolated package static let leagueCricket = ColorResource(name: "LeagueCricket", bundle: .main)
    nonisolated package static let leagueEPL = ColorResource(name: "LeagueEPL", bundle: .main)
    nonisolated package static let leagueF1 = ColorResource(name: "LeagueF1", bundle: .main)
    nonisolated package static let leagueMLB = ColorResource(name: "LeagueMLB", bundle: .main)
    nonisolated package static let leagueNBA = ColorResource(name: "LeagueNBA", bundle: .main)
    nonisolated package static let leagueNFL = ColorResource(name: "LeagueNFL", bundle: .main)
    nonisolated package static let leagueNRL = ColorResource(name: "LeagueNRL", bundle: .main)
    nonisolated package static let leagueOther = ColorResource(name: "LeagueOther", bundle: .main)
    nonisolated package static let pigAccentText = ColorResource(name: "PigAccentText", bundle: .main)
    nonisolated package static let pigBorder = ColorResource(name: "PigBorder", bundle: .main)
    nonisolated package static let pigCanvas = ColorResource(name: "PigCanvas", bundle: .main)
    nonisolated package static let pigChoiceChosen = ColorResource(name: "PigChoiceChosen", bundle: .main)
    nonisolated package static let pigChoiceChosenText = ColorResource(name: "PigChoiceChosenText", bundle: .main)
    nonisolated package static let pigChoiceFocusText = ColorResource(name: "PigChoiceFocusText", bundle: .main)
    nonisolated package static let pigChoiceLine = ColorResource(name: "PigChoiceLine", bundle: .main)
    nonisolated package static let pigChoiceText = ColorResource(name: "PigChoiceText", bundle: .main)
    nonisolated package static let pigChoiceTrack = ColorResource(name: "PigChoiceTrack", bundle: .main)
    nonisolated package static let pigControlBoundary = ColorResource(name: "PigControlBoundary", bundle: .main)
    nonisolated package static let pigDanger = ColorResource(name: "PigDanger", bundle: .main)
    nonisolated package static let pigDangerText = ColorResource(name: "PigDangerText", bundle: .main)
    nonisolated package static let pigFillSecondary = ColorResource(name: "PigFillSecondary", bundle: .main)
    nonisolated package static let pigLogoBackingDark = ColorResource(name: "PigLogoBackingDark", bundle: .main)
    nonisolated package static let pigLogoBackingLight = ColorResource(name: "PigLogoBackingLight", bundle: .main)
    nonisolated package static let pigMediaAccent = ColorResource(name: "PigMediaAccent", bundle: .main)
    nonisolated package static let pigMediaCanvas = ColorResource(name: "PigMediaCanvas", bundle: .main)
    nonisolated package static let pigMediaPanel = ColorResource(name: "PigMediaPanel", bundle: .main)
    nonisolated package static let pigMediaSolidPanel = ColorResource(name: "PigMediaSolidPanel", bundle: .main)
    nonisolated package static let pigMediaText = ColorResource(name: "PigMediaText", bundle: .main)
    nonisolated package static let pigOnAccent = ColorResource(name: "PigOnAccent", bundle: .main)
    nonisolated package static let pigRaised = ColorResource(name: "PigRaised", bundle: .main)
    nonisolated package static let pigSecondary = ColorResource(name: "PigSecondary", bundle: .main)
    nonisolated package static let pigSelection = ColorResource(name: "PigSelection", bundle: .main)
    nonisolated package static let pigShadow = ColorResource(name: "PigShadow", bundle: .main)
    nonisolated package static let pigSuccess = ColorResource(name: "PigSuccess", bundle: .main)
    nonisolated package static let pigSuccessText = ColorResource(name: "PigSuccessText", bundle: .main)
    nonisolated package static let pigSurface = ColorResource(name: "PigSurface", bundle: .main)
    nonisolated package static let pigSwitchOffEdge = ColorResource(name: "PigSwitchOffEdge", bundle: .main)
    nonisolated package static let pigSwitchOffFill = ColorResource(name: "PigSwitchOffFill", bundle: .main)
    nonisolated package static let pigText = ColorResource(name: "PigText", bundle: .main)
    nonisolated package static let pigWarning = ColorResource(name: "PigWarning", bundle: .main)
    nonisolated package static let pigWarningText = ColorResource(name: "PigWarningText", bundle: .main)
    nonisolated package static let sportLineArtStroke = ColorResource(name: "SportLineArtStroke", bundle: .main)
}

extension Color {
    nonisolated package static var launchEdge: Color { Color(.launchEdge) }
    nonisolated package static var leagueAFL: Color { Color(.leagueAFL) }
    nonisolated package static var leagueCricket: Color { Color(.leagueCricket) }
    nonisolated package static var leagueEPL: Color { Color(.leagueEPL) }
    nonisolated package static var leagueF1: Color { Color(.leagueF1) }
    nonisolated package static var leagueMLB: Color { Color(.leagueMLB) }
    nonisolated package static var leagueNBA: Color { Color(.leagueNBA) }
    nonisolated package static var leagueNFL: Color { Color(.leagueNFL) }
    nonisolated package static var leagueNRL: Color { Color(.leagueNRL) }
    nonisolated package static var leagueOther: Color { Color(.leagueOther) }
    nonisolated package static var pigAccentText: Color { Color(.pigAccentText) }
    nonisolated package static var pigBorder: Color { Color(.pigBorder) }
    nonisolated package static var pigCanvas: Color { Color(.pigCanvas) }
    nonisolated package static var pigChoiceChosen: Color { Color(.pigChoiceChosen) }
    nonisolated package static var pigChoiceChosenText: Color { Color(.pigChoiceChosenText) }
    nonisolated package static var pigChoiceFocusText: Color { Color(.pigChoiceFocusText) }
    nonisolated package static var pigChoiceLine: Color { Color(.pigChoiceLine) }
    nonisolated package static var pigChoiceText: Color { Color(.pigChoiceText) }
    nonisolated package static var pigChoiceTrack: Color { Color(.pigChoiceTrack) }
    nonisolated package static var pigControlBoundary: Color { Color(.pigControlBoundary) }
    nonisolated package static var pigDanger: Color { Color(.pigDanger) }
    nonisolated package static var pigDangerText: Color { Color(.pigDangerText) }
    nonisolated package static var pigFillSecondary: Color { Color(.pigFillSecondary) }
    nonisolated package static var pigLogoBackingDark: Color { Color(.pigLogoBackingDark) }
    nonisolated package static var pigLogoBackingLight: Color { Color(.pigLogoBackingLight) }
    nonisolated package static var pigMediaAccent: Color { Color(.pigMediaAccent) }
    nonisolated package static var pigMediaCanvas: Color { Color(.pigMediaCanvas) }
    nonisolated package static var pigMediaPanel: Color { Color(.pigMediaPanel) }
    nonisolated package static var pigMediaSolidPanel: Color { Color(.pigMediaSolidPanel) }
    nonisolated package static var pigMediaText: Color { Color(.pigMediaText) }
    nonisolated package static var pigOnAccent: Color { Color(.pigOnAccent) }
    nonisolated package static var pigRaised: Color { Color(.pigRaised) }
    nonisolated package static var pigSecondary: Color { Color(.pigSecondary) }
    nonisolated package static var pigSelection: Color { Color(.pigSelection) }
    nonisolated package static var pigShadow: Color { Color(.pigShadow) }
    nonisolated package static var pigSuccess: Color { Color(.pigSuccess) }
    nonisolated package static var pigSuccessText: Color { Color(.pigSuccessText) }
    nonisolated package static var pigSurface: Color { Color(.pigSurface) }
    nonisolated package static var pigSwitchOffEdge: Color { Color(.pigSwitchOffEdge) }
    nonisolated package static var pigSwitchOffFill: Color { Color(.pigSwitchOffFill) }
    nonisolated package static var pigText: Color { Color(.pigText) }
    nonisolated package static var pigWarning: Color { Color(.pigWarning) }
    nonisolated package static var pigWarningText: Color { Color(.pigWarningText) }
    nonisolated package static var sportLineArtStroke: Color { Color(.sportLineArtStroke) }
}

extension ShapeStyle where Self == Color {
    nonisolated package static var launchEdge: Color { Color(.launchEdge) }
    nonisolated package static var leagueAFL: Color { Color(.leagueAFL) }
    nonisolated package static var leagueCricket: Color { Color(.leagueCricket) }
    nonisolated package static var leagueEPL: Color { Color(.leagueEPL) }
    nonisolated package static var leagueF1: Color { Color(.leagueF1) }
    nonisolated package static var leagueMLB: Color { Color(.leagueMLB) }
    nonisolated package static var leagueNBA: Color { Color(.leagueNBA) }
    nonisolated package static var leagueNFL: Color { Color(.leagueNFL) }
    nonisolated package static var leagueNRL: Color { Color(.leagueNRL) }
    nonisolated package static var leagueOther: Color { Color(.leagueOther) }
    nonisolated package static var pigAccentText: Color { Color(.pigAccentText) }
    nonisolated package static var pigBorder: Color { Color(.pigBorder) }
    nonisolated package static var pigCanvas: Color { Color(.pigCanvas) }
    nonisolated package static var pigChoiceChosen: Color { Color(.pigChoiceChosen) }
    nonisolated package static var pigChoiceChosenText: Color { Color(.pigChoiceChosenText) }
    nonisolated package static var pigChoiceFocusText: Color { Color(.pigChoiceFocusText) }
    nonisolated package static var pigChoiceLine: Color { Color(.pigChoiceLine) }
    nonisolated package static var pigChoiceText: Color { Color(.pigChoiceText) }
    nonisolated package static var pigChoiceTrack: Color { Color(.pigChoiceTrack) }
    nonisolated package static var pigControlBoundary: Color { Color(.pigControlBoundary) }
    nonisolated package static var pigDanger: Color { Color(.pigDanger) }
    nonisolated package static var pigDangerText: Color { Color(.pigDangerText) }
    nonisolated package static var pigFillSecondary: Color { Color(.pigFillSecondary) }
    nonisolated package static var pigLogoBackingDark: Color { Color(.pigLogoBackingDark) }
    nonisolated package static var pigLogoBackingLight: Color { Color(.pigLogoBackingLight) }
    nonisolated package static var pigMediaAccent: Color { Color(.pigMediaAccent) }
    nonisolated package static var pigMediaCanvas: Color { Color(.pigMediaCanvas) }
    nonisolated package static var pigMediaPanel: Color { Color(.pigMediaPanel) }
    nonisolated package static var pigMediaSolidPanel: Color { Color(.pigMediaSolidPanel) }
    nonisolated package static var pigMediaText: Color { Color(.pigMediaText) }
    nonisolated package static var pigOnAccent: Color { Color(.pigOnAccent) }
    nonisolated package static var pigRaised: Color { Color(.pigRaised) }
    nonisolated package static var pigSecondary: Color { Color(.pigSecondary) }
    nonisolated package static var pigSelection: Color { Color(.pigSelection) }
    nonisolated package static var pigShadow: Color { Color(.pigShadow) }
    nonisolated package static var pigSuccess: Color { Color(.pigSuccess) }
    nonisolated package static var pigSuccessText: Color { Color(.pigSuccessText) }
    nonisolated package static var pigSurface: Color { Color(.pigSurface) }
    nonisolated package static var pigSwitchOffEdge: Color { Color(.pigSwitchOffEdge) }
    nonisolated package static var pigSwitchOffFill: Color { Color(.pigSwitchOffFill) }
    nonisolated package static var pigText: Color { Color(.pigText) }
    nonisolated package static var pigWarning: Color { Color(.pigWarning) }
    nonisolated package static var pigWarningText: Color { Color(.pigWarningText) }
    nonisolated package static var sportLineArtStroke: Color { Color(.sportLineArtStroke) }
}

extension UIColor {
    nonisolated package static var launchEdge: UIColor { UIColor(resource: .launchEdge) }
    nonisolated package static var leagueAFL: UIColor { UIColor(resource: .leagueAFL) }
    nonisolated package static var leagueCricket: UIColor { UIColor(resource: .leagueCricket) }
    nonisolated package static var leagueEPL: UIColor { UIColor(resource: .leagueEPL) }
    nonisolated package static var leagueF1: UIColor { UIColor(resource: .leagueF1) }
    nonisolated package static var leagueMLB: UIColor { UIColor(resource: .leagueMLB) }
    nonisolated package static var leagueNBA: UIColor { UIColor(resource: .leagueNBA) }
    nonisolated package static var leagueNFL: UIColor { UIColor(resource: .leagueNFL) }
    nonisolated package static var leagueNRL: UIColor { UIColor(resource: .leagueNRL) }
    nonisolated package static var leagueOther: UIColor { UIColor(resource: .leagueOther) }
    nonisolated package static var pigAccentText: UIColor { UIColor(resource: .pigAccentText) }
    nonisolated package static var pigBorder: UIColor { UIColor(resource: .pigBorder) }
    nonisolated package static var pigCanvas: UIColor { UIColor(resource: .pigCanvas) }
    nonisolated package static var pigChoiceChosen: UIColor { UIColor(resource: .pigChoiceChosen) }
    nonisolated package static var pigChoiceChosenText: UIColor { UIColor(resource: .pigChoiceChosenText) }
    nonisolated package static var pigChoiceFocusText: UIColor { UIColor(resource: .pigChoiceFocusText) }
    nonisolated package static var pigChoiceLine: UIColor { UIColor(resource: .pigChoiceLine) }
    nonisolated package static var pigChoiceText: UIColor { UIColor(resource: .pigChoiceText) }
    nonisolated package static var pigChoiceTrack: UIColor { UIColor(resource: .pigChoiceTrack) }
    nonisolated package static var pigControlBoundary: UIColor { UIColor(resource: .pigControlBoundary) }
    nonisolated package static var pigDanger: UIColor { UIColor(resource: .pigDanger) }
    nonisolated package static var pigDangerText: UIColor { UIColor(resource: .pigDangerText) }
    nonisolated package static var pigFillSecondary: UIColor { UIColor(resource: .pigFillSecondary) }
    nonisolated package static var pigLogoBackingDark: UIColor { UIColor(resource: .pigLogoBackingDark) }
    nonisolated package static var pigLogoBackingLight: UIColor { UIColor(resource: .pigLogoBackingLight) }
    nonisolated package static var pigMediaAccent: UIColor { UIColor(resource: .pigMediaAccent) }
    nonisolated package static var pigMediaCanvas: UIColor { UIColor(resource: .pigMediaCanvas) }
    nonisolated package static var pigMediaPanel: UIColor { UIColor(resource: .pigMediaPanel) }
    nonisolated package static var pigMediaSolidPanel: UIColor { UIColor(resource: .pigMediaSolidPanel) }
    nonisolated package static var pigMediaText: UIColor { UIColor(resource: .pigMediaText) }
    nonisolated package static var pigOnAccent: UIColor { UIColor(resource: .pigOnAccent) }
    nonisolated package static var pigRaised: UIColor { UIColor(resource: .pigRaised) }
    nonisolated package static var pigSecondary: UIColor { UIColor(resource: .pigSecondary) }
    nonisolated package static var pigSelection: UIColor { UIColor(resource: .pigSelection) }
    nonisolated package static var pigShadow: UIColor { UIColor(resource: .pigShadow) }
    nonisolated package static var pigSuccess: UIColor { UIColor(resource: .pigSuccess) }
    nonisolated package static var pigSuccessText: UIColor { UIColor(resource: .pigSuccessText) }
    nonisolated package static var pigSurface: UIColor { UIColor(resource: .pigSurface) }
    nonisolated package static var pigSwitchOffEdge: UIColor { UIColor(resource: .pigSwitchOffEdge) }
    nonisolated package static var pigSwitchOffFill: UIColor { UIColor(resource: .pigSwitchOffFill) }
    nonisolated package static var pigText: UIColor { UIColor(resource: .pigText) }
    nonisolated package static var pigWarning: UIColor { UIColor(resource: .pigWarning) }
    nonisolated package static var pigWarningText: UIColor { UIColor(resource: .pigWarningText) }
    nonisolated package static var sportLineArtStroke: UIColor { UIColor(resource: .sportLineArtStroke) }
}
