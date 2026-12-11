import Foundation

/// File name and content type of the audio part when uploading to Groq, depending on the file extension.
enum AudioUpload {
    static func formPart(forPathExtension ext: String) -> (fileName: String, contentType: String) {
        switch ext.lowercased() {
        case "m4a": return ("audio.m4a", "audio/mp4")
        default: return ("audio.wav", "audio/wav")
        }
    }
}
