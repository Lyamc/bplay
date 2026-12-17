# BPlay improvements

Feature work delivered in the current player UI:

| # | Improvement | Status | Implementation |
| --- | --- | --- | --- |
| 1 | Restore browser scroll position when navigating back into a folder | done | `AppViewModel.saveBrowseScroll/savedBrowseScroll`, `BrowserScreen` `LaunchedEffect`/`DisposableEffect` + `rememberLazyListState` |
| 2 | Show the item count for the current folder in the browser header | done | `BrowserScreen.kt` item-count line under the breadcrumbs |
| 3 | Show date modified in compact list rows as well as card view | done | `BrowserScreen.kt` `EntryRow` metadata uses `formatDate(entry.mtime)` |
| 4 | Show the share ID on Home share cards | done | `HomeScreen.kt` share card metadata |
| 5 | Add a "Play from start" action to the resume prompt | done | `PlayerScreen.kt` resume dialog action |
| 6 | Cache browse results for instant back/forward navigation | done | `AppViewModel.browseCache`, populated in `loadCoreBrowse` with stale-while-revalidate |
| 7 | Remember audio/subtitle track selection per media | done | `AppPrefs.trackPrefs`, `AppViewModel.rememberTrack/storedTrack`, applied in `playCurrent` and saved from `PlayerScreen` track menus |
| 8 | Add a Refresh button to the browser top bar | done | `BrowserScreen.kt` refresh action |
| 9 | Ask for confirmation before deleting a saved share | done | `HomeScreen.kt` confirmation dialog |
| 10 | Show playback position and duration on the Home now-playing card | done | `HomeScreen.NowPlayingCard` `formatTime(position)` / `formatTime(duration)` |
