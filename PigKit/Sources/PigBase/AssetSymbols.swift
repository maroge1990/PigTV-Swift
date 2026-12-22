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
    nonisolated static let launchEdge = ColorResource(name: "LaunchEdge", bundle: .main)
    nonisolated static let leagueAFL = ColorResource(name: "LeagueAFL", bundle: .main)
    nonisolated static let leagueCricket = ColorResource(name: "LeagueCricket", bundle: .main)
    nonisolated static let leagueEPL = ColorResource(name: "LeagueEPL", bundle: .main)
    nonisolated static let leagueF1 = ColorResource(name: "LeagueF1", bundle: .main)
    nonisolated static let leagueMLB = ColorResource(name: "LeagueMLB", bundle: .main)
    nonisolated static let leagueNBA = ColorResource(name: "LeagueNBA", bundle: .main)
    nonisolated static let leagueNFL = ColorResource(name: "LeagueNFL", bundle: .main)
    nonisolated static let leagueNRL = ColorResource(name: "LeagueNRL", bundle: .main)
    nonisolated static let leagueOther = ColorResource(name: "LeagueOther", bundle: .main)
    nonisolated static let pigAccentText = ColorResource(name: "PigAccentText", bundle: .main)
    nonisolated static let pigBorder = ColorResource(name: "PigBorder", bundle: .main)
    nonisolated static let pigCanvas = ColorResource(name: "PigCanvas", bundle: .main)
    nonisolated static let pigChoiceChosen = ColorResource(name: "PigChoiceChosen", bundle: .main)
    nonisolated static let pigChoiceChosenText = ColorResource(name: "PigChoiceChosenText", bundle: .main)
    nonisolated static let pigChoiceFocusText = ColorResource(name: "PigChoiceFocusText", bundle: .main)
    nonisolated static let pigChoiceLine = ColorResource(name: "PigChoiceLine", bundle: .main)
    nonisolated static let pigChoiceText = ColorResource(name: "PigChoiceText", bundle: .main)
    nonisolated static let pigChoiceTrack = ColorResource(name: "PigChoiceTrack", bundle: .main)
    nonisolated static let pigControlBoundary = ColorResource(name: "PigControlBoundary", bundle: .main)
    nonisolated static let pigDanger = ColorResource(name: "PigDanger", bundle: .main)
    nonisolated static let pigDangerText = ColorResource(name: "PigDangerText", bundle: .main)
    nonisolated static let pigFillSecondary = ColorResource(name: "PigFillSecondary", bundle: .main)
    nonisolated static let pigLogoBackingDark = ColorResource(name: "PigLogoBackingDark", bundle: .main)
    nonisolated static let pigLogoBackingLight = ColorResource(name: "PigLogoBackingLight", bundle: .main)
    nonisolated static let pigMediaAccent = ColorResource(name: "PigMediaAccent", bundle: .main)
    nonisolated static let pigMediaCanvas = ColorResource(name: "PigMediaCanvas", bundle: .main)
    nonisolated static let pigMediaPanel = ColorResource(name: "PigMediaPanel", bundle: .main)
    nonisolated static let pigMediaSolidPanel = ColorResource(name: "PigMediaSolidPanel", bundle: .main)
    nonisolated static let pigMediaText = ColorResource(name: "PigMediaText", bundle: .main)
    nonisolated static let pigOnAccent = ColorResource(name: "PigOnAccent", bundle: .main)
    nonisolated static let pigRaised = ColorResource(name: "PigRaised", bundle: .main)
    nonisolated static let pigSecondary = ColorResource(name: "PigSecondary", bundle: .main)
    nonisolated static let pigSelection = ColorResource(name: "PigSelection", bundle: .main)
    nonisolated static let pigShadow = ColorResource(name: "PigShadow", bundle: .main)
    nonisolated static let pigSuccess = ColorResource(name: "PigSuccess", bundle: .main)
    nonisolated static let pigSurface = ColorResource(name: "PigSurface", bundle: .main)
    nonisolated static let pigSwitchOffEdge = ColorResource(name: "PigSwitchOffEdge", bundle: .main)
    nonisolated static let pigSwitchOffFill = ColorResource(name: "PigSwitchOffFill", bundle: .main)
    nonisolated static let pigText = ColorResource(name: "PigText", bundle: .main)
    nonisolated static let pigWarning = ColorResource(name: "PigWarning", bundle: .main)
    nonisolated static let sportLineArtStroke = ColorResource(name: "SportLineArtStroke", bundle: .main)
}

