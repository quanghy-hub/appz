import DictationCore

// The pure Foundation-only decision logic lives in the DictationCore library target.
// These aliases keep the app (and the app-target-compiled test bundle, whose sources
// cannot import DictationCore themselves) referring to the same types by their short names.
typealias EngineKind = DictationCore.EngineKind
typealias TranscriptUpdate = DictationCore.TranscriptUpdate
typealias EngineSelection = DictationCore.EngineSelection
typealias DictationError = DictationCore.DictationError
typealias AudioPCM = DictationCore.AudioPCM
typealias TranscriptionEngine = DictationCore.TranscriptionEngine
typealias TranscriptPolisher = DictationCore.TranscriptPolisher
typealias TriggerMode = DictationCore.TriggerMode
typealias OnceResumeBox = DictationCore.OnceResumeBox
typealias SpeechAccess = DictationCore.SpeechAccess
typealias MicrophoneAuthorization = DictationCore.MicrophoneAuthorization
typealias SettingsPermissionState = DictationCore.SettingsPermissionState
typealias DictationPermissionMapping = DictationCore.DictationPermissionMapping
typealias GeminiFrameParsing = DictationCore.GeminiFrameParsing
