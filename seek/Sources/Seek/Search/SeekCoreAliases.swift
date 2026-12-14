import SeekCore

// The ranking engine and its pure model types live in the SeekCore library target.
// These aliases keep the app (and the app-target-compiled test bundle, whose sources
// cannot import SeekCore themselves) referring to the same types by their short names.
typealias AppEntry = SeekCore.AppEntry
typealias FolderEntry = SeekCore.FolderEntry
typealias AppMatcher = SeekCore.AppMatcher
typealias FolderMatcher = SeekCore.FolderMatcher
typealias SearchRanker = SeekCore.SearchRanker
typealias SearchExecutor = SeekCore.SearchExecutor
typealias QueryRanker = SeekCore.QueryRanker
typealias SearchLimits = SeekCore.SearchLimits
typealias SearchScoring = SeekCore.SearchScoring
typealias AbbreviatedPath = SeekCore.AbbreviatedPath
typealias AppzFileIconCache = SeekCore.AppzFileIconCache