extension Color {
    nonisolated static var launchEdge: Color { Color(.launchEdge) }
    nonisolated static var leagueAFL: Color { Color(.leagueAFL) }
    nonisolated static var leagueCricket: Color { Color(.leagueCricket) }
    nonisolated static var leagueEPL: Color { Color(.leagueEPL) }
    nonisolated static var leagueF1: Color { Color(.leagueF1) }
    nonisolated static var leagueMLB: Color { Color(.leagueMLB) }
    nonisolated static var leagueNBA: Color { Color(.leagueNBA) }
    nonisolated static var leagueNFL: Color { Color(.leagueNFL) }
    nonisolated static var leagueNRL: Color { Color(.leagueNRL) }
    nonisolated static var leagueOther: Color { Color(.leagueOther) }
    nonisolated static var pigAccentText: Color { Color(.pigAccentText) }
    nonisolated static var pigBorder: Color { Color(.pigBorder) }
    nonisolated static var pigCanvas: Color { Color(.pigCanvas) }
    nonisolated static var pigChoiceChosen: Color { Color(.pigChoiceChosen) }
    nonisolated static var pigChoiceChosenText: Color { Color(.pigChoiceChosenText) }
    nonisolated static var pigChoiceFocusText: Color { Color(.pigChoiceFocusText) }
    nonisolated static var pigChoiceLine: Color { Color(.pigChoiceLine) }
    nonisolated static var pigChoiceText: Color { Color(.pigChoiceText) }
    nonisolated static var pigChoiceTrack: Color { Color(.pigChoiceTrack) }
    nonisolated static var pigControlBoundary: Color { Color(.pigControlBoundary) }
    nonisolated static var pigDanger: Color { Color(.pigDanger) }
    nonisolated static var pigDangerText: Color { Color(.pigDangerText) }
    nonisolated static var pigFillSecondary: Color { Color(.pigFillSecondary) }
    nonisolated static var pigLogoBackingDark: Color { Color(.pigLogoBackingDark) }
    nonisolated static var pigLogoBackingLight: Color { Color(.pigLogoBackingLight) }
    nonisolated static var pigMediaAccent: Color { Color(.pigMediaAccent) }
    nonisolated static var pigMediaCanvas: Color { Color(.pigMediaCanvas) }
    nonisolated static var pigMediaPanel: Color { Color(.pigMediaPanel) }
    nonisolated static var pigMediaSolidPanel: Color { Color(.pigMediaSolidPanel) }
    nonisolated static var pigMediaText: Color { Color(.pigMediaText) }
    nonisolated static var pigOnAccent: Color { Color(.pigOnAccent) }
    nonisolated static var pigRaised: Color { Color(.pigRaised) }
    nonisolated static var pigSecondary: Color { Color(.pigSecondary) }
    nonisolated static var pigSelection: Color { Color(.pigSelection) }
    nonisolated static var pigShadow: Color { Color(.pigShadow) }
    nonisolated static var pigSuccess: Color { Color(.pigSuccess) }
    nonisolated static var pigSurface: Color { Color(.pigSurface) }
    nonisolated static var pigSwitchOffEdge: Color { Color(.pigSwitchOffEdge) }
    nonisolated static var pigSwitchOffFill: Color { Color(.pigSwitchOffFill) }
    nonisolated static var pigText: Color { Color(.pigText) }
    nonisolated static var pigWarning: Color { Color(.pigWarning) }
    nonisolated static var sportLineArtStroke: Color { Color(.sportLineArtStroke) }
}

