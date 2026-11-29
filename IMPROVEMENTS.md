# BPlay — 10 improvements

| # | Improvement | Status | Evidence |
|---|---|---|---|
| 1 | Restore the browser scroll position when navigating back into a folder | done | `AppViewModel.saveBrowseScroll/savedBrowseScroll`, `BrowserScreen` `LaunchedEffect`/`DisposableEffect` + `rememberLazyListState` |
| 2 | Show the item count for the current folder in the browser header | done | `BrowserScreen.kt` — `"{n} items"` line under breadcrumbs (verified on device: `55 items`) |
| 3 | Show date modified in the compact list rows (not only card view) | done | `BrowserScreen.kt` `EntryRow` metadata uses `formatDate(entry.mtime)` (verified: `Folder · 06 Oct 2026`) |
| 4 | Show the share ID on Home share cards for easier troubleshooting | done | `HomeScreen.kt` `ID: ${share.id}` |
| 5 | Add a "Play from start" action to the resume prompt | done | `PlayerScreen.kt` `TextButton ... "Play from start"` |
| 6 | Cache browse results so back/forward navigation is instant (stale-while-revalidate) | done | `AppViewModel.browseCache` populated in `loadCoreBrowse`, shown before fetch |
| 7 | Remember audio/subtitle track selection per media | done | `AppPrefs.trackPrefs`, `AppViewModel.rememberTrack/storedTrack`, applied in `playCurrent`, saved from `PlayerScreen` track menus |
| 8 | Add a dedicated Refresh icon button in the browser top bar | done | `BrowserScreen.kt` `contentDescription = "Refresh"` (verified on device) |
| 9 | Ask for confirmation before deleting a saved share | done | `HomeScreen.kt` `confirmDeleteShare` second `AlertDialog` |
| 10 | Show playback position/duration on the Home now-playing card | done | `HomeScreen.NowPlayingCard` `formatTime(position) / formatTime(duration)` |

Verification: `assembleDebug` → BUILD SUCCESSFUL; APK installed and verified on a physical device over adb.
