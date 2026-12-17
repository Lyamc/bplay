package app.bplay.data

/** A/V synchronization delays in seconds. */
data class Delays(val audio: Float = 0f, val sub: Float = 0f, val video: Float = 0f)

/** Where a playback delay adjustment is stored. */
enum class DelayScope(val label: String) {
    File("This file"),
    Folder("This folder"),
    Session("This session"),
    Default("Default (all files)"),
}