extension ShapeStyle where Self == Color {
    nonisolated static var launchEdge: Color { Color(.launchEdge) }
    nonisolated static var leagueAFL: Color { Color(.leagueAFL) }
    nonisolated static var leagueCricket: Color { Color(.leagueCricket) }
    nonisolated static var leagueEPL: Color { Color(.leagueEPL) }
    nonisolated static var leagueF1: Color { Color(.leagueF1) }
    nonisolated static var leagueMLB: Color { Color(.leagueMLB) }
    nonisolated static var leagueNBA: Color { Color(.leagueNBA) }
    nonisolated static var leagueNFL: Color { Color(.leagueNFL) }
    nonisolated static var leagueNRL: Color { Color(.leagueNRL) }
    nonisolated static var leagueOther: Color { Color(.leagueOther) }
    nonisolated static var pigAccentText: Color { Color(.pigAccentText) }
    nonisolated static var pigBorder: Color { Color(.pigBorder) }
    nonisolated static var pigCanvas: Color { Color(.pigCanvas) }
    nonisolated static var pigChoiceChosen: Color { Color(.pigChoiceChosen) }
    nonisolated static var pigChoiceChosenText: Color { Color(.pigChoiceChosenText) }
    nonisolated static var pigChoiceFocusText: Color { Color(.pigChoiceFocusText) }
    nonisolated static var pigChoiceLine: Color { Color(.pigChoiceLine) }
    nonisolated static var pigChoiceText: Color { Color(.pigChoiceText) }
    nonisolated static var pigChoiceTrack: Color { Color(.pigChoiceTrack) }
    nonisolated static var pigControlBoundary: Color { Color(.pigControlBoundary) }
    nonisolated static var pigDanger: Color { Color(.pigDanger) }
    nonisolated static var pigDangerText: Color { Color(.pigDangerText) }
    nonisolated static var pigFillSecondary: Color { Color(.pigFillSecondary) }
    nonisolated static var pigLogoBackingDark: Color { Color(.pigLogoBackingDark) }
    nonisolated static var pigLogoBackingLight: Color { Color(.pigLogoBackingLight) }
    nonisolated static var pigMediaAccent: Color { Color(.pigMediaAccent) }
    nonisolated static var pigMediaCanvas: Color { Color(.pigMediaCanvas) }
    nonisolated static var pigMediaPanel: Color { Color(.pigMediaPanel) }
    nonisolated static var pigMediaSolidPanel: Color { Color(.pigMediaSolidPanel) }
    nonisolated static var pigMediaText: Color { Color(.pigMediaText) }
    nonisolated static var pigOnAccent: Color { Color(.pigOnAccent) }
    nonisolated static var pigRaised: Color { Color(.pigRaised) }
    nonisolated static var pigSecondary: Color { Color(.pigSecondary) }
    nonisolated static var pigSelection: Color { Color(.pigSelection) }
    nonisolated static var pigShadow: Color { Color(.pigShadow) }
    nonisolated static var pigSuccess: Color { Color(.pigSuccess) }
    nonisolated static var pigSurface: Color { Color(.pigSurface) }
    nonisolated static var pigSwitchOffEdge: Color { Color(.pigSwitchOffEdge) }
    nonisolated static var pigSwitchOffFill: Color { Color(.pigSwitchOffFill) }
    nonisolated static var pigText: Color { Color(.pigText) }
    nonisolated static var pigWarning: Color { Color(.pigWarning) }
    nonisolated static var sportLineArtStroke: Color { Color(.sportLineArtStroke) }
}

