import Foundation

/// Which Supabase project the app talks to. Builds run from Xcode (Debug) use the
/// development database; TestFlight and the App Store (Release) use production.
/// The keys are the public ones: safe to ship in the app, and limited by the tables'
/// access rules. Never put a secret key here.
enum SupabaseConfig {
    #if DEBUG
    static let url = URL(string: "https://zncdbuvgeufqkqbpsqbe.supabase.co")!
    static let publicKey = "sb_publishable_uf159U9dPo0VSvydEa3rcQ_jjkn7vUr"
    #else
    static let url = URL(string: "https://nlugowdxamlfrfyfygjd.supabase.co")!
    static let publicKey = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im5sdWdvd2R4YW1sZnJmeWZ5Z2pkIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzM2MzYyMjEsImV4cCI6MjA4OTIxMjIyMX0.payarzOJvXLApDMTc34h7rZmnThixvFsOshIKnFbPjo"
    #endif
}
