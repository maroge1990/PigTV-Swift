//
//  PigTVMain.swift
//  PigTV
//
//  Restructure (phase 2, PigTV docs/specs/restructure-plan.md): the app target is this entry point, the asset catalog,
//  the app icon and the entitlements. The app itself is `PigTVApp` in the PigKit package (PigKit/Sources/PigKit).

import PigKit
import SwiftUI

@main
enum PigTVMain {
    static func main() {
        PigTVApp.main()
    }
}