extension UIColor {
    nonisolated static var launchEdge: UIColor { UIColor(resource: .launchEdge) }
    nonisolated static var leagueAFL: UIColor { UIColor(resource: .leagueAFL) }
    nonisolated static var leagueCricket: UIColor { UIColor(resource: .leagueCricket) }
    nonisolated static var leagueEPL: UIColor { UIColor(resource: .leagueEPL) }
    nonisolated static var leagueF1: UIColor { UIColor(resource: .leagueF1) }
    nonisolated static var leagueMLB: UIColor { UIColor(resource: .leagueMLB) }
    nonisolated static var leagueNBA: UIColor { UIColor(resource: .leagueNBA) }
    nonisolated static var leagueNFL: UIColor { UIColor(resource: .leagueNFL) }
    nonisolated static var leagueNRL: UIColor { UIColor(resource: .leagueNRL) }
    nonisolated static var leagueOther: UIColor { UIColor(resource: .leagueOther) }
    nonisolated static var pigAccentText: UIColor { UIColor(resource: .pigAccentText) }
    nonisolated static var pigBorder: UIColor { UIColor(resource: .pigBorder) }
    nonisolated static var pigCanvas: UIColor { UIColor(resource: .pigCanvas) }
    nonisolated static var pigChoiceChosen: UIColor { UIColor(resource: .pigChoiceChosen) }
    nonisolated static var pigChoiceChosenText: UIColor { UIColor(resource: .pigChoiceChosenText) }
    nonisolated static var pigChoiceFocusText: UIColor { UIColor(resource: .pigChoiceFocusText) }
    nonisolated static var pigChoiceLine: UIColor { UIColor(resource: .pigChoiceLine) }
    nonisolated static var pigChoiceText: UIColor { UIColor(resource: .pigChoiceText) }
    nonisolated static var pigChoiceTrack: UIColor { UIColor(resource: .pigChoiceTrack) }
    nonisolated static var pigControlBoundary: UIColor { UIColor(resource: .pigControlBoundary) }
    nonisolated static var pigDanger: UIColor { UIColor(resource: .pigDanger) }
    nonisolated static var pigDangerText: UIColor { UIColor(resource: .pigDangerText) }
    nonisolated static var pigFillSecondary: UIColor { UIColor(resource: .pigFillSecondary) }
    nonisolated static var pigLogoBackingDark: UIColor { UIColor(resource: .pigLogoBackingDark) }
    nonisolated static var pigLogoBackingLight: UIColor { UIColor(resource: .pigLogoBackingLight) }
    nonisolated static var pigMediaAccent: UIColor { UIColor(resource: .pigMediaAccent) }
    nonisolated static var pigMediaCanvas: UIColor { UIColor(resource: .pigMediaCanvas) }
    nonisolated static var pigMediaPanel: UIColor { UIColor(resource: .pigMediaPanel) }
    nonisolated static var pigMediaSolidPanel: UIColor { UIColor(resource: .pigMediaSolidPanel) }
    nonisolated static var pigMediaText: UIColor { UIColor(resource: .pigMediaText) }
    nonisolated static var pigOnAccent: UIColor { UIColor(resource: .pigOnAccent) }
    nonisolated static var pigRaised: UIColor { UIColor(resource: .pigRaised) }
    nonisolated static var pigSecondary: UIColor { UIColor(resource: .pigSecondary) }
    nonisolated static var pigSelection: UIColor { UIColor(resource: .pigSelection) }
    nonisolated static var pigShadow: UIColor { UIColor(resource: .pigShadow) }
    nonisolated static var pigSuccess: UIColor { UIColor(resource: .pigSuccess) }
    nonisolated static var pigSurface: UIColor { UIColor(resource: .pigSurface) }
    nonisolated static var pigSwitchOffEdge: UIColor { UIColor(resource: .pigSwitchOffEdge) }
    nonisolated static var pigSwitchOffFill: UIColor { UIColor(resource: .pigSwitchOffFill) }
    nonisolated static var pigText: UIColor { UIColor(resource: .pigText) }
    nonisolated static var pigWarning: UIColor { UIColor(resource: .pigWarning) }
    nonisolated static var sportLineArtStroke: UIColor { UIColor(resource: .sportLineArtStroke) }
}
