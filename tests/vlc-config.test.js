const { test } = require("node:test");
const {
  api,
  packageJson,
  assert,
  childProcess,
  config,
  fs,
  os,
  parseJsonc,
  path,
  sourceHasStatusBarCommand,
  textDocument,
} = require("./helpers");
const { readAppControllerSource } = require("./lib/app-controller-source");



test("VLC defaults disable VLC's own always-on-top mode", () => {
  const vlcSetupSource = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_setup.ahk"), "utf8");

  assert.match(vlcSetupSource, /"video-on-top",\s*"0"/u);
  assert.match(vlcSetupSource, /static ApplyConfig\(allowWhileRunning := false\)/u);
  assert.match(vlcSetupSource, /this\.ApplyConfig\(true\)/u);
  assert.match(vlcSetupSource, /"http-port",\s*"8080"/u);
});

test("VLC disables filename autodetection and relies on exact TypeMate subtitle loading", () => {
  const vlcSetupSource = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_setup.ahk"), "utf8");

  assert.match(vlcSetupSource, /"sub-autodetect-file",\s*"0"/u);
  assert.match(vlcSetupSource, /"sub-autodetect-fuzzy",\s*"0"/u);
  assert.doesNotMatch(vlcSetupSource, /"sub-autodetect-file",\s*"1"/u);
  assert.doesNotMatch(vlcSetupSource, /"sub-autodetect-fuzzy",\s*"[1-4]"/u);
  assert.match(vlcSetupSource, /"sub-autodetect-path",\s*"\., \.\\subtitles, \.\\subs"/u);
  assert.doesNotMatch(vlcSetupSource, /sub-autodetect-path[\s\S]{0,80}?VlcSubtitlesDir/u);
});

test("VLC exact-subtitle fallback disables stale autodetection in a running process", () => {
  const vlcControllerSource = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const fallbackStart = vlcControllerSource.indexOf("    static OpenMediaWithSubtitleFile");
  const fallbackEnd = vlcControllerSource.indexOf("    static WithSubtitleFallbackSession", fallbackStart);
  const fallback = vlcControllerSource.slice(fallbackStart, fallbackEnd);

  assert.ok(fallbackStart >= 0 && fallbackEnd > fallbackStart);
  assert.match(
    fallback,
    /"sub-file=" subFile\)[\s\S]*?"no-sub-autodetect-file"\)[\s\S]*?"sub-autodetect-fuzzy=0"\)/u,
  );
});

test("VLC managed opens disable stale autodetection in a running process", () => {
  const appControllerSource = readAppControllerSource();
  const launchStart = appControllerSource.indexOf("    static LaunchVlcMedia");
  const launchEnd = appControllerSource.indexOf("    static SuppressPlaybackChoiceForPath", launchStart);
  const launch = appControllerSource.slice(launchStart, launchEnd);

  assert.ok(launchStart >= 0 && launchEnd > launchStart);
  assert.match(
    launch,
    /--one-instance --no-playlist-enqueue[\s\S]*?--no-sub-autodetect-file --sub-autodetect-fuzzy=0/u,
  );
  assert.match(
    launch,
    /command \.= ' "' mediaPath '" :no-sub-autodetect-file :sub-autodetect-fuzzy=0'/u,
  );
  assert.match(launch, /command \.= ' --sub-file="' subtitlePath '"'/u);
  assert.match(launch, /itemSubtitleOption := ' ":sub-file=' subtitlePath '"'/u);
  const mediaItemOptionsIndex = launch.indexOf("command .= ' \"' mediaPath");
  assert.ok(launch.indexOf("--no-sub-autodetect-file") < launch.indexOf("Run(command)"));
  assert.ok(mediaItemOptionsIndex > 0 && launch.lastIndexOf(":no-sub-autodetect-file") > mediaItemOptionsIndex);
  assert.ok(launch.indexOf("itemSubtitleOption", mediaItemOptionsIndex) > mediaItemOptionsIndex);
});

test("VLC subtitle loader attaches and selects only the exact target track transactionally", () => {
  const vlcControllerSource = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const loadStart = vlcControllerSource.indexOf("    static LoadSubtitle");
  const loadEnd = vlcControllerSource.indexOf("    static CapturePlaybackPositionSnapshot", loadStart);
  const loadSubtitle = vlcControllerSource.slice(loadStart, loadEnd);
  const waitStart = vlcControllerSource.indexOf("    static WaitForSubtitleTrack");
  const waitEnd = vlcControllerSource.indexOf("    static CapturePlaybackPositionSnapshot", waitStart);
  const waitForSubtitle = vlcControllerSource.slice(waitStart, waitEnd);
  const addStart = vlcControllerSource.indexOf("    static AddSubtitleTrackAndSelect");
  const addEnd = vlcControllerSource.indexOf("    static OpenMediaWithSubtitleFile", addStart);
  const addSubtitle = vlcControllerSource.slice(addStart, addEnd);
  const fallbackStart = vlcControllerSource.indexOf("    static OpenMediaWithSubtitleFile");
  const fallbackEnd = vlcControllerSource.indexOf("    static WithSubtitleFallbackSession", fallbackStart);
  const fallback = vlcControllerSource.slice(fallbackStart, fallbackEnd);

  assert.ok(loadStart >= 0 && loadEnd > loadStart && waitStart >= 0 && waitEnd > waitStart);
  assert.match(
    vlcControllerSource,
    /static LoadSubtitle\(subtitlePath, allowFallback := false, mediaPathHint := "", expectedMedia := ""\)/u,
  );
  assert.doesNotMatch(loadSubtitle, /if !allowFallback/u);
  const exactSessionGuardIndex = loadSubtitle.indexOf('positionSnapshot.playlistId = ""');
  const reusableTrackIndex = loadSubtitle.indexOf("sessionTrackId := this.ReusableSubtitleSessionTrack(");
  const observedTrackIndex = loadSubtitle.indexOf("existingTrackId := this.SubtitleTrackIdForPath(");
  const addTrackIndex = loadSubtitle.indexOf("trackId := this.AddSubtitleTrackAndSelect(");
  assert.ok(exactSessionGuardIndex > 0);
  assert.ok(
    exactSessionGuardIndex < reusableTrackIndex &&
      reusableTrackIndex < observedTrackIndex &&
      observedTrackIndex < addTrackIndex,
  );
  assert.match(
    loadSubtitle,
    /positionSnapshot\.mediaKey = ""\s*\r?\n\s*\|\| positionSnapshot\.playlistId = ""\s*\r?\n\s*\|\| !this\.CurrentMediaMatchesSnapshot\(positionSnapshot, xmlTimeoutMs\)[\s\S]*?throw Error\("VLC не подтвердил точную медиасессию\."\)/u,
  );
  assert.ok(
    loadSubtitle.indexOf("operationSession,", addTrackIndex) > addTrackIndex &&
      loadSubtitle.indexOf("subtitleRevision", addTrackIndex) > addTrackIndex,
  );
  assert.doesNotMatch(loadSubtitle, /LatestSubtitleTrackId/u);
  assert.doesNotMatch(waitForSubtitle, /LatestSubtitleTrackId/u);
  assert.doesNotMatch(vlcControllerSource, /SelectLatestSubtitleTrack|LatestSubtitleTrackId|CountSubtitleTracks/u);
  assert.match(loadSubtitle, /AddSubtitleTrackAndSelect\(/u);
  assert.match(loadSubtitle, /if \(allowFallback[\s\S]*?IsUnobservedSubtitleAttachError\(err\)/u);
  assert.match(loadSubtitle, /fallbackSnapshot := this\.CapturePlaybackPositionSnapshot\(xmlTimeoutMs\)/u);
  assert.match(loadSubtitle, /CurrentMediaMatchesSnapshot\(fallbackSnapshot/u);
  assert.match(loadSubtitle, /BeginSubtitleFallback\(fallbackSnapshot, subtitlePath\)/u);
  assert.match(loadSubtitle, /OpenMediaWithSubtitleFile\(/u);
  assert.match(vlcControllerSource, /static AbortSubtitleWait\(/u);
  assert.match(vlcControllerSource, /subtitleWaitGeneration/u);
  assert.match(addSubtitle, /subtitleInput := subtitlePath/u);
  assert.doesNotMatch(addSubtitle, /MediaInputMrl\(subtitlePath\)/u);
  assert.match(vlcControllerSource, /addsubtitle&val=" this\.UrlEncode\(subtitleInput\)/u);
  assert.match(vlcControllerSource, /before := this\.CaptureSubtitleTrackSnapshot\(xmlTimeoutMs\)/u);
  assert.doesNotMatch(addSubtitle, /RestorePlaybackPositionSnapshot|ForceResume|pl_forcepause/u);
  assert.match(
    addSubtitle,
    /before := this\.CaptureSubtitleTrackSnapshot\(xmlTimeoutMs\)[\s\S]*?StatusXmlMatchesSnapshot\(before\.xmlText, positionSnapshot\)[\s\S]*?SubtitleOperationIsCurrent\(subtitleOperationGeneration, operationSession\)[\s\S]*?SendStatusCommand\("addsubtitle&val="/u,
  );
  const addSnapshotGuardIndex = addSubtitle.indexOf("StatusXmlMatchesSnapshot(before.xmlText, positionSnapshot)");
  const addMutationIndex = addSubtitle.indexOf('SendStatusCommand("addsubtitle&val="');
  assert.ok(addSnapshotGuardIndex > 0 && addMutationIndex > addSnapshotGuardIndex);
  assert.doesNotMatch(addSubtitle.slice(addSnapshotGuardIndex, addMutationIndex), /Sleep\(/u);
  assert.match(
    addSubtitle,
    /selectedTrackId = ""[\s\S]*?CurrentMediaMatchesSnapshot\(positionSnapshot, xmlTimeoutMs\)[\s\S]*?RememberSubtitleSessionTrack/u,
  );
  assert.match(vlcControllerSource, /this\.NewSubtitleTrackId\(after, previousTrackIds, subtitlePath\)/u);
  assert.match(vlcControllerSource, /newTrackIds\.Length = 1/u);
  assert.match(vlcControllerSource, /static SelectSubtitleTrackAndVerify\(/u);
  const selectStart = vlcControllerSource.indexOf("    static SelectSubtitleTrackAndVerify");
  const selectEnd = vlcControllerSource.indexOf("    static SubtitleTrackIdForPath", selectStart);
  const selectAndVerify = vlcControllerSource.slice(selectStart, selectEnd);
  const selectSnapshotGuardIndex = selectAndVerify.indexOf("StatusXmlMatchesSnapshot(before.xmlText, expectedMedia)");
  const selectMutationIndex = selectAndVerify.indexOf("this.SelectSubtitleTrack(trackId, false, operationSession)");
  assert.ok(selectSnapshotGuardIndex > 0 && selectMutationIndex > selectSnapshotGuardIndex);
  assert.doesNotMatch(selectAndVerify.slice(selectSnapshotGuardIndex, selectMutationIndex), /Sleep\(/u);
  assert.match(
    vlcControllerSource,
    /static SelectSubtitleTrack\(trackId, verifyExists := true, operationSession := ""\)[\s\S]*?ProcessSessionIsCurrent\(operationSession\)[\s\S]*?SendCommand\("subtitle_track&val=" trackId, 120\)/u,
  );
  assert.match(vlcControllerSource, /snapshot\.selectedId = "" \|\| snapshot\.selectedId = trackId/u);
  assert.match(vlcControllerSource, /if !snapshot\.ok\s*\r?\n\s*return false/u);
  assert.match(loadSubtitle, /ReusableSubtitleSessionTrack[\s\S]*?SubtitleTrackIdForPath[\s\S]*?AddSubtitleTrackAndSelect/u);
  assert.match(
    loadSubtitle,
    /return this\.ConfirmedSubtitleLoadResult\(sessionTrackId, positionSnapshot, xmlTimeoutMs\)/u,
  );
  assert.match(
    loadSubtitle,
    /return this\.ConfirmedSubtitleLoadResult\(existingTrackId, positionSnapshot, xmlTimeoutMs\)/u,
  );
  assert.match(
    loadSubtitle,
    /return this\.ConfirmedSubtitleLoadResult\(trackId, positionSnapshot, xmlTimeoutMs\)/u,
  );
  assert.match(
    vlcControllerSource,
    /static SubtitleLoadResult\(trackId, playlistId\)[\s\S]*?return \{\s*trackId: trackId,\s*playlistId: playlistId\s*\}/u,
  );
  assert.match(vlcControllerSource, /static OpenMediaWithSubtitleFile\(mediaPath, subtitlePath/u);
  assert.match(fallback, /subFile := StrReplace\(subtitlePath,[^\r\n]*"\/"\)/u);
  assert.match(
    fallback,
    /command := "in_play&input=" this\.UrlEncode\(mrl\)\s*\r?\n\s*\. "&option=" this\.UrlEncode\("sub-file=" subFile\)/u,
  );
  assert.match(fallback, /option=" this\.UrlEncode\("start-time=" this\.FormatNumber\(playbackSecond\)\)/u);
  assert.match(
    fallback,
    /WaitForExactMedia\(\s*mediaPath,\s*previousPlaylistId,\s*2200,\s*operationSession,\s*fallbackTimelineToken\s*\)/u,
  );
  assert.match(
    fallback,
    /WaitForConfiguredSubtitleTrack\(\s*subtitlePath,\s*replacementSnapshot,[\s\S]*?subtitleOperationGeneration\s*\)/u,
  );
  assert.doesNotMatch(fallback, /AddSubtitleTrackAndSelect\(|addsubtitle&val=/u);
  assert.match(vlcControllerSource, /static WaitForSubtitleTrack\(/u);
  assert.doesNotMatch(vlcControllerSource, /ReloadPlaybackWithSubtitle\(/u);
  assert.match(vlcControllerSource, /CapturePlaybackPositionSnapshot\(/u);
  assert.match(vlcControllerSource, /RestorePlaybackPositionSnapshot\(/u);
  assert.match(
    fallback,
    /desiredTimeline := this\.PlaybackPositionSnapshotAtTick\(positionSnapshot\)[\s\S]*?desiredTimeline\.playlistId := fallbackPlaylistId[\s\S]*?RestorePlaybackPositionSnapshot\(\s*desiredTimeline,\s*fallbackPlaylistId,\s*operationSession,\s*pausedCurrent\s*\)/u,
  );
  assert.match(
    vlcControllerSource,
    /if IsObject\(operationError\) \{[\s\S]*?WithSubtitleFallbackSession\(operationError, fallbackPlaylistId\)[\s\S]*?throw operationError/u,
  );
  assert.match(vlcControllerSource, /static SubtitleTrackKeyForPath\(subtitlePath\)[\s\S]*?typemate-\[0-9a-f\]/u);
  assert.match(vlcControllerSource, /static SubtitleCategoryMatchesKey\(category,\s*key\)/u);
  assert.match(
    vlcControllerSource,
    /leaf\.getAttribute\("id"\) = playlistId[\s\S]*?leaf\.getAttribute\("current"\)[\s\S]*?= "current"/u,
  );
});

test("VLC subtitle cancellation uses the shared generation guard and classifies detailed reasons", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const guardStart = source.indexOf("    static SubtitleOperationIsCurrent");
  const guardEnd = source.indexOf("    static MarkHttpFailure", guardStart);
  const guards = source.slice(guardStart, guardEnd);

  assert.ok(guardStart >= 0 && guardEnd > guardStart);
  assert.match(
    guards,
    /static SubtitleOperationIsCurrent\(generation, operationSession := ""\)[\s\S]*?generation = this\.subtitleWaitGeneration[\s\S]*?ProcessSessionIsCurrent\(operationSession\)/u,
  );
  assert.match(
    guards,
    /static IsSubtitleOperationCancelledError\(err\)[\s\S]*?InStr\(err\.Message, "Загрузка субтитров отменена"\) = 1/u,
  );
  assert.doesNotMatch(guards, /err\.Message\s*=\s*"Загрузка субтитров отменена\."/u);
  assert.match(source, /throw Error\("Загрузка субтитров отменена: VLC восстанавливает позицию\."\)/u);
});

test("VLC XML response bytes are decoded explicitly as UTF-8", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const requestStart = source.indexOf("    static _SendVlcRequest");
  const requestEnd = source.indexOf("    static _ParseStatusFields", requestStart);
  const request = source.slice(requestStart, requestEnd);
  const bodyIndex = request.indexOf("stream.Write(req.ResponseBody)");
  const charsetIndex = request.indexOf('stream.Charset := "utf-8"');
  const fallbackIndex = request.indexOf("return req.ResponseText");

  assert.ok(requestStart >= 0 && requestEnd > requestStart);
  assert.ok(bodyIndex >= 0 && charsetIndex > bodyIndex);
  assert.ok(fallbackIndex > charsetIndex);
  assert.doesNotMatch(request.slice(0, bodyIndex), /return req\.ResponseText/u);
});

test("VLC subtitle session preserves exact media, fractional time, and playback state", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const restoreStart = source.indexOf("    static RestorePlaybackPositionSnapshot");
  const restoreEnd = source.indexOf("    static OpenMedia(mediaPath", restoreStart);
  const restorePlayback = source.slice(restoreStart, restoreEnd);
  const sessionGuardIndex = restorePlayback.indexOf("statusPlaylistId :=");
  const timelineGuardIndex = restorePlayback.indexOf("currentTimeline := this.PlaybackTimelineSnapshotFromSession(");
  const setStateIndex = restorePlayback.indexOf("SetPlaybackState(wasPlaying, session.status)");
  const scheduleSeekIndex = restorePlayback.indexOf("return this.ScheduleSeekToSecond(");

  assert.match(source, /playbackRestoreToleranceSeconds := 0\.75/u);
  assert.match(source, /snapshot\.playbackSecond := this\.PrecisePlaybackSecond\(status\)/u);
  assert.match(source, /return length \* this\.Clamp\(position, 0, 1\)/u);
  assert.match(source, /static SeekAbsoluteSeconds\(seconds, userAction := false\)[\s\S]*?seconds := seconds \+ 0/u);
  assert.doesNotMatch(source, /static SeekAbsoluteSeconds\(seconds, userAction := false\)[\s\S]{0,100}?Round\(/u);
  assert.match(source, /static ScheduleSeekToSecond[\s\S]*?if \(seconds < 0\)/u);
  assert.doesNotMatch(source, /playbackSecond <= 2|startSeconds > 2|seconds <= 2/u);
  assert.match(
    source,
    /if \(media\.path = ""\)\s*\r?\n\s*return false[\s\S]*?if \(AppUtil\.PathKey\(media\.path\) != targetPathKey\) \{[\s\S]*?RetireScheduledSeek\(token\)/u,
  );
  assert.match(source, /Abs\(currentSeconds - targetSeconds\) <= this\.playbackRestoreToleranceSeconds/u);
  assert.match(source, /RestorePlaybackPositionSnapshot[\s\S]*?SetPlaybackState\(wasPlaying, session\.status\)/u);
  assert.match(
    restorePlayback,
    /static RestorePlaybackPositionSnapshot\(snapshot, expectedPlaylistId := "", operationSession := "",\s*expectedCurrentTimeline := ""\)[\s\S]*?if \(expectedPlaylistId = ""\)\s*\r?\n\s*return false/u,
  );
  assert.match(
    restorePlayback,
    /currentPlaylistId != "" && currentPlaylistId != expectedPlaylistId[\s\S]*?statusPlaylistId != "" && statusPlaylistId != expectedPlaylistId/u,
  );
  assert.ok(
    sessionGuardIndex > 0 &&
      timelineGuardIndex > sessionGuardIndex &&
      timelineGuardIndex < setStateIndex &&
      timelineGuardIndex < scheduleSeekIndex,
  );
  assert.match(
    restorePlayback,
    /currentTimeline := this\.PlaybackTimelineSnapshotFromSession\(currentMedia, session\.status\)[\s\S]*?IsObject\(expectedCurrentTimeline\)[\s\S]*?PlaybackTimelineSnapshotsMatch\(\s*expectedCurrentTimeline,\s*currentTimeline,\s*1\.5,\s*0\.3\s*\)[\s\S]*?return false/u,
  );
  assert.match(
    restorePlayback,
    /ScheduleSeekToSecond\(\s*mediaPath,\s*playbackSecond,\s*true,\s*wasPlaying,\s*expectedPlaylistId,\s*operationSession,\s*currentTimeline\s*\)/u,
  );
  assert.match(source, /static SetPlaybackState\(shouldPlay, status := unset\)/u);
  assert.doesNotMatch(source, /seekRestorePlaybackState|seekResumeAfterSuccess/u);
  assert.match(
    source,
    /restorePlaybackState := keepPausedUntilSeeked[\s\S]*?resumeAfterSuccess := resumeAfterSeek && keepPausedUntilSeeked/u,
  );
  assert.match(source, /subtitleFallbackCooldownMs := 30000/u);
  assert.match(
    source,
    /fallbackKey := snapshot\.mediaKey "\|" AppUtil\.PathKey\(subtitlePath\) "\|" subtitleRevision/u,
  );
  assert.match(source, /expectedPlaylistId[\s\S]*?media\.playlistId != expectedPlaylistId/u);
  assert.match(
    source,
    /static OpenMedia\(mediaPath[\s\S]*?command := "in_play&input="[\s\S]*?BeginSubtitleFallbackTimelineTransaction\([\s\S]*?dispatchAccepted := this\.SendCommand\(command, 350, true\)[\s\S]*?WaitForExactMedia\([\s\S]*?timelineToken[\s\S]*?throw Error\(dispatchAccepted[\s\S]*?VLC HTTP недоступен/u,
  );
});

test("VLC media opens and scheduled seeks are bound to one confirmed playlist session", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const waitStart = source.indexOf("    static WaitForExactMedia");
  const waitEnd = source.indexOf("    static BeginSubtitleFallback", waitStart);
  const waitForExactMedia = source.slice(waitStart, waitEnd);
  const openStart = source.indexOf("    static OpenMedia(mediaPath");
  const openEnd = source.indexOf("    static MediaInputMrl", openStart);
  const openMedia = source.slice(openStart, openEnd);
  const fallbackStart = source.indexOf("    static OpenMediaWithSubtitleFile");
  const fallbackEnd = source.indexOf("    static WaitForSubtitleTrack", fallbackStart);
  const fallback = source.slice(fallbackStart, fallbackEnd);

  assert.match(
    openMedia,
    /static OpenMedia\(mediaPath, startSeconds := -1, keepPausedUntilSeeked := false, resumeAfterSeek := false,\s*sourcePrecondition := "", operationGuard := ""\)/u,
  );
  assert.match(waitForExactMedia, /currentKey != targetKey[\s\S]*?media\.playlistId = "" \|\| media\.playlistId = previousPlaylistId/u);
  assert.match(waitForExactMedia, /return media/u);
  assert.doesNotMatch(waitForExactMedia, /return true/u);
  assert.ok(openMedia.indexOf("previousPlaylistId") < openMedia.indexOf('SendCommand(command, 350, true)'));
  assert.match(openMedia, /option=" this\.UrlEncode\("start-time=" this\.FormatNumber\(startSeconds\)\)/u);
  assert.match(
    openMedia,
    /if keepPausedUntilSeeked \|\| !resumeAfterSeek[\s\S]*?option=" this\.UrlEncode\("start-paused"\)[\s\S]*?option=" this\.UrlEncode\("no-start-paused"\)/u,
  );
  assert.match(
    openMedia,
    /openedMedia := this\.WaitForExactMedia\(\s*mediaPath,\s*previousPlaylistId,\s*2800,\s*operationSession,\s*timelineToken\s*\)/u,
  );
  assert.match(
    openMedia,
    /FinalizeOpenMediaTimelineTransaction\(\s*timelineToken,\s*sourcePrecondition,\s*mediaPath,\s*openedMedia\.playlistId/u,
  );
  assert.match(
    openMedia,
    /static FinalizeOpenMediaTimelineTransaction[\s\S]*?ScheduleSeekToSecond\([\s\S]*?expectedPlaylistId/u,
  );
  assert.match(openMedia, /return openedMedia/u);
  const previousSnapshotIndex = openMedia.indexOf("previousSession := this.GetCurrentSessionSnapshot()");
  const firstSourcePreconditionIndex = openMedia.indexOf(
    "!this.PlaybackTimelineSnapshotIsCurrent(",
    previousSnapshotIndex,
  );
  const secondSourcePreconditionIndex = openMedia.indexOf(
    "!this.PlaybackTimelineSnapshotIsCurrent(",
    firstSourcePreconditionIndex + 1,
  );
  const commandIndex = openMedia.indexOf('command := "in_play&input="', secondSourcePreconditionIndex);
  const beginTimelineIndex = openMedia.indexOf(
    "timelineToken := this.BeginSubtitleFallbackTimelineTransaction(",
    commandIndex,
  );
  const mutationIndex = openMedia.indexOf(
    "dispatchAccepted := this.SendCommand(command, 350, true)",
    beginTimelineIndex,
  );
  const operationGuardIndex = openMedia.lastIndexOf(
    "if !this.OperationGuardIsCurrent(operationGuard)",
    mutationIndex,
  );
  assert.ok(
    previousSnapshotIndex > 0 &&
      firstSourcePreconditionIndex > previousSnapshotIndex &&
      secondSourcePreconditionIndex > firstSourcePreconditionIndex &&
      commandIndex > secondSourcePreconditionIndex &&
      beginTimelineIndex > commandIndex &&
      operationGuardIndex > beginTimelineIndex &&
      mutationIndex > operationGuardIndex,
  );
  assert.ok((openMedia.match(/OperationGuardIsCurrent\(operationGuard\)/gu) || []).length >= 6);
  assert.match(
    source,
    /static OperationGuardIsCurrent\(operationGuard := ""\)[\s\S]*?try return operationGuard\.Call\(\)[\s\S]*?return false/u,
  );
  assert.ok(
    openMedia.indexOf('SendCommand("pl_forcepause", 180, true)') >
      openMedia.indexOf("openedMedia := this.WaitForExactMedia"),
  );
  const configuredTrackIndex = fallback.indexOf("selectedTrackId := this.WaitForConfiguredSubtitleTrack(");
  const cleanupPauseIndex = fallback.indexOf('this.SendCommand("pl_forcepause", 180, true)', configuredTrackIndex);
  assert.ok(configuredTrackIndex > 0 && cleanupPauseIndex > configuredTrackIndex);
  assert.match(source, /m\["currentplid"\] := Trim\(match\[1\]\)/u);
  assert.match(
    source,
    /exactObservedIdentity := \(baselineMedia\.path != ""[\s\S]*?baselineMedia\.playlistId = statusPlaylistId[\s\S]*?expectedPlaylistId = "" \|\| baselineMedia\.playlistId = expectedPlaylistId/u,
  );
  assert.match(
    source,
    /if knownIdentityMismatch\s*\r?\n\s*return false[\s\S]*?if exactObservedIdentity \{[\s\S]*?expectedPlaylistId := baselineMedia\.playlistId[\s\S]*?else if \(!keepPausedUntilSeeked \|\| expectedPlaylistId = ""\)[\s\S]*?return false/u,
  );
  assert.match(
    source,
    /static TryScheduledSeek[\s\S]*?if \(expectedPlaylistId = ""\) \{[\s\S]*?RetireScheduledSeek\(token\)[\s\S]*?return false/u,
  );
  assert.match(source, /statusPlaylistId = "" \|\| statusPlaylistId != expectedPlaylistId/u);
  assert.match(
    fallback,
    /openedMedia := this\.WaitForExactMedia\([\s\S]*?fallbackTimelineToken[\s\S]*?fallbackPlaylistId := openedMedia\.playlistId[\s\S]*?WaitForManagedReplacementTimeline\([\s\S]*?fallbackTimelineToken[\s\S]*?WaitForConfiguredSubtitleTrack\(/u,
  );
  assert.doesNotMatch(fallback, /AddSubtitleTrackAndSelect\(|addsubtitle&val=/u);
});

test("VLC process generations invalidate playlist, track, and delayed-action state", () => {
  const vlcControllerSource = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const appControllerSource = readAppControllerSource();
  const resetStart = vlcControllerSource.indexOf("    static ResetProcessSessionState");
  const resetEnd = vlcControllerSource.indexOf("    static LoadSubtitle", resetStart);
  const vlcReset = vlcControllerSource.slice(resetStart, resetEnd);
  const appResetStart = appControllerSource.indexOf("    static ResetVlcProcessGenerationState");
  const appResetEnd = appControllerSource.indexOf("    static _OnVlcExistAndCreate", appResetStart);
  const appReset = appControllerSource.slice(appResetStart, appResetEnd);
  const observeStart = appControllerSource.indexOf("    static ObserveVlcProcessGeneration");
  const observeEnd = appControllerSource.indexOf("    static ResetVlcProcessGenerationState", observeStart);
  const observe = appControllerSource.slice(observeStart, observeEnd);
  const loadStart = appControllerSource.indexOf("    static TryLoadActiveSubtitleIntoVlc");
  const loadEnd = appControllerSource.indexOf("    static RecordSubtitleLoadFailure", loadStart);
  const subtitleLoad = appControllerSource.slice(loadStart, loadEnd);
  const playbackChoiceStart = appControllerSource.indexOf("    static OpenVlcPlaybackChoice");
  const playbackChoiceEnd = appControllerSource.indexOf("    static LaunchVlcMedia", playbackChoiceStart);
  const playbackChoice = appControllerSource.slice(playbackChoiceStart, playbackChoiceEnd);

  assert.ok(resetStart >= 0 && resetEnd > resetStart && appResetStart >= 0 && appResetEnd > appResetStart);
  assert.match(vlcReset, /CancelScheduledSeek\(\)[\s\S]*?InvalidateMediaCache\(\)/u);
  assert.match(vlcReset, /lastSubtitleFallbackKey := ""[\s\S]*?subtitleSessionPlaylistId := ""/u);
  assert.match(vlcReset, /subtitleSessionPathKey := ""[\s\S]*?subtitleSessionTrackId := ""/u);
  assert.match(observe, /pid = this\.vlcProcessId[\s\S]*?ResetVlcProcessGenerationState\(pid\)/u);
  assert.match(appReset, /vlcSubtitleLoadToken \+= 1/u);
  assert.match(appReset, /vlcSessionAdoptionToken \+= 1/u);
  assert.match(appReset, /vlcTimelineRestoreToken \+= 1/u);
  assert.match(appReset, /vlcMediaSwitchToken \+= 1/u);
  assert.doesNotMatch(appControllerSource, /vlcLaunchSeekToken/u);
  assert.match(appReset, /vlcMediaSwitchLockJobId := ""[\s\S]*?vlcMediaSwitchSuppressRememberUntil := 0/u);
  assert.match(appReset, /VlcController\.ResetProcessSessionState\(\)/u);
  assert.match(
    subtitleLoad,
    /loadResult := VlcController\.LoadSubtitle[\s\S]*?if token && token != this\.vlcSubtitleLoadToken[\s\S]*?CommitSubtitleLoadIfCurrent/u,
  );
  assert.match(
    appControllerSource,
    /static CommitSubtitleLoadIfCurrent[\s\S]*?expectedLoadToken := 0[\s\S]*?SubtitleTrackExists\(loadResult\.trackId, 180\)[\s\S]*?ObserveVlcProcessGeneration\(\)[\s\S]*?expectedLoadToken != this\.vlcSubtitleLoadToken[\s\S]*?vlcSubtitleLoadKey := currentLoadKey/u,
  );
  assert.match(
    appControllerSource,
    /static _OnVlcExistAndCreate[\s\S]*?ObserveVlcProcessGeneration\(hwnd\)[\s\S]*?this\.vlcRunning && !processChanged/u,
  );
  assert.match(
    appControllerSource,
    /static _OnVlcNotExist[\s\S]*?pid := ProcessExist\("vlc\.exe"\)[\s\S]*?ObserveVlcProcessGeneration\(\)[\s\S]*?ResetVlcProcessGenerationState\(0\)/u,
  );
  assert.match(
    appControllerSource,
    /static SwitchJobToEnhancedPlayback[\s\S]*?vlcMediaSwitchToken \+= 1[\s\S]*?switchProcessId := this\.vlcProcessId[\s\S]*?switchGeneration := this\.vlcMediaSwitchToken[\s\S]*?VlcController\.OpenMedia[\s\S]*?processChanged := this\.ObserveVlcProcessGeneration\(\)[\s\S]*?switchGeneration != this\.vlcMediaSwitchToken[\s\S]*?vlcSubtitleLoadKey := ""/u,
  );
  assert.ok(playbackChoiceStart >= 0 && playbackChoiceEnd > playbackChoiceStart);
  assert.match(
    playbackChoice,
    /GetCurrentSessionSnapshot\(\)[\s\S]*?IsExactVlcSessionSample\(previousMedia, previousSession\.status\)[\s\S]*?RememberVlcPlaybackPosition\(previousMedia, true, previousSession\.status\)[\s\S]*?ResolvePlaybackStartSecond\(targetMedia\)/u,
  );
  assert.match(
    playbackChoice,
    /vlcSessionAdoptionToken \+= 1[\s\S]*?LaunchVlcMedia\(mediaPath, startSecond, subtitlePath, startPaused\)[\s\S]*?ScheduleVlcMediaSessionAdoption\(mediaPath, "", previousPlaylistId\)/u,
  );
  assert.match(
    playbackChoice,
    /preserveCurrentState[\s\S]*?PathsMatch\(previousMedia\.path, mediaPath\)[\s\S]*?CurrentVlcSecondFromStatus\(previousSession\.status\)[\s\S]*?liveStartSecond := currentSecond[\s\S]*?startSecond := liveStartSecond >= 0/u,
  );
  assert.equal((playbackChoice.match(/LaunchVlcMedia\(/gu) || []).length, 1);
  assert.doesNotMatch(
    playbackChoice,
    /VlcController\.OpenMedia|isLaunchRequest|openGeneration|vlcMediaSwitchToken|catch as err/u,
  );
});

test("subtitle commits are bound to exact media, playlist, target, and SRT content", () => {
  const source = readAppControllerSource();
  const keyStart = source.indexOf("    static SubtitleLoadKeyForTarget");
  const commitStart = source.indexOf("    static CommitSubtitleLoadIfCurrent", keyStart);
  const commitEnd = source.indexOf("    static IsTransientVlcHttpError", commitStart);
  const keyBody = source.slice(keyStart, commitStart);
  const commitBody = source.slice(commitStart, commitEnd);

  assert.ok(keyStart >= 0 && commitStart > keyStart && commitEnd > commitStart);
  assert.match(keyBody, /JobManager\.SubtitleFileRevision\(target\.subtitlePath\)/u);
  assert.doesNotMatch(keyBody, /FileGetTime\(/u);
  assert.match(commitBody, /currentMedia\.playlistId != loadResult\.playlistId/u);
  assert.match(commitBody, /sameIdentity := this\.ManagedVlcMediaIdentityKey\(currentMedia\)/u);
  assert.match(commitBody, /sameTarget := this\.PathsMatch\(target\.subtitlePath, attemptedTarget\.subtitlePath\)/u);
  assert.match(commitBody, /StrLower\(target\.sourceKey\) = StrLower\(attemptedTarget\.sourceKey\)/u);
  assert.match(
    commitBody,
    /expectedLoadKey := currentMediaKey SubStr\(loadKey, StrLen\(attemptedMediaKey\) \+ 1\)[\s\S]*?currentLoadKey := this\.SubtitleLoadKeyForTarget\(currentMedia, target\)[\s\S]*?currentLoadKey != expectedLoadKey/u,
  );
});

test("VLC launch restore uses only native start-time and cannot schedule a delayed rewind", () => {
  const source = readAppControllerSource();
  const start = source.indexOf("    static LaunchVlcMedia");
  const end = source.indexOf("    static SuppressPlaybackChoiceForPath", start);
  const body = source.slice(start, end);
  const startTimeIndex = body.indexOf('command .= " --start-time="');
  const itemStartTimeIndex = body.indexOf('itemStartOption := " :start-time="');
  const runIndex = body.indexOf("Run(command)");

  assert.ok(
    start >= 0
      && end > start
      && startTimeIndex > 0
      && itemStartTimeIndex > startTimeIndex
      && runIndex > itemStartTimeIndex,
  );
  assert.match(
    body,
    /static LaunchVlcMedia\(mediaPath, startSecond := -1, subtitlePath := "", startPaused := false\)[\s\S]*?if this\.ShouldRestoreVlcPlaybackSecond\(startSecond\)[\s\S]*?formattedStartSecond := VlcController\.FormatNumber\(startSecond\)[\s\S]*?command \.= " --start-time=" formattedStartSecond[\s\S]*?itemStartOption := " :start-time=" formattedStartSecond[\s\S]*?command \.= [\s\S]*?itemStartOption[\s\S]*?Run\(command\)[\s\S]*?return true/u,
  );
  assert.doesNotMatch(
    source,
    /vlcLaunchSeekToken|ScheduleVlcLaunchSeek|TrySeekLaunchedVlcMedia/u,
  );
  assert.doesNotMatch(
    body,
    /ScheduleSeekToSecond|SetTimer|ObjBindMethod|GetCurrentSessionSnapshot|GetCurrentMediaInfo|GetStatus|GetCurrentTime/u,
  );
});

test("VLC session-change side effects require one coherent exact-file snapshot", () => {
  const source = readAppControllerSource();
  const snapshotCallers = [
    ["    static InitExistingVlc", "    static RunDebouncedSubtitleRefresh"],
    ["    static EnsureActiveSubtitleLoaded", "    static PollVlcMediaSession"],
    ["    static PollVlcMediaSession", "    static SampleVlcPlaybackWhileTyping"],
  ];

  for (const [startMarker, endMarker] of snapshotCallers) {
    const start = source.indexOf(startMarker);
    const end = source.indexOf(endMarker, start);
    const body = source.slice(start, end);
    assert.ok(start >= 0 && end > start, `missing VLC snapshot caller: ${startMarker}`);
    assert.match(
      body,
      /snapshot := VlcController\.GetCurrentSessionSnapshot\(\)[\s\S]*?currentMedia := snapshot\.media[\s\S]*?TrackVlcMediaSessionChange\(currentMedia, snapshot\.status(?:, false)?\)/u,
    );
    assert.equal((body.match(/GetCurrentSessionSnapshot\(\)/gu) || []).length, 1);
    assert.doesNotMatch(body, /GetCurrentMediaInfo\(|GetStatus\(|GetCurrentTime\(/u);
  }

  const trackStart = source.indexOf("    static TrackVlcMediaSessionChange");
  const trackEnd = source.indexOf("    static ScheduleVlcMediaSessionAdoption", trackStart);
  const trackBody = source.slice(trackStart, trackEnd);
  const exactGuardIndex = trackBody.indexOf("if !this.IsExactVlcSessionSample(currentMedia, status)");
  const sessionKeyIndex = trackBody.indexOf("sessionKey :=", exactGuardIndex);
  const sidecarIndex = trackBody.indexOf("EnsureActiveSubtitleSidecarFiles(currentMedia)", sessionKeyIndex);
  const subtitleLoadIndex = trackBody.indexOf("ScheduleActiveSubtitleLoad(true)", sidecarIndex);

  assert.ok(trackStart >= 0 && trackEnd > trackStart);
  assert.match(
    trackBody,
    /static TrackVlcMediaSessionChange\(currentMedia, status := "", showWindow := true\) \{\s*if !this\.IsExactVlcSessionSample\(currentMedia, status\)\s*return false/u,
  );
  assert.ok(
    exactGuardIndex > 0 &&
      sessionKeyIndex > exactGuardIndex &&
      sidecarIndex > sessionKeyIndex &&
      subtitleLoadIndex > sidecarIndex,
  );
  assert.doesNotMatch(
    trackBody.slice(0, exactGuardIndex),
    /EnsureActiveSubtitleSidecarFiles|ScheduleActiveSubtitleLoad|ScheduleLinkedTimelineRestore/u,
  );
});

test("VLC PID changes re-arm only path-bound launch adoption", () => {
  const source = readAppControllerSource();
  const start = source.indexOf("    static TryAdoptVlcMediaSession");
  const end = source.indexOf("    static CancelVlcSessionBoundActions", start);
  const body = source.slice(start, end);
  const generationBranchEnd = body.indexOf("if (token != this.vlcSessionAdoptionToken");
  const generationBranch = body.slice(0, generationBranchEnd);
  const snapshotIndex = body.indexOf("snapshot := VlcController.GetCurrentSessionSnapshot()");
  const postSnapshotGenerationIndex = body.indexOf("if this.ObserveVlcProcessGeneration()", snapshotIndex);
  const postSnapshotTokenIndex = body.indexOf(
    "if (token != this.vlcSessionAdoptionToken)",
    postSnapshotGenerationIndex,
  );
  const mediaReadIndex = body.indexOf("currentMedia := snapshot.media", postSnapshotTokenIndex);
  const exactSampleIndex = body.indexOf(
    "if !this.IsExactVlcSessionSample(currentMedia, snapshot.status)",
    mediaReadIndex,
  );
  const sessionKeyIndex = body.indexOf("sessionKey :=", exactSampleIndex);
  const finalGenerationGuardIndex = body.indexOf(
    "if this.ObserveVlcProcessGeneration() || token != this.vlcSessionAdoptionToken",
    sessionKeyIndex,
  );
  const commitIndex = body.indexOf("this.vlcLastObservedMediaSessionKey := sessionKey", sessionKeyIndex);

  assert.ok(start >= 0 && end > start && generationBranchEnd > 0);
  assert.match(
    generationBranch,
    /if this\.ObserveVlcProcessGeneration\(\) \{[\s\S]*?if \(expectedPlaylistId = "" && ProcessExist\("vlc\.exe"\)\)\s*return this\.ScheduleVlcMediaSessionAdoption\(mediaPath, "", "", startupSecond\)\s*return false\s*\}/u,
  );
  assert.equal((generationBranch.match(/ScheduleVlcMediaSessionAdoption\(/gu) || []).length, 1);
  assert.doesNotMatch(
    generationBranch,
    /ScheduleVlcMediaSessionAdoption\(mediaPath,\s*(?:expectedPlaylistId|previousPlaylistId)/u,
  );
  assert.ok(
    snapshotIndex > generationBranchEnd &&
      postSnapshotGenerationIndex > snapshotIndex &&
      postSnapshotTokenIndex > postSnapshotGenerationIndex &&
      mediaReadIndex > postSnapshotTokenIndex &&
      exactSampleIndex > mediaReadIndex &&
      sessionKeyIndex > exactSampleIndex &&
      finalGenerationGuardIndex > sessionKeyIndex &&
      commitIndex > finalGenerationGuardIndex,
  );
  assert.match(
    body.slice(postSnapshotGenerationIndex, postSnapshotTokenIndex),
    /if this\.ObserveVlcProcessGeneration\(\) \{[\s\S]*?if \(expectedPlaylistId = "" && ProcessExist\("vlc\.exe"\)\)\s*return this\.ScheduleVlcMediaSessionAdoption\(mediaPath, "", "", startupSecond\)\s*return false\s*\}/u,
  );
});

test("linked timeline restore detects native VLC actions before scheduling any seek", () => {
  const source = readAppControllerSource();
  const scheduleStart = source.indexOf("    static ScheduleLinkedTimelineRestore");
  const scheduleEnd = source.indexOf("    static RestoreVlcSessionPositionIfNeeded", scheduleStart);
  const restoreStart = source.indexOf("    static TryRestoreLinkedTimeline", scheduleEnd);
  const restoreEnd = source.indexOf("    static NoteVlcPlaybackSample", restoreStart);
  const scheduleBody = source.slice(scheduleStart, scheduleEnd);
  const restoreBody = source.slice(restoreStart, restoreEnd);

  assert.ok(scheduleStart >= 0 && scheduleEnd > scheduleStart && restoreStart > scheduleEnd && restoreEnd > restoreStart);
  assert.match(
    scheduleBody,
    /static ScheduleLinkedTimelineRestore\(currentMedia := "", status := ""\)[\s\S]*?baselineSecond := this\.CurrentVlcSecondFromStatus\(status\)[\s\S]*?baselineState := this\.CurrentVlcPlaybackState\(status\)/u,
  );
  assert.match(
    scheduleBody,
    /scheduledTick := A_TickCount[\s\S]*?ObjBindMethod\(this, "TryRestoreLinkedTimeline", token, mediaPath,[\s\S]*?expectedPlaylistId, baselineSecond, baselineState\.state, scheduledTick\)/u,
  );
  assert.match(source, /this\.ScheduleLinkedTimelineRestore\(currentMedia, status\)/u);

  const snapshotIndex = restoreBody.indexOf("snapshot := VlcController.GetCurrentSessionSnapshot()");
  const postSnapshotGuardIndex = restoreBody.indexOf(
    "if this.ObserveVlcProcessGeneration() || token != this.vlcTimelineRestoreToken",
    snapshotIndex,
  );
  const currentMediaIndex = restoreBody.indexOf("currentMedia := snapshot.media", postSnapshotGuardIndex);
  const userChangeIndex = restoreBody.indexOf("userChangedTimeline := false", currentMediaIndex);
  const targetIndex = restoreBody.indexOf("targetSecond :=", userChangeIndex);
  const preMutationGuardIndex = restoreBody.indexOf(
    "if (token != this.vlcTimelineRestoreToken || this.ObserveVlcProcessGeneration())",
    targetIndex,
  );
  const scheduleSeekIndex = restoreBody.indexOf("VlcController.ScheduleSeekToSecond(", preMutationGuardIndex);
  const retireIndex = restoreBody.indexOf("this.vlcTimelineRestoreToken += 1", scheduleSeekIndex);

  assert.ok(
    snapshotIndex > 0 &&
      postSnapshotGuardIndex > snapshotIndex &&
      currentMediaIndex > postSnapshotGuardIndex &&
      userChangeIndex > currentMediaIndex &&
      targetIndex > userChangeIndex &&
      preMutationGuardIndex > targetIndex &&
      scheduleSeekIndex > preMutationGuardIndex &&
      retireIndex > scheduleSeekIndex,
  );
  assert.match(
    restoreBody,
    /if \(baselineState = "playing"\) \{[\s\S]*?expectedSecond := baselineSecond \+ elapsedSeconds[\s\S]*?!currentState\.isPlaying \|\| Abs\(currentSecond - expectedSecond\) > 1\.5[\s\S]*?else if \(baselineState = "paused"\)[\s\S]*?!currentState\.isPaused \|\| Abs\(currentSecond - baselineSecond\) > 1\.0/u,
  );
  assert.match(
    restoreBody,
    /if userChangedTimeline \{[\s\S]*?vlcTimelineRestoreToken \+= 1[\s\S]*?vlcMediaSwitchSuppressRememberUntil := 0[\s\S]*?return this\.MarkManagedVlcMediaPrepared\(currentMedia\)/u,
  );
  assert.match(
    restoreBody,
    /timelinePrecondition := VlcController\.PlaybackTimelineSnapshotFromSession\([\s\S]*?VlcController\.ScheduleSeekToSecond\(\s*mediaPath,\s*targetSecond,\s*!currentState\.isPlaying,\s*currentState\.isPlaying,\s*currentMedia\.playlistId,\s*"",\s*timelinePrecondition\s*\)/u,
  );
});

test("scheduled VLC seeks own one exact pending session and preserve ambiguous retries", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const lifecycleStart = source.indexOf("    static seekScheduleToken := 0");
  const scheduleStart = source.indexOf("    static ScheduleSeekToSecond", lifecycleStart);
  const tryStart = source.indexOf("    static TryScheduledSeek", scheduleStart);
  const end = source.indexOf("    static SelectSubtitleTrack", tryStart);
  const lifecycle = source.slice(lifecycleStart, scheduleStart);
  const schedule = source.slice(scheduleStart, tryStart);
  const body = source.slice(tryStart, end);

  assert.ok(lifecycleStart >= 0 && scheduleStart > lifecycleStart && tryStart > scheduleStart && end > tryStart);
  assert.match(
    lifecycle,
    /static seekScheduleToken := 0[\s\S]*?static seekPendingToken := 0[\s\S]*?static seekPendingMediaKey := ""[\s\S]*?static seekPendingPlaylistId := ""[\s\S]*?static seekPendingUntil := 0[\s\S]*?static seekPendingTimelineToken := 0/u,
  );
  assert.match(
    lifecycle,
    /static CancelScheduledSeek\(userOwnsTimeline := false\)[\s\S]*?if userOwnsTimeline\s*\r?\n\s*this\.MarkSubtitleFallbackTimelineUserOwned\(\)[\s\S]*?AbortSubtitleWait\(\)[\s\S]*?seekScheduleToken \+= 1[\s\S]*?ClearScheduledSeekPending\(\)/u,
  );
  assert.match(
    lifecycle,
    /static ClearScheduledSeekPending\(token := 0\)[\s\S]*?token && token != this\.seekPendingToken[\s\S]*?seekPendingToken := 0[\s\S]*?seekPendingMediaKey := ""[\s\S]*?seekPendingPlaylistId := ""[\s\S]*?seekPendingUntil := 0[\s\S]*?seekPendingTimelineToken := 0/u,
  );
  assert.match(
    lifecycle,
    /static RetireScheduledSeek\(token\)[\s\S]*?token != this\.seekScheduleToken[\s\S]*?timelineToken := this\.seekPendingTimelineToken[\s\S]*?seekScheduleToken \+= 1[\s\S]*?ClearScheduledSeekPending\(token\)[\s\S]*?transaction\.userOwned[\s\S]*?ApplyQueuedSubtitleFallbackUserTimeline\(timelineToken\)[\s\S]*?EndSubtitleFallbackTimelineTransaction\(timelineToken\)/u,
  );
  assert.match(
    lifecycle,
    /static IsScheduledSeekPendingFor\(mediaPath, playlistId\)[\s\S]*?token != this\.seekScheduleToken[\s\S]*?ClearScheduledSeekPending\(token\)[\s\S]*?A_TickCount >= this\.seekPendingUntil[\s\S]*?RetireScheduledSeek\(token\)[\s\S]*?mediaKey = this\.seekPendingMediaKey[\s\S]*?playlistId = this\.seekPendingPlaylistId/u,
  );

  const scheduleGuardCaptureIndex = schedule.indexOf("scheduleGuardToken := this.seekScheduleToken");
  const baselineSnapshotIndex = schedule.indexOf("baselineSession := this.GetCurrentSessionSnapshot(true)");
  const postBaselineGuardIndex = schedule.indexOf(
    "if (scheduleGuardToken != this.seekScheduleToken",
    baselineSnapshotIndex,
  );
  const baselineMediaIndex = schedule.indexOf("baselineMedia := baselineSession.media", postBaselineGuardIndex);
  const baselineTimelineIndex = schedule.indexOf(
    "baselineTimeline := this.PlaybackTimelineSnapshotFromSession(baselineMedia, baselineStatus)",
    baselineMediaIndex,
  );
  const expectedTimelineGuardIndex = schedule.indexOf(
    "if (IsObject(expectedCurrentTimeline)",
    baselineTimelineIndex,
  );
  const abortSubtitleIndex = schedule.indexOf("this.AbortSubtitleWait()", expectedTimelineGuardIndex);
  const allocationIndex = schedule.indexOf("this.seekScheduleToken += 1", abortSubtitleIndex);
  const pendingTokenIndex = schedule.indexOf("this.seekPendingToken := token", allocationIndex);
  const pendingMediaIndex = schedule.indexOf("this.seekPendingMediaKey := targetPathKey", pendingTokenIndex);
  const pendingPlaylistIndex = schedule.indexOf(
    "this.seekPendingPlaylistId := expectedPlaylistId",
    pendingMediaIndex,
  );
  const pendingDeadlineIndex = schedule.indexOf("this.seekPendingUntil := A_TickCount + 22000", pendingPlaylistIndex);
  const bindIndex = schedule.indexOf('ObjBindMethod(this, "TryScheduledSeek"', pendingDeadlineIndex);

  assert.ok(
    scheduleGuardCaptureIndex > 0 &&
      baselineSnapshotIndex > scheduleGuardCaptureIndex &&
      postBaselineGuardIndex > baselineSnapshotIndex &&
      baselineMediaIndex > postBaselineGuardIndex &&
      baselineTimelineIndex > baselineMediaIndex &&
      expectedTimelineGuardIndex > baselineTimelineIndex &&
      abortSubtitleIndex > expectedTimelineGuardIndex &&
      allocationIndex > abortSubtitleIndex &&
      pendingTokenIndex > allocationIndex &&
      pendingMediaIndex > pendingTokenIndex &&
      pendingPlaylistIndex > pendingMediaIndex &&
      pendingDeadlineIndex > pendingPlaylistIndex &&
      bindIndex > pendingDeadlineIndex,
  );
  assert.match(
    schedule,
    /static ScheduleSeekToSecond\(mediaPath, seconds, keepPausedUntilSeeked := false, resumeAfterSeek := false,\s*expectedPlaylistId := "", operationSession := "", expectedCurrentTimeline := "",\s*timelineToken := 0\)[\s\S]*?SubtitleFallbackTimelineForToken\(timelineToken\)[\s\S]*?PlaybackTimelineSnapshotsMatch\(\s*expectedCurrentTimeline,\s*baselineTimeline,\s*1\.5,\s*0\.3\s*\)[\s\S]*?return false/u,
  );
  assert.match(
    schedule,
    /knownIdentityMismatch :=[\s\S]*?if knownIdentityMismatch\s*\r?\n\s*return false[\s\S]*?if exactObservedIdentity \{[\s\S]*?expectedPlaylistId := baselineMedia\.playlistId[\s\S]*?else if \(!keepPausedUntilSeeked \|\| expectedPlaylistId = ""\)[\s\S]*?return false/u,
  );
  assert.match(
    schedule,
    /baselineReady := baselineSecond >= 0[\s\S]*?baselineState = "playing" \|\| baselineState = "paused"[\s\S]*?if !baselineReady \{[\s\S]*?if !keepPausedUntilSeeked\s*\r?\n\s*return false[\s\S]*?baselineSecond := -1[\s\S]*?baselineState := "paused"/u,
  );
  assert.match(schedule, /if keepPausedUntilSeeked && baselineState != "paused"\s*\r?\n\s*return false/u);
  assert.match(
    schedule,
    /ObjBindMethod\(this, "TryScheduledSeek", token, mediaPath, seconds, expectedPlaylistId,\s*\r?\n\s*operationSession, restorePlaybackState, resumeAfterSuccess, baselineSecond,\s*\r?\n\s*baselineState, baselineReady, scheduledTick\)/u,
  );
  assert.match(
    schedule,
    /seekPendingTimelineToken := timelineToken[\s\S]*?transaction\.timelineRecoveryPending := true/u,
  );
  assert.doesNotMatch(source, /seekRestorePlaybackState|seekResumeAfterSuccess/u);

  assert.match(
    body,
    /static TryScheduledSeek\(token, mediaPath, targetSeconds, expectedPlaylistId, operationSession,\s*\r?\n\s*restorePlaybackState, resumeAfterSuccess, baselineSecond, baselineState,\s*\r?\n\s*baselineReady, scheduledTick, \*\)/u,
  );
  assert.match(
    body,
    /if !this\.ProcessSessionIsCurrent\(operationSession\) \{[\s\S]*?RetireScheduledSeek\(token\)[\s\S]*?if !ProcessExist\("vlc\.exe"\) \{[\s\S]*?RetireScheduledSeek\(token\)[\s\S]*?if \(expectedPlaylistId = ""\) \{[\s\S]*?RetireScheduledSeek\(token\)/u,
  );
  assert.match(
    body,
    /if \(media\.path = ""\)\s*\r?\n\s*return false[\s\S]*?if \(AppUtil\.PathKey\(media\.path\) != targetPathKey\) \{[\s\S]*?RetireScheduledSeek\(token\)[\s\S]*?if \(media\.playlistId != expectedPlaylistId\) \{[\s\S]*?if \(media\.playlistId != ""\)\s*\r?\n\s*this\.RetireScheduledSeek\(token\)[\s\S]*?return false/u,
  );
  assert.match(
    body,
    /timelineToken := this\.seekPendingTimelineToken[\s\S]*?ObserveScopedVlcTimeline\(timelineToken, observedTimeline\)[\s\S]*?transaction\.userOwned[\s\S]*?RetireScheduledSeek\(token\)[\s\S]*?no stale pre-click status[\s\S]*?GetCurrentSessionSnapshot\(\)/u,
  );

  const snapshotIndex = body.indexOf("session := this.GetCurrentSessionSnapshot()");
  const targetSettledIndex = body.indexOf(
    "if Abs(currentSeconds - targetSeconds) <= this.playbackRestoreToleranceSeconds",
    snapshotIndex,
  );
  const discontinuityIndex = body.indexOf("elapsedSeconds :=", targetSettledIndex);
  const secondsSeekIndex = body.indexOf("secondsSeeked := this.SeekAbsoluteSeconds(targetSeconds)", discontinuityIndex);
  const secondsTokenGuardIndex = body.indexOf("if (token != this.seekScheduleToken)", secondsSeekIndex);
  const secondsSessionGuardIndex = body.indexOf(
    "if !this.ProcessSessionIsCurrent(operationSession)",
    secondsTokenGuardIndex,
  );
  const positionSeekIndex = body.indexOf(
    "positionSeeked := length > 0 ? this.SeekAbsolutePosition(targetSeconds / length) : false",
    secondsSessionGuardIndex,
  );
  const positionTokenGuardIndex = body.indexOf("if (token != this.seekScheduleToken)", positionSeekIndex);
  const positionSessionGuardIndex = body.indexOf(
    "if !this.ProcessSessionIsCurrent(operationSession)",
    positionTokenGuardIndex,
  );
  const ambiguousFailureIndex = body.indexOf("if (!secondsSeeked && !positionSeeked)", positionSessionGuardIndex);
  const stateRestoreIndex = body.indexOf(
    'stateRestored := this.SendCommand("pl_forceresume", 150, true)',
    ambiguousFailureIndex,
  );
  const stateFailureIndex = body.indexOf("if !stateRestored", stateRestoreIndex);
  const finalRetireIndex = body.indexOf("this.RetireScheduledSeek(token)", stateFailureIndex);

  assert.ok(
    snapshotIndex > 0 &&
      targetSettledIndex > snapshotIndex &&
      discontinuityIndex > targetSettledIndex &&
      secondsSeekIndex > discontinuityIndex &&
      secondsTokenGuardIndex > secondsSeekIndex &&
      secondsSessionGuardIndex > secondsTokenGuardIndex &&
      positionSeekIndex > secondsSessionGuardIndex &&
      positionTokenGuardIndex > positionSeekIndex &&
      positionSessionGuardIndex > positionTokenGuardIndex &&
      ambiguousFailureIndex > positionSessionGuardIndex &&
      stateRestoreIndex > ambiguousFailureIndex &&
      stateFailureIndex > stateRestoreIndex &&
      finalRetireIndex > stateFailureIndex,
  );

  const settledBranch = body.slice(targetSettledIndex, discontinuityIndex);
  assert.match(
    settledBranch,
    /if \(baselineReady && currentState != baselineState\) \{[\s\S]*?RetireScheduledSeek\(token\)[\s\S]*?return true/u,
  );
  assert.match(
    settledBranch,
    /if restorePlaybackState \{[\s\S]*?SetPlaybackState\(resumeAfterSuccess, status\)[\s\S]*?if !stateRestored \{\s*return false\s*\}[\s\S]*?RetireScheduledSeek\(token\)[\s\S]*?return true/u,
  );
  assert.match(
    body,
    /if !baselineReady \{[\s\S]*?userChangedTimeline := currentSeconds > 0\.75[\s\S]*?Abs\(currentSeconds - targetSeconds\) > 1\.5[\s\S]*?else \{[\s\S]*?userChangedTimeline := currentState != baselineState[\s\S]*?baselineReady && !userChangedTimeline[\s\S]*?baselineState = "playing"[\s\S]*?Abs\(currentSeconds - expectedSecond\) > 1\.5[\s\S]*?baselineState = "paused"[\s\S]*?Abs\(currentSeconds - baselineSecond\) > 0\.25[\s\S]*?if userChangedTimeline \{[\s\S]*?RetireScheduledSeek\(token\)[\s\S]*?return false/u,
  );

  const ambiguousBranch = body.slice(ambiguousFailureIndex, stateRestoreIndex);
  assert.match(ambiguousBranch, /if \(!secondsSeeked && !positionSeeked\)\s*\r?\n\s*return false/u);
  assert.doesNotMatch(ambiguousBranch, /RetireScheduledSeek|ClearScheduledSeekPending|seekScheduleToken \+=/u);
  const failedResumeBranch = body.slice(stateFailureIndex, finalRetireIndex);
  assert.match(failedResumeBranch, /if !stateRestored\s*\r?\n\s*return false/u);
  assert.doesNotMatch(failedResumeBranch, /RetireScheduledSeek|ClearScheduledSeekPending|seekScheduleToken \+=/u);
  assert.match(
    body.slice(finalRetireIndex),
    /RetireScheduledSeek\(token\)[\s\S]*?return \(secondsSeeked \|\| positionSeeked\) && stateRestored/u,
  );

  assert.equal((body.match(/SeekAbsoluteSeconds\(targetSeconds\)/gu) || []).length, 1);
  assert.equal((body.match(/SeekAbsolutePosition\(targetSeconds \/ length\)/gu) || []).length, 1);
  assert.doesNotMatch(body, /SetTimer|ScheduleSeekToSecond/u);
  assert.doesNotMatch(body, /pl_forcepause/u);
  assert.match(
    source,
    /static SeekAbsolutePosition\(position, userAction := false\)[\s\S]*?return this\.SendCommand\("seek&val=" \. this\.FormatNumber\(position \* 100\) \. "%25", 80\)/u,
  );
  assert.match(
    source,
    /static SeekAbsoluteSeconds\(seconds, userAction := false\)[\s\S]*?seconds := Integer\(Floor\(seconds\)\)[\s\S]*?return this\.SendCommand\("seek&val=" seconds, 150\)/u,
  );
});

test("dashboard VLC seek synchronously cancels restores, seeks, and resumes", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_bridge.ahk"), "utf8");
  const start = source.indexOf("    static SeekVlcSecond");
  const end = source.indexOf("    static DependencyActionResult", start);
  const body = source.slice(start, end);
  const cancelIndex = body.indexOf("AppController.CancelPendingVlcTimelineRestoreForUserAction()");
  const seekIndex = body.indexOf("if !VlcController.SeekAbsoluteSeconds(seconds, true)", cancelIndex);
  const resumeIndex = body.indexOf("if !VlcController.ForceResume(true)", seekIndex);
  const successIndex = body.indexOf("return { ok: true", resumeIndex);

  assert.ok(
    start >= 0 &&
      end > start &&
      cancelIndex > 0 &&
      seekIndex > cancelIndex &&
      resumeIndex > seekIndex &&
      successIndex > resumeIndex,
  );
  assert.match(body, /if !VlcController\.SeekAbsoluteSeconds\(seconds, true\)\s*throw Error/u);
  assert.match(body, /if !VlcController\.ForceResume\(true\)\s*throw Error/u);
  assert.match(body, /seconds := Integer\(Floor\(seconds\)\)/u);
  assert.doesNotMatch(body, /SetTimer|ScheduleSeekToSecond/u);
});

test("cached VLC subtitle tracks are reused only when the exact sidecar still owns the id", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const reuseStart = source.indexOf("    static ReusableSubtitleSessionTrack");
  const reuseEnd = source.indexOf("    static IsUnobservedSubtitleAttachError", reuseStart);
  const reuse = source.slice(reuseStart, reuseEnd);

  assert.ok(reuseStart >= 0 && reuseEnd > reuseStart);
  assert.match(reuse, /observedTrackId := this\.SubtitleTrackIdForPath\([\s\S]*?subtitleTrackProbeTimeoutMs/u);
  assert.match(reuse, /return observedTrackId = trackId \? trackId : ""/u);
  assert.doesNotMatch(reuse, /SubtitleTrackExists\(/u);
});

test("VLC subtitle fallback performs one atomic replacement and restores only its owned timeline", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const loadStart = source.indexOf("    static LoadSubtitle");
  const loadEnd = source.indexOf("    static ConfirmedSubtitleLoadResult", loadStart);
  const fallbackStart = source.indexOf("    static OpenMediaWithSubtitleFile");
  const fallbackEnd = source.indexOf("    static WithSubtitleFallbackSession", fallbackStart);
  const timelineStart = source.indexOf("    static BeginSubtitleFallbackTimelineTransaction");
  const timelineEnd = source.indexOf("    static RestorePlaybackPositionSnapshot", timelineStart);
  const load = source.slice(loadStart, loadEnd);
  const fallback = source.slice(fallbackStart, fallbackEnd);
  const timelineHelpers = source.slice(timelineStart, timelineEnd);

  assert.ok(
    loadStart >= 0 &&
      loadEnd > loadStart &&
      fallbackStart >= 0 &&
      fallbackEnd > fallbackStart &&
      timelineStart >= 0 &&
      timelineEnd > timelineStart,
  );

  const loadPendingIndex = load.indexOf(
    "this.IsScheduledSeekPendingFor(fallbackSnapshot.mediaPath, fallbackSnapshot.playlistId)",
  );
  const reservationIndex = load.indexOf("this.BeginSubtitleFallback(fallbackSnapshot, subtitlePath)");
  assert.ok(loadPendingIndex > 0 && reservationIndex > loadPendingIndex);
  assert.match(
    load.slice(loadPendingIndex, reservationIndex),
    /IsScheduledSeekPendingFor[\s\S]*?throw Error\("Загрузка субтитров отменена: VLC восстанавливает позицию\."\)/u,
  );

  const firstFallbackPendingIndex = fallback.indexOf(
    "this.IsScheduledSeekPendingFor(mediaPath, previousPlaylistId)",
  );
  const snapshotRecheckIndex = fallback.indexOf(
    "this.CurrentMediaMatchesSnapshot(positionSnapshot, this.subtitleTrackProbeTimeoutMs)",
    firstFallbackPendingIndex,
  );
  const secondFallbackPendingIndex = fallback.indexOf(
    "this.IsScheduledSeekPendingFor(mediaPath, previousPlaylistId)",
    snapshotRecheckIndex,
  );
  const beginTimelineIndex = fallback.indexOf(
    "fallbackTimelineToken := this.BeginSubtitleFallbackTimelineTransaction(",
    secondFallbackPendingIndex,
  );
  const reopenMutationIndex = fallback.indexOf("this.SendCommand(command,", beginTimelineIndex);
  assert.ok(
    firstFallbackPendingIndex > 0 &&
      snapshotRecheckIndex > firstFallbackPendingIndex &&
      secondFallbackPendingIndex > snapshotRecheckIndex &&
      beginTimelineIndex > secondFallbackPendingIndex &&
      reopenMutationIndex > beginTimelineIndex,
  );

  assert.match(
    fallback,
    /command := "in_play&input=" this\.UrlEncode\(mrl\)\s*\r?\n\s*\. "&option=" this\.UrlEncode\("sub-file=" subFile\)[\s\S]*?"start-paused"[\s\S]*?"no-start-paused"[\s\S]*?"start-time="/u,
  );
  assert.equal((fallback.match(/in_play&input=/gu) || []).length, 1);
  assert.doesNotMatch(fallback, /AddSubtitleTrackAndSelect\(|addsubtitle&val=/u);
  assert.match(
    fallback,
    /SetSubtitleFallbackTimelinePhase\([\s\S]*?"confirmed"[\s\S]*?WaitForManagedReplacementTimeline\([\s\S]*?fallbackTimelineToken[\s\S]*?WaitForConfiguredSubtitleTrack\(/u,
  );
  assert.match(
    source,
    /static IsControlBusy\(\)[\s\S]*?IsHttpCoolingDown\(\)[\s\S]*?IsSubtitleFallbackTimelineActive\(\)/u,
  );
  assert.doesNotMatch(source, /SetWindowsHookEx|UnhookWindowsHookEx|StartSubtitleFallbackInputHooks|ObserveScopedVlcPhysicalInput/u);
  assert.match(
    timelineHelpers,
    /static BeginSubtitleFallbackTimelineTransaction[\s\S]*?No global input hooks[\s\S]*?subtitleFallbackTimeline := \{/u,
  );
  assert.match(
    timelineHelpers,
    /static ObserveScopedVlcTimeline[\s\S]*?CapturePlaybackPositionSnapshot[\s\S]*?PlaybackTimelineSnapshotsMatch[\s\S]*?StageObservedSubtitleFallbackTimeline/u,
  );
  assert.match(
    source,
    /static WaitForExactMedia[\s\S]*?currentKey = transaction\.original\.mediaKey[\s\S]*?media\.playlistId = transaction\.original\.playlistId[\s\S]*?ObserveSubtitleFallbackNativeTimeline\(/u,
  );

  const configuredTrackIndex = fallback.indexOf("selectedTrackId := this.WaitForConfiguredSubtitleTrack(");
  const cleanupCaptureIndex = fallback.indexOf(
    "cleanupCurrent := this.CapturePlaybackPositionSnapshot(",
    configuredTrackIndex,
  );
  const ownershipIndex = fallback.indexOf("timelineStillOwned := exactReplacement", cleanupCaptureIndex);
  const pauseIndex = fallback.indexOf('this.SendCommand("pl_forcepause", 180, true)', ownershipIndex);
  const pausedOwnershipIndex = fallback.indexOf(
    "pausedTimelineOwned := this.ReplacementTimelineLooksOperationOwned(",
    pauseIndex,
  );
  const restoreIndex = fallback.indexOf("try restored := this.RestorePlaybackPositionSnapshot(", pausedOwnershipIndex);
  assert.ok(
    configuredTrackIndex > 0 &&
      cleanupCaptureIndex > configuredTrackIndex &&
      ownershipIndex > cleanupCaptureIndex &&
      pauseIndex > ownershipIndex &&
      pausedOwnershipIndex > pauseIndex &&
      restoreIndex > pausedOwnershipIndex,
  );
  assert.match(
    fallback,
    /exactReplacement := \(cleanupCurrent\.mediaKey = positionSnapshot\.mediaKey[\s\S]*?cleanupCurrent\.playlistId = fallbackPlaylistId\)[\s\S]*?ReplacementTimelineLooksOperationOwned\([\s\S]*?if \(!exactReplacement \|\| !timelineStillOwned[\s\S]*?transaction\.userOwned := true/u,
  );
  assert.match(
    fallback,
    /transaction := this\.SubtitleFallbackTimelineForToken\(fallbackTimelineToken\)[\s\S]*?transaction\.userOwned[\s\S]*?ApplyQueuedSubtitleFallbackUserTimeline\([\s\S]*?ScheduleQueuedSubtitleFallbackUserTimeline\(/u,
  );
});

test("VLC fallback readiness and queued user handoff survive startup races without a reopen chain", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const fallbackStart = source.indexOf("    static OpenMediaWithSubtitleFile");
  const fallbackEnd = source.indexOf("    static WithSubtitleFallbackSession", fallbackStart);
  const readinessStart = source.indexOf("    static WaitForManagedReplacementTimeline");
  const readinessEnd = source.indexOf("    static RestorePlaybackPositionSnapshot", readinessStart);
  const transactionStart = source.indexOf("    static BeginSubtitleFallbackTimelineTransaction");
  const transactionEnd = source.indexOf("    static ReplacementTimelineMatchesManagedTarget", transactionStart);
  const fallback = source.slice(fallbackStart, fallbackEnd);
  const readiness = source.slice(readinessStart, readinessEnd);
  const transactions = source.slice(transactionStart, transactionEnd);

  assert.ok(
    fallbackStart >= 0 &&
      fallbackEnd > fallbackStart &&
      readinessStart >= 0 &&
      readinessEnd > readinessStart &&
      transactionStart >= 0 &&
      transactionEnd > transactionStart,
  );
  assert.match(
    fallback,
    /replacementReadiness := this\.WaitForManagedReplacementTimeline\(\s*positionSnapshot,\s*fallbackPlaylistId,\s*operationSession,\s*subtitleOperationGeneration,\s*fallbackTimelineToken,\s*900\s*\)[\s\S]*?replacementSnapshot := replacementReadiness\.snapshot/u,
  );
  const cancelledIndex = fallback.indexOf("if replacementReadiness.cancelled");
  const replacementIdentityIndex = fallback.indexOf("replacementSnapshot.mediaKey != positionSnapshot.mediaKey");
  assert.ok(cancelledIndex > 0 && replacementIdentityIndex > cancelledIndex);
  assert.match(fallback, /if replacementReadiness\.cancelled\s*\r?\n\s*throw Error\("Загрузка субтитров отменена\."\)/u);
  assert.match(
    fallback,
    /!replacementReadiness\.managed[\s\S]*?!replacementReadiness\.provisional[\s\S]*?!replacementReadiness\.userOwned[\s\S]*?VLC ещё не подтвердил таймлайн/u,
  );
  assert.match(
    readiness,
    /result := \{\s*snapshot: "",\s*managed: false,\s*provisional: false,\s*userOwned: false,\s*cancelled: false\s*\}/u,
  );
  assert.ok((readiness.match(/result\.cancelled := true/gu) || []).length >= 2);
  assert.match(
    readiness,
    /targetMediaKey := original\.mediaKey[\s\S]*?candidate\.mediaKey != "" && candidate\.mediaKey != targetMediaKey[\s\S]*?userOwned: true, cancelled: false[\s\S]*?candidate\.playlistId != "" && candidate\.playlistId != expectedPlaylistId[\s\S]*?userOwned: true, cancelled: false/u,
  );
  assert.match(
    readiness,
    /candidate\.mediaKey = targetMediaKey && candidate\.playlistId = expectedPlaylistId[\s\S]*?result\.provisional := true[\s\S]*?ReplacementTimelineMatchesManagedTarget\([\s\S]*?targetMediaKey[\s\S]*?result\.managed := true[\s\S]*?result\.provisional := false/u,
  );
  assert.match(
    readiness,
    /ObserveScopedVlcTimeline\(fallbackTimelineToken, candidate\)[\s\S]*?result\.userOwned := true[\s\S]*?if result\.managed \|\| result\.userOwned\s*\r?\n\s*return result/u,
  );
  assert.doesNotMatch(readiness, /wrongPausedSince|previousWrongSecond|if result\.provisional\s*\r?\n\s*return result/u);
  assert.match(
    source,
    /static ReplacementTimelineMatchesManagedTarget[\s\S]*?expected := this\.PlaybackPositionSnapshotAtTick\(original, candidate\.capturedTick\)[\s\S]*?candidate\.playbackState = expected\.playbackState[\s\S]*?Abs\(candidate\.playbackSecond - expected\.playbackSecond\) <= toleranceSeconds/u,
  );

  assert.match(
    transactions,
    /targetMediaPath: targetMediaPath,[\s\S]*?targetMediaKey: targetMediaKey,[\s\S]*?queuedTimeline: "",\s*queuedRevision: 0,\s*lastAppliedRevision: 0,\s*handoffPending: false/u,
  );
  assert.doesNotMatch(transactions, /queuedControlInputTick|subtitleFallbackLastControlInputTick/u);
  assert.match(
    transactions,
    /static QueueSubtitleFallbackUserTimeline[\s\S]*?transaction\.userOwned := true[\s\S]*?transaction\.queuedRevision \+= 1[\s\S]*?transaction\.queuedTimeline := \{/u,
  );
  assert.match(
    transactions,
    /static ObserveScopedVlcTimeline[\s\S]*?CapturePlaybackPositionSnapshot\(this\.subtitleTrackProbeTimeoutMs\)[\s\S]*?baseline := \(isReplacement[\s\S]*?transaction\.lastAppliedRevision = transaction\.queuedRevision\)[\s\S]*?\? transaction\.queuedTimeline[\s\S]*?: transaction\.original[\s\S]*?PlaybackPositionSnapshotAtTick\(baseline, observed\.capturedTick\)[\s\S]*?PlaybackTimelineSnapshotsMatch\(expected, observed, 1\.75, 0\.4\)\s*\r?\n\s*return false[\s\S]*?StageObservedSubtitleFallbackTimeline\(token, observed\)/u,
  );
  assert.doesNotMatch(transactions, /ObserveScopedVlcPhysicalInput|queuedTimeline := ""/u);
  const applyStart = transactions.indexOf("    static ApplyQueuedSubtitleFallbackUserTimeline");
  const scheduleHandoffStart = transactions.indexOf("    static ScheduleQueuedSubtitleFallbackUserTimeline", applyStart);
  const apply = transactions.slice(applyStart, scheduleHandoffStart);
  const applySeekIndex = apply.indexOf("this.SeekAbsoluteSeconds(desired.playbackSecond)");
  const applyStateIndex = apply.indexOf("this.SetPlaybackState(desired.wasPlaying)", applySeekIndex);
  const applyCommitIndex = apply.indexOf("transaction.lastAppliedRevision := queuedRevision", applyStateIndex);
  assert.ok(applyStart >= 0 && applySeekIndex > 0 && applyStateIndex > applySeekIndex && applyCommitIndex > applyStateIndex);
  assert.match(
    apply,
    /queuedRevision := transaction\.queuedRevision[\s\S]*?current\.mediaKey != transaction\.targetMediaKey[\s\S]*?current\.playlistId != transaction\.replacementPlaylistId/u,
  );
  assert.ok((apply.match(/transaction\.queuedRevision != queuedRevision/gu) || []).length >= 3);
  assert.ok((apply.match(/CurrentMediaMatchesSnapshot\(current, this\.subtitleTrackProbeTimeoutMs\)/gu) || []).length >= 2);
  assert.doesNotMatch(apply, /if !this\.(?:SeekAbsoluteSeconds|SetPlaybackState)/u);
  assert.match(
    apply,
    /SeekAbsoluteSeconds\(desired\.playbackSecond\)[\s\S]*?SetPlaybackState\(desired\.wasPlaying\)[\s\S]*?Sleep\(45\)[\s\S]*?verified := this\.CapturePlaybackPositionSnapshot[\s\S]*?PlaybackTimelineSnapshotsMatch\(desired, verified, 1\.5, 0\.4\)[\s\S]*?lastAppliedRevision := queuedRevision/u,
  );
  assert.match(
    transactions,
    /static ScheduleQueuedSubtitleFallbackUserTimeline[\s\S]*?transaction\.handoffPending := true[\s\S]*?SetTimer\(ObjBindMethod\(this, "TryQueuedSubtitleFallbackUserTimeline"/u,
  );
  assert.match(
    transactions,
    /static TryQueuedSubtitleFallbackUserTimeline[\s\S]*?transaction\.queuedRevision = appliedRevision[\s\S]*?EndSubtitleFallbackTimelineTransaction\(token\)[\s\S]*?if finalAttempt \{[\s\S]*?VLC: действие не применено/u,
  );
  assert.match(
    fallback,
    /transaction\.lastAppliedRevision != transaction\.queuedRevision[\s\S]*?keepFallbackTimeline := this\.ScheduleQueuedSubtitleFallbackUserTimeline\([\s\S]*?if !keepFallbackTimeline\s*\r?\n\s*this\.EndSubtitleFallbackTimelineTransaction/u,
  );
  assert.doesNotMatch(transactions, /OpenMediaWithSubtitleFile|in_play&input=/u);
});

test("VLC fallback errors identify only a confirmed replacement playlist session", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const fallbackStart = source.indexOf("    static OpenMediaWithSubtitleFile");
  const fallbackEnd = source.indexOf("    static WaitForSubtitleTrack", fallbackStart);
  const fallback = source.slice(fallbackStart, fallbackEnd);
  const commandIndex = fallback.indexOf('command := "in_play&input="');
  const confirmationIndex = fallback.indexOf("fallbackPlaylistId := openedMedia.playlistId");
  const markerIndex = fallback.indexOf("WithSubtitleFallbackSession(operationError, fallbackPlaylistId)");

  assert.ok(fallbackStart >= 0 && fallbackEnd > fallbackStart);
  assert.ok(commandIndex > 0 && confirmationIndex > commandIndex && markerIndex > confirmationIndex);
  assert.doesNotMatch(fallback.slice(0, commandIndex), /WithSubtitleFallbackSession|subtitle-fallback-session:/u);
  assert.match(
    fallback,
    /if \(openedMedia\.playlistId = "" \|\| openedMedia\.playlistId = previousPlaylistId\)[\s\S]*?fallbackPlaylistId := openedMedia\.playlistId/u,
  );
  assert.match(fallback, /WithSubtitleFallbackSession\(operationError, fallbackPlaylistId\)/u);
  assert.match(fallback, /WithSubtitleFallbackSession\(restoreError, fallbackPlaylistId\)/u);
  assert.match(
    fallback,
    /desiredTimeline := this\.PlaybackPositionSnapshotAtTick\(positionSnapshot\)[\s\S]*?RestorePlaybackPositionSnapshot\(\s*desiredTimeline,\s*fallbackPlaylistId,\s*operationSession,\s*pausedCurrent\s*\)[\s\S]*?return this\.SubtitleLoadResult\(selectedTrackId, fallbackPlaylistId\)/u,
  );
  assert.match(
    source,
    /static WithSubtitleFallbackSession\(err, playlistId\)[\s\S]*?Error\(err\.Message, err\.What, "subtitle-fallback-session:" playlistId\)/u,
  );
  assert.match(
    source,
    /static SubtitleFallbackPlaylistIdFromError\(err\)[\s\S]*?\^subtitle-fallback-session:\(\\d\+\)\$[\s\S]*?return match\[1\]/u,
  );
});

test("an unconfirmed VLC fallback releases only its own cooldown reservation", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const loadStart = source.indexOf("    static LoadSubtitle");
  const loadEnd = source.indexOf("    static ConfirmedSubtitleLoadResult", loadStart);
  const loadSubtitle = source.slice(loadStart, loadEnd);
  const beginStart = source.indexOf("    static BeginSubtitleFallback");
  const beginEnd = source.indexOf("    static RememberSubtitleSessionTrack", beginStart);
  const reservation = source.slice(beginStart, beginEnd);

  assert.ok(loadStart >= 0 && loadEnd > loadStart && beginStart >= 0 && beginEnd > beginStart);
  assert.match(
    loadSubtitle,
    /fallbackReservation := this\.BeginSubtitleFallback[\s\S]*?catch as fallbackErr[\s\S]*?SubtitleFallbackPlaylistIdFromError\(fallbackErr\) = ""[\s\S]*?RollbackSubtitleFallback\(fallbackReservation\)/u,
  );
  assert.match(reservation, /subtitleFallbackReservationToken \+= 1[\s\S]*?token: this\.subtitleFallbackReservationToken/u);
  assert.match(
    reservation,
    /static RollbackSubtitleFallback\(reservation\)[\s\S]*?reservation\.token != this\.subtitleFallbackReservationToken[\s\S]*?reservation\.key != this\.lastSubtitleFallbackKey/u,
  );
  assert.match(reservation, /lastSubtitleFallbackKey := ""[\s\S]*?lastSubtitleFallbackTick := 0/u);
  assert.match(
    source,
    /static ResetProcessSessionState\(\)[\s\S]*?subtitleFallbackReservationToken \+= 1[\s\S]*?lastSubtitleFallbackKey := ""/u,
  );
});

test("VLC commands use the lightweight endpoint with an explicit cooldown recovery bypass", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const sendStart = source.indexOf("    static SendCommand");
  const sendEnd = source.indexOf("    static SendStatusCommand", sendStart);
  const sendCommand = source.slice(sendStart, sendEnd);
  const statusCommandStart = sendEnd;
  const statusCommandEnd = source.indexOf("    static BeginUserControlSession", statusCommandStart);
  const sendStatusCommand = source.slice(statusCommandStart, statusCommandEnd);
  const controlStart = source.indexOf("    static SendControlCommand");
  const controlEnd = source.indexOf("    static RememberPlaybackState", controlStart);
  const sendControlCommand = source.slice(controlStart, controlEnd);
  const snapshotStart = source.indexOf("    static GetCurrentSessionSnapshot");
  const snapshotEnd = source.indexOf("    static GetCurrentMediaInfo", snapshotStart);
  const snapshot = source.slice(snapshotStart, snapshotEnd);

  assert.match(sendCommand, /static SendCommand\(command, responseTimeoutMs := 100, allowDuringCooldown := false\)/u);
  assert.match(sendCommand, /if !allowDuringCooldown && this\.IsHttpCoolingDown\(\)\s*\r?\n\s*return false/u);
  assert.match(sendCommand, /this\.playlistUrl "\?command=" command/u);
  assert.doesNotMatch(sendCommand, /this\.statusUrl "\?command=" command/u);
  assert.match(sendStatusCommand, /this\.statusUrl "\?command=" command/u);
  assert.doesNotMatch(sendStatusCommand, /this\.playlistUrl "\?command=" command/u);
  assert.match(source, /this\.SendStatusCommand\("addsubtitle&val=" this\.UrlEncode\(subtitleInput\), 350\)/u);
  // CapsLock/scrub must hit status.xml first — playlist-only commands can silently no-op.
  assert.match(sendControlCommand, /this\.statusUrl "\?command=" command/u);
  assert.match(sendControlCommand, /this\.playlistUrl "\?command=" command/u);
  assert.match(snapshot, /static GetCurrentSessionSnapshot\(allowDuringCooldown := false\)/u);
  assert.match(snapshot, /if !allowDuringCooldown && this\.IsHttpCoolingDown\(\)/u);
  assert.match(source, /baselineSession := this\.GetCurrentSessionSnapshot\(true\)/u);
  assert.match(source, /this\.SendCommand\("pl_forceresume", 150, true\)/u);
  assert.match(source, /subtitleAttachMaxPolls := 5/u);
  assert.match(source, /while \(A_TickCount < deadline && attempts < this\.subtitleAttachMaxPolls\)/u);
});

test("subtitle soft-load passes a media path hint from the matched job", () => {
  const appControllerSource = readAppControllerSource();
  assert.match(appControllerSource, /static TryLoadActiveSubtitleIntoVlc\(token := 0, allowFallback := false/u);
  assert.match(
    appControllerSource,
    /VlcController\.LoadSubtitle\(subtitlePath,\s*allowFallback,\s*mediaPathHint,\s*currentMedia\)/u,
  );
  assert.match(appControllerSource, /mediaPathHint := currentMedia\.path/u);
  assert.match(appControllerSource, /job\.sourcePath/u);
});

test("OpenJobMedia hides the dashboard only after a successful open and leaves loading to exact adoption", () => {
  const pathsPlaybackSource = fs.readFileSync(
    path.resolve(__dirname, "../includes/job_manager/paths_playback.ahk"),
    "utf8",
  );
  const openStart = pathsPlaybackSource.indexOf("    static OpenJobMedia");
  const openEnd = pathsPlaybackSource.indexOf("    static OpenActiveTranscriptionPrompt", openStart);
  const openJobMedia = pathsPlaybackSource.slice(openStart, openEnd);

  assert.ok(openStart >= 0 && openEnd > openStart);
  assert.match(
    openJobMedia,
    /result := this\.OpenPath\(playbackPath, message\)[\s\S]*?if result\.ok \{[\s\S]*?Dashboard\.Hide\(\)[\s\S]*?return result/u,
  );
  assert.doesNotMatch(openJobMedia, /ScheduleActiveSubtitleLoad|TryLoadActiveSubtitleIntoVlc/u);
});

test("subtitle soft-load never bypasses the dashboard UI-thread guard", () => {
  const appControllerSource = readAppControllerSource();
  assert.match(appControllerSource, /static ScheduleActiveSubtitleLoad\(allowFallback := false\)/u);
  assert.match(appControllerSource, /vlcSubtitleFallbackPending := true/u);
  assert.match(appControllerSource, /vlcSubtitleLoadPending := true/u);
  assert.match(
    appControllerSource,
    /VlcController\.LoadSubtitle\(subtitlePath,\s*allowFallback,\s*mediaPathHint,\s*currentMedia\)/u,
  );
  assert.match(
    appControllerSource,
    /static TryLoadActiveSubtitleIntoVlc\(token := 0, allowFallback := false, \*\) \{[\s\S]*?if Dashboard\.IsOpen\(\) \{[\s\S]*?vlcSubtitleLoadPending := true[\s\S]*?return false/u,
  );
  assert.match(
    appControllerSource,
    /static ScheduleActiveSubtitleLoad\(allowFallback := false\) \{[\s\S]*?if Dashboard\.IsOpen\(\) \{[\s\S]*?vlcSubtitleLoadPending := true[\s\S]*?return false/u,
  );
  assert.match(appControllerSource, /static CancelActiveSubtitleLoad\(/u);
  assert.match(
    appControllerSource,
    /if \(loadKey = this\.vlcSubtitleLoadKey && this\.vlcSubtitleTrackId != ""\)[\s\S]*?return true/u,
  );
  const scheduleStart = appControllerSource.indexOf("    static ScheduleActiveSubtitleLoad");
  const scheduleEnd = appControllerSource.indexOf("    static CancelActiveSubtitleLoad", scheduleStart);
  assert.doesNotMatch(appControllerSource.slice(scheduleStart, scheduleEnd), /vlcSubtitleLoadKey := ""/u);
  assert.match(
    appControllerSource,
    /loadResult := VlcController\.LoadSubtitle\(subtitlePath, allowFallback, mediaPathHint, currentMedia\)[\s\S]*?loadResult\.trackId = "" \|\| loadResult\.playlistId = ""[\s\S]*?CommitSubtitleLoadIfCurrent\(loadKey, loadResult/u,
  );
  assert.match(
    appControllerSource,
    /static EnsureActiveSubtitleLoaded\(\*\)[\s\S]*?if \(this\.vlcSubtitleLoadKey != "" && this\.vlcSubtitleTrackId != ""\)\s*\r?\n\s*return true/u,
  );
});

test("foreground VLC does not postpone exact subtitle loading after the control grace", () => {
  const source = readAppControllerSource();
  const method = (name, nextName) => {
    const start = source.indexOf(`    static ${name}`);
    const end = source.indexOf(`    static ${nextName}`, start + 12);
    assert.ok(start >= 0 && end > start, `missing AppController method: ${name}`);
    return source.slice(start, end);
  };

  const controlProtection = method("IsVlcUserControlProtected", "IsVlcUserFocusProtected");
  const focusProtection = method("IsVlcUserFocusProtected", "MarkVlcUserFocusGrace");
  assert.match(source, /static vlcUserControlGraceUntil := 0/u);
  assert.match(controlProtection, /return A_TickCount < this\.vlcUserControlGraceUntil/u);
  assert.doesNotMatch(controlProtection, /IsVlcForeground|WinActive/u);
  assert.match(
    focusProtection,
    /return A_TickCount < this\.vlcUserFocusGraceUntil \|\| this\.IsVlcForeground\(\)/u,
  );

  for (const [name, nextName] of [
    ["FlushPendingSubtitleLoadAfterHotkey", "TryLoadActiveSubtitleIntoVlc"],
    ["TryLoadActiveSubtitleIntoVlc", "TryRecoverLateObservedSubtitle"],
    ["EnsureActiveSubtitleLoaded", "PollVlcMediaSession"],
    ["PollVlcMediaSession", "SampleVlcPlaybackWhileTyping"],
    ["TickVlcPlaybackPosition", "CompletePipelineSession"],
    ["RememberCurrentVlcPlaybackPosition", "FlushVlcPlaybackPosition"],
  ]) {
    const body = method(name, nextName);
    assert.match(body, /IsVlcUserControlProtected\(\)/u, `${name} must honor bounded control grace`);
    assert.doesNotMatch(
      body,
      /IsVlcUserFocusProtected\(\)/u,
      `${name} must continue after the grace while VLC stays foreground`,
    );
  }

  const suspendForDashboard = method("SuspendVlcForDashboardOpen", "RestoreVlcAfterDashboardHide");
  assert.match(suspendForDashboard, /IsVlcUserFocusProtected\(\)/u);
  const showHandler = method("_OnVlcExistAndShow", "_OnVlcActive");
  assert.match(showHandler, /MarkVlcUserFocusGrace\(\)/u);
  assert.match(showHandler, /!this\.IsVlcForeground\(\) && \(this\.vlcParkedForEditorFocus \|\| this\.IsUserMinimizedVlc\(mainHwnd\)\)/u);
  assert.doesNotMatch(showHandler, /MarkVlcUserControlGrace\(\)/u);
  const userControl = method("NoteVlcUserControl", "ReleaseVlcEditorMinimizeLock");
  assert.match(userControl, /MarkVlcUserFocusGrace\(graceMs\)/u);
  assert.match(userControl, /MarkVlcUserControlGrace\(graceMs\)/u);
  const activeHandler = method("_OnVlcActive", "_OnVlcMinimize");
  const restoreHandler = method("_OnVlcRestore", "_OnVlcNotExist");
  assert.match(restoreHandler, /if this\.IsVlcForeground\(\)\s+this\.ClearUserMinimizedVlc\(hwnd\)/u);
  assert.match(source, /static vlcForegroundHwnd := 0/u);
  assert.match(activeHandler, /MarkVlcUserFocusGrace\(\)/u);
  assert.doesNotMatch(activeHandler, /MarkVlcUserControlGrace\(\)/u);
  assert.match(
    activeHandler,
    /isNewForegroundSession := hwnd && hwnd != this\.vlcForegroundHwnd[\s\S]*?if isNewForegroundSession\s*\r?\n\s*this\.CancelActiveSubtitleLoad\(true\)/u,
  );
  const inactiveHandler = method("_OnVlcNotActive", "InitExistingVlc");
  assert.match(inactiveHandler, /if hwnd && hwnd = this\.vlcForegroundHwnd\s*\r?\n\s*this\.vlcForegroundHwnd := 0/u);
});

test("VLC position and subtitle work starts only after the exact media session is adopted", () => {
  const source = readAppControllerSource();
  const loadStart = source.indexOf("    static TryLoadActiveSubtitleIntoVlc");
  const loadEnd = source.indexOf("    static TryRecoverLateObservedSubtitle", loadStart);
  const tickStart = source.indexOf("    static TickVlcPlaybackPosition");
  const tickEnd = source.indexOf("    static CompletePipelineSession", tickStart);
  const sampleStart = source.indexOf("    static SampleVlcPlaybackWhileTyping");
  const sampleEnd = source.indexOf("    static TrackVlcMediaSessionChange", sampleStart);
  const rememberStart = source.indexOf("    static RememberVlcPlaybackPosition");
  const rememberEnd = source.indexOf("    static IsExactVlcSessionSample", rememberStart);
  const load = source.slice(loadStart, loadEnd);
  const tick = source.slice(tickStart, tickEnd);
  const sample = source.slice(sampleStart, sampleEnd);
  const remember = source.slice(rememberStart, rememberEnd);

  assert.ok(
    loadStart >= 0 &&
      loadEnd > loadStart &&
      tickStart >= 0 &&
      tickEnd > tickStart &&
      sampleStart >= 0 &&
      sampleEnd > sampleStart &&
      rememberStart >= 0 &&
      rememberEnd > rememberStart,
  );

  const loadExactIndex = load.indexOf("!this.IsExactVlcSessionSample(currentMedia, snapshot.status)");
  const loadPendingSeekIndex = load.indexOf("VlcController.IsScheduledSeekPendingFor(", loadExactIndex);
  const loadTrackIndex = load.indexOf("this.TrackVlcMediaSessionChange(currentMedia, snapshot.status)");
  const loadTrackedGuardIndex = load.indexOf("!this.IsTrackedVlcMediaSession(currentMedia)", loadTrackIndex);
  const loadRememberIndex = load.indexOf(
    "this.RememberVlcPlaybackPosition(currentMedia, false, snapshot.status)",
    loadTrackedGuardIndex,
  );
  const loadSubtitleIndex = load.indexOf("VlcController.LoadSubtitle(", loadRememberIndex);
  assert.ok(
    loadExactIndex > 0 &&
      loadPendingSeekIndex > loadExactIndex &&
      loadTrackIndex > loadPendingSeekIndex &&
      loadTrackedGuardIndex > loadTrackIndex &&
      loadRememberIndex > loadTrackedGuardIndex &&
      loadSubtitleIndex > loadRememberIndex,
  );
  assert.match(
    load.slice(loadTrackIndex, loadRememberIndex),
    /TrackVlcMediaSessionChange[\s\S]*?vlcSubtitleLoadPending := true[\s\S]*?return false[\s\S]*?if !this\.IsTrackedVlcMediaSession\(currentMedia\)[\s\S]*?vlcSubtitleLoadPending := true[\s\S]*?return false/u,
  );
  const cancelledErrorIndex = load.indexOf("VlcController.IsSubtitleOperationCancelledError(err)", loadSubtitleIndex);
  const recordFailureIndex = load.indexOf("this.RecordSubtitleLoadFailure(", cancelledErrorIndex);
  assert.ok(cancelledErrorIndex > loadSubtitleIndex && recordFailureIndex > cancelledErrorIndex);

  const tickExactIndex = tick.indexOf("!this.IsExactVlcSessionSample(currentMedia, snapshot.status)");
  const tickTrackIndex = tick.indexOf("this.TrackVlcMediaSessionChange(currentMedia, snapshot.status)");
  const tickSampleIndex = tick.indexOf("this.SampleVlcPlaybackWhileTyping(currentMedia, snapshot.status)");
  const tickRememberIndex = tick.indexOf("this.RememberVlcPlaybackPosition(currentMedia, false, snapshot.status)");
  assert.ok(
    tickExactIndex > 0 &&
      tickTrackIndex > tickExactIndex &&
      tickSampleIndex > tickTrackIndex &&
      tickRememberIndex > tickSampleIndex,
  );

  const sampleExactIndex = sample.indexOf("!this.IsExactVlcSessionSample(currentMedia, status)");
  const sampleTrackedIndex = sample.indexOf("!this.IsTrackedVlcMediaSession(currentMedia)");
  const samplePendingIndex = sample.indexOf("VlcController.IsScheduledSeekPendingFor(", sampleTrackedIndex);
  const sampleSecondIndex = sample.indexOf("seconds := this.CurrentVlcSecondFromStatus(status)", samplePendingIndex);
  assert.ok(
    sampleExactIndex > 0 &&
      sampleTrackedIndex > sampleExactIndex &&
      samplePendingIndex > sampleTrackedIndex &&
      sampleSecondIndex > samplePendingIndex,
  );

  const rememberExactIndex = remember.indexOf("!this.IsExactVlcSessionSample(currentMedia, status)");
  const rememberTrackedIndex = remember.indexOf("!this.IsTrackedVlcMediaSession(currentMedia)", rememberExactIndex);
  const rememberPendingIndex = remember.indexOf("VlcController.IsScheduledSeekPendingFor(", rememberTrackedIndex);
  const rememberSecondIndex = remember.indexOf("seconds := this.CurrentVlcSecondFromStatus(status)", rememberPendingIndex);
  assert.ok(
    rememberExactIndex > 0 &&
      rememberTrackedIndex > rememberExactIndex &&
      rememberPendingIndex > rememberTrackedIndex &&
      rememberSecondIndex > rememberPendingIndex,
  );
});

test("VLC subtitle target syncs playing-file sibling and soft-loads via AppData sidecar", () => {
  const appControllerSource = readAppControllerSource();
  const targetStart = appControllerSource.indexOf("    static SubtitleTargetForVlcMedia");
  const targetEnd = appControllerSource.indexOf("    static SubtitleJobForVlcMedia", targetStart);
  const subtitleTarget = appControllerSource.slice(targetStart, targetEnd);
  const helperStart = appControllerSource.indexOf("    static VlcSubtitlePathForJob");
  const helperEnd = appControllerSource.indexOf("    static SuppressPlaybackChoiceForPath", helperStart);
  const subtitleHelper = appControllerSource.slice(helperStart, helperEnd);

  assert.ok(targetStart >= 0 && targetEnd > targetStart && helperStart >= 0 && helperEnd > helperStart);
  assert.doesNotMatch(subtitleTarget, /RemoveGeneratedExternalSubtitleSidecars\(/u);
  assert.match(subtitleTarget, /this\.VlcSubtitlePathForJob\(job, currentMedia\.path\)/u);
  assert.match(subtitleHelper, /SyncSubtitleSidecarForMedia\(job,\s*mediaPath,\s*subtitlePath\)/u);
  assert.match(subtitleHelper, /SyncSubtitleSidecars\(job,\s*subtitlePath\)/u);
  assert.match(subtitleHelper, /RemoveGeneratedSourceSubtitleSidecar\(job,\s*subtitlePath\)/u);
  assert.match(subtitleHelper, /SyncVlcSubtitleSidecar\(job,\s*subtitlePath\)/u);
  assert.match(
    subtitleTarget,
    /matchingJobs := this\.JobsForVlcMedia\(currentMedia\)[\s\S]*?if \(matchingJobs\.Length > 0\)[\s\S]*?if \(matchingJobs\.Length != 1\)[\s\S]*?return ""[\s\S]*?SiblingSubtitleForVlcMedia/u,
  );
  assert.ok(
    subtitleHelper.indexOf("SyncSubtitleSidecarForMedia(job, mediaPath, subtitlePath)") <
      subtitleHelper.indexOf("SyncVlcSubtitleSidecar(job, subtitlePath)"),
  );
  assert.match(
    appControllerSource,
    /static InitExistingVlc\([\s\S]*?ScheduleActiveSubtitleLoad\(\)/u,
  );
  const initStart = appControllerSource.indexOf("    static InitExistingVlc");
  const initEnd = appControllerSource.indexOf("    static RunDebouncedSubtitleRefresh", initStart);
  assert.doesNotMatch(appControllerSource.slice(initStart, initEnd), /ScheduleActiveSubtitleLoad\(true\)/u);
  assert.match(appControllerSource, /static EnsureActiveSubtitleSidecarFiles\(/u);
  assert.match(
    appControllerSource,
    /static TrackVlcMediaSessionChange[\s\S]*?EnsureActiveSubtitleSidecarFiles\(currentMedia\)/u,
  );
});

test("playback keeps existing Desktop siblings without synchronizing new automatic ones", () => {
  const sidecarsSource = fs.readFileSync(path.resolve(__dirname, "../includes/job_manager/sidecars.ahk"), "utf8");
  assert.match(sidecarsSource, /static IsDesktopMediaPath\(path\)/u);
  assert.match(
    sidecarsSource,
    /static RemoveGeneratedSourceSubtitleSidecar[\s\S]*?IsDesktopMediaPath\(job\.sourcePath\)[\s\S]*?return false/u,
  );

  const pipelineSource = fs.readFileSync(
    path.resolve(__dirname, "../includes/job_manager/pipeline_playback.ahk"),
    "utf8",
  );
  const pathsStart = pipelineSource.indexOf("static SubtitleSyncMediaPaths(job)");
  const pathsEnd = pipelineSource.indexOf("static NeedsPipelinePlaybackFinalize(", pathsStart);
  assert.ok(pathsStart >= 0 && pathsEnd > pathsStart);
  const syncPaths = pipelineSource.slice(pathsStart, pathsEnd);
  assert.match(syncPaths, /IsPathUnderDir\(jobDirKey, mediaPath\)/u);
  assert.doesNotMatch(syncPaths, /job\.sourcePath|Desktop/u);
});

test("VLC media session change schedules subtitle soft-load for Desktop opens", () => {
  const appControllerSource = readAppControllerSource();
  const trackStart = appControllerSource.indexOf("    static TrackVlcMediaSessionChange");
  const trackEnd = appControllerSource.indexOf("    static ScheduleLinkedTimelineRestore", trackStart);
  const trackChange = appControllerSource.slice(trackStart, trackEnd);

  assert.ok(trackStart >= 0 && trackEnd > trackStart);
  assert.match(trackChange, /ScheduleActiveSubtitleLoad\(true\)/u);
});

test("VLC subtitle sidecars use ASCII job ids to avoid Cyrillic addsubtitle failures", () => {
  const sidecarsSource = fs.readFileSync(path.resolve(__dirname, "../includes/job_manager/sidecars.ahk"), "utf8");
  assert.match(sidecarsSource, /static VlcSubtitleSidecarNameNoExt\(job\)/u);
  assert.match(sidecarsSource, /if \(job\.id != ""\)\s*\r?\n\s*return job\.id/u);
  assert.match(sidecarsSource, /static VlcSubtitleSidecarCleanupNames\(job\)/u);
});

test("VLC playback hotkeys work globally while a VLC window exists", () => {
  const hotkeysSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotkeys.ahk"), "utf8");
  const editorContextSource = fs.readFileSync(path.resolve(__dirname, "../includes/editor_context.ahk"), "utf8");

  assert.match(hotkeysSource, /id: "vlcPlayPause"[\s\S]*?context: "vlcControl"[\s\S]*?contextName: "В любом окне при VLC"/u);
  assert.match(hotkeysSource, /case "vlcControl":\s*\r?\n\s*predicate := \(\*\) => WinExist\("ahk_exe vlc\.exe"\)/u);
  assert.doesNotMatch(hotkeysSource, /EditorContext\.IsVlcControlContext/u);
  assert.doesNotMatch(editorContextSource, /IsVlcControlContext/u);
  assert.match(editorContextSource, /static processNames := \["Code\.exe"\]/u);
  assert.doesNotMatch(editorContextSource, /Cursor\.exe/u);
});

test("VLC user playback hotkeys cancel every delayed timeline restore generation", () => {
  const appControllerSource = readAppControllerSource();
  const vlcControllerSource = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const handlersSource = fs.readFileSync(
    path.resolve(__dirname, "../includes/hotkeys_handlers.ahk"),
    "utf8",
  );
  const cancelStart = appControllerSource.indexOf("    static CancelPendingVlcTimelineRestoreForUserAction");
  const cancelEnd = appControllerSource.indexOf("    static ", cancelStart + 12);
  const cancelBody = appControllerSource.slice(cancelStart, cancelEnd);

  assert.ok(cancelStart >= 0 && cancelEnd > cancelStart);
  assert.match(cancelBody, /vlcTimelineRestoreToken \+= 1/u);
  assert.match(cancelBody, /vlcMediaSwitchToken \+= 1/u);
  assert.doesNotMatch(cancelBody, /vlcLaunchSeekToken/u);
  assert.match(cancelBody, /ReleaseVlcMediaSwitchLock\(\)/u);
  assert.match(cancelBody, /VlcController\.CancelScheduledSeek\(true\)/u);
  assert.match(cancelBody, /VlcController\.ReleaseSubtitleFallbackTimelineForUserControl\(\)/u);
  assert.match(
    vlcControllerSource,
    /static ReleaseSubtitleFallbackTimelineForUserControl\(\)[\s\S]*?subtitleFallbackTimelineToken \+= 1[\s\S]*?subtitleFallbackTimeline := ""/u,
  );
  assert.match(
    vlcControllerSource,
    /static CancelScheduledSeek\(userOwnsTimeline := false\)[\s\S]*?if userOwnsTimeline\s*\r?\n\s*this\.MarkSubtitleFallbackTimelineUserOwned\(\)/u,
  );
  assert.doesNotMatch(
    vlcControllerSource,
    /FinishCancelledScheduledTimeline/u,
  );

  const logicalStart = vlcControllerSource.indexOf("    static SubtitleFallbackLogicalTimeline");
  const restoreStart = vlcControllerSource.indexOf("    static RestorePlaybackPositionSnapshot", logicalStart);
  const logicalTransaction = vlcControllerSource.slice(logicalStart, restoreStart);
  assert.match(
    logicalTransaction,
    /static QueueSubtitleFallbackUserTimeline[\s\S]*?transaction\.userOwned := true[\s\S]*?transaction\.queuedRevision \+= 1/u,
  );
  assert.match(
    vlcControllerSource,
    /static PlayPauseWithBackstep[\s\S]*?SubtitleFallbackLogicalTimeline\(\)[\s\S]*?QueueSubtitleFallbackUserTimeline\([\s\S]*?LivePlaybackStateForControl\(/u,
  );
  assert.match(
    vlcControllerSource,
    /static LivePlaybackStateForControl\(\)[\s\S]*?CachedPlaybackState\(8000\)[\s\S]*?ProbeStatusForControl\(/u,
  );
  assert.match(
    vlcControllerSource,
    /static EnsureControlPlaybackState\(shouldPlay\)[\s\S]*?pl_forceresume[\s\S]*?pl_forcepause[\s\S]*?pl_pause[\s\S]*?RememberPlaybackState\(desired\)/u,
  );
  assert.doesNotMatch(
    vlcControllerSource.slice(
      vlcControllerSource.indexOf("    static EnsureControlPlaybackState"),
      vlcControllerSource.indexOf("    static SendScrubCommand"),
    ),
    /LivePlaybackStateForControl\(/u,
  );
  assert.match(
    vlcControllerSource,
    /static SendControlCommand\([\s\S]*?statusUrl "\?command=" command[\s\S]*?playlistUrl "\?command=" command/u,
  );
  assert.match(
    vlcControllerSource,
    /static SendScrubCommand\([\s\S]*?SendControlCommand\(/u,
  );
  assert.match(
    vlcControllerSource,
    /static GetScrubSeekSnapshot\(allowCached := true\)[\s\S]*?ProbeStatusForControl\(/u,
  );
  assert.match(
    vlcControllerSource,
    /static PlayPauseWithBackstep[\s\S]*?EnsureControlPlaybackState\(false\)[\s\S]*?seek&val=-" stepSeconds[\s\S]*?EnsureControlPlaybackState\(true\)/u,
  );
  assert.match(
    handlersSource,
    /ToggleOrForwardScrubVlc\([\s\S]*?pendingToggle := true[\s\S]*?Thread "NoTimers", true[\s\S]*?ToggleVlcPlayback\(\)/u,
  );
  assert.match(
    handlersSource,
    /WaitForHotkeyHold\([\s\S]*?KeyWait\(triggerKey,\s*"T" timeoutSec\)/u,
  );
  assert.match(
    handlersSource,
    /RewindVlc\([\s\S]*?Thread "NoTimers", true[\s\S]*?BeginScrubSession\(\)/u,
  );
  assert.match(
    handlersSource,
    /BeginVlcUserControl\(\)[\s\S]*?NoteVlcUserControl\(10000, 10000\)[\s\S]*?BeginUserControlSession\(1500\)/u,
  );
  assert.match(
    appControllerSource,
    /static NoteVlcUserControl\([\s\S]*?vlcUserControlResumeToken \+= 1[\s\S]*?FlushPendingSubtitleLoadAfterHotkey/u,
  );
  assert.match(
    appControllerSource,
    /static FlushPendingSubtitleLoadAfterHotkey\(resumeToken := 0[\s\S]*?resumeToken != this\.vlcUserControlResumeToken/u,
  );
  assert.match(
    handlersSource,
    /ToggleVlcPlayback\(\)[\s\S]*?BeginVlcUserControl\(\)[\s\S]*?PlayPauseWithBackstep\(\)/u,
  );
  assert.match(
    vlcControllerSource,
    /static ForceResume\(userAction := false\)[\s\S]*?if userAction[\s\S]*?QueueSubtitleFallbackUserTimeline/u,
  );
  assert.match(
    vlcControllerSource,
    /static SeekAbsolutePosition\(position, userAction := false\)[\s\S]*?if userAction[\s\S]*?QueueSubtitleFallbackUserTimeline/u,
  );
  assert.match(
    vlcControllerSource,
    /static SeekAbsoluteSeconds\(seconds, userAction := false\)[\s\S]*?if userAction[\s\S]*?QueueSubtitleFallbackUserTimeline/u,
  );

  const playbackActions = [
    ["ToggleVlcPlayback()", "ToggleOrForwardScrubVlc("],
    ["ToggleOrForwardScrubVlc(", "RewindVlc("],
    ["RewindVlc(", "ForwardScrubVlc("],
    ["ForwardScrubVlc(", "AdvanceScrubPosition("],
  ];
  for (const [startMarker, endMarker] of playbackActions) {
    const start = handlersSource.indexOf(startMarker);
    const end = handlersSource.indexOf(endMarker, start + startMarker.length);
    const body = handlersSource.slice(start, end);
    assert.ok(start >= 0 && end > start, `missing VLC hotkey body: ${startMarker}`);
    assert.match(
      body,
      /BeginVlcUserControl\(\)/u,
      `${startMarker} must open the non-blocking VLC user-control session`,
    );
  }
  assert.match(handlersSource, /BeginScrubSession\(\)/u);
  assert.match(handlersSource, /ForceResumeScrub\(\)/u);
  assert.match(handlersSource, /GetScrubSeekSnapshot\(\)/u);
  assert.match(handlersSource, /SeekScrubPosition\(position\)/u);
  assert.match(handlersSource, /SendScrubCommand\("seek&val=-1"/u);
  assert.match(handlersSource, /SendScrubCommand\("seek&val=%2B" stepSeconds/u);
  assert.match(handlersSource, /AdvanceScrubPosition\(/u);
  assert.match(
    handlersSource,
    /AdvanceScrubPosition\(position, mediaLength, lastTick, nowTick, deltaSeconds\)[\s\S]*?elapsedSeconds := Max\(0, nowTick - lastTick\) \/ 1000[\s\S]*?position \+ \(elapsedSeconds \/ mediaLength\) \+ \(deltaSeconds \/ mediaLength\)/u,
  );
  assert.match(handlersSource, /SleepScrubPlayWindow\(/u);
  assert.match(handlersSource, /SleepScrubHoldInterval\(/u);
  assert.match(handlersSource, /rewindPlayWindowMs/u);
  assert.match(handlersSource, /EndScrubSession\(\)/u);
  assert.doesNotMatch(handlersSource, /SeekAbsolutePosition\(position, true\)/u);
  assert.doesNotMatch(handlersSource, /GetSeekSnapshot\(\)/u);
  assert.match(vlcControllerSource, /static rewindPlayWindowMs := 180/u);
  assert.match(
    vlcControllerSource,
    /static GetScrubSeekSnapshot\(allowCached := true\)[\s\S]*?if allowCached[\s\S]*?ProjectCachedScrubSnapshot\(\)[\s\S]*?ProbeStatusForControl\(/u,
  );
  assert.match(
    vlcControllerSource,
    /static SendScrubCommand\([\s\S]*?this\.playlistUrl "\?command=" command[\s\S]*?SendControlCommand\(/u,
  );
  {
    const rewindStart = handlersSource.indexOf("RewindVlc(");
    const rewindEnd = handlersSource.indexOf("ForwardScrubVlc(", rewindStart + 1);
    const rewindBody = handlersSource.slice(rewindStart, rewindEnd > rewindStart ? rewindEnd : handlersSource.length);
    assert.match(rewindBody, /GetScrubSeekSnapshot\(false\)/u);
    assert.match(rewindBody, /while \(first \|\| .*ShouldContinueHotkeyHold/u);
    assert.match(rewindBody, /if !VlcController\.SeekScrubPosition\(target\)\s*break/u);
    assert.match(rewindBody, /SleepScrubPlayWindow\(/u);
    assert.match(
      rewindBody,
      /ScrubStepSeconds\(startTick, tick,\s*VlcController\.rewindBaseStepSeconds, VlcController\.rewindMaxStepSeconds\)[\s\S]*?AdvanceScrubPosition\([\s\S]*?-stepSeconds/u,
    );
    assert.match(rewindBody, /if needsResume && VlcController\.ForceResumeScrub\(\)[\s\S]*?first := false[\s\S]*?if .*ShouldContinueHotkeyHold/u);
    assert.doesNotMatch(rewindBody, /pl_forcepause|pl_pause/u);
    assert.match(rewindBody, /KeyWait\(triggerKey\)[\s\S]*?transportGesture := ""/u);
  }
});

test("VLC control path avoids blocking on full status XML during seeks", () => {
  const vlcControllerSource = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const hotkeysHandlersSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotkeys_handlers.ahk"), "utf8");
  const appControllerSource = readAppControllerSource();
  const errorHandlerSource = fs.readFileSync(path.resolve(__dirname, "../includes/app_error_handler.ahk"), "utf8");

  assert.match(vlcControllerSource, /static statusUrl := "http:\/\/127\.0\.0\.1:8080\/requests\/status\.xml"/u);
  assert.match(vlcControllerSource, /static _ParseStatusFields\(xmlText\)/u);
  assert.match(vlcControllerSource, /static IsControlBusy\(\)/u);
  assert.match(vlcControllerSource, /static IsHttpCoolingDown\(\)/u);
  assert.match(vlcControllerSource, /static GetStatus\(\)[\s\S]*?return this\._ParseStatusFields\(xmlText\)/u);
  assert.match(vlcControllerSource, /_SendVlcRequest\([\s\S]*?markFailure := true\)/u);
  assert.match(vlcControllerSource, /if !this\.SendStatusCommand\("addsubtitle&val="/u);
  assert.doesNotMatch(vlcControllerSource, /SendSeekCommand/u);
  assert.doesNotMatch(vlcControllerSource, /inFlightSeekRequest/u);
  assert.doesNotMatch(vlcControllerSource, /pendingCommandRequests/u);
  assert.doesNotMatch(
    vlcControllerSource,
    /static GetStatus\(\)[\s\S]*?_ConvertXmlToMap\(xml\.documentElement\)/u,
  );

  assert.match(hotkeysHandlersSource, /VlcController\.SeekScrubPosition\(position\)/u);
  assert.match(hotkeysHandlersSource, /VlcController\.SendScrubCommand\(/u);
  assert.match(hotkeysHandlersSource, /VlcController\.GetScrubSeekSnapshot\(\)/u);
  assert.match(hotkeysHandlersSource, /SleepScrubPlayWindow\(/u);
  assert.doesNotMatch(hotkeysHandlersSource, /GetSeekSnapshot\(\)/u);
  assert.match(appControllerSource, /if VlcController\.IsControlBusy\(\)/u);
  assert.match(appControllerSource, /if this\.IsVlcUserFocusProtected\(\)/u);
  assert.match(errorHandlerSource, /TryLoadActiveSubtitleIntoVlc/u);
  assert.match(errorHandlerSource, /VLC не добавил дорожку субтитров/u);
});

test("VS Code timecode links target VLC half a second before the clicked timecode", () => {
  assert.equal(api.parseVlcTimecodeToSeconds("00:07:45"), 465);
  assert.equal(api.vlcTimecodeSeekTargetSeconds(465), 464.5);
  assert.equal(api.vlcTimecodeSeekTargetSeconds(0), 0);
  assert.equal(api.formatVlcSeconds(api.vlcTimecodeSeekTargetSeconds(465)), "464");
  assert.equal(api.parseVlcTimecodeToSeconds("00:60:00"), null);

  const ranges = api.findVlcTimecodeLinkRangesInText("SKU (00:07:45), затем 00:08:40, но не 00:60:00.");
  assert.deepEqual(
    ranges.map(({ start, end, timecode, seconds, seekSeconds }) => ({ start, end, timecode, seconds, seekSeconds })),
    [
      { start: 5, end: 13, timecode: "00:07:45", seconds: 465, seekSeconds: 464.5 },
      { start: 22, end: 30, timecode: "00:08:40", seconds: 520, seekSeconds: 519.5 },
    ],
  );
  assert.deepEqual(
    api.findVlcTimecodeAtPosition(textDocument(["SKU (00:07:45), затем"]), { line: 0, character: 8 }),
    { start: 5, end: 13, timecode: "00:07:45", seconds: 465, seekSeconds: 464.5 },
  );
  assert.equal(api.findVlcTimecodeAtPosition(textDocument(["SKU (00:07:45), затем"]), { line: 0, character: 4 }), null);
  assert.equal(api.findVlcTimecodeAtPosition(textDocument(["SKU (00:07:45), затем"]), { line: 0, character: 13 }), null);
  assert.equal(
    api.createVlcCommandUrl("http://127.0.0.1:8080/requests/status.xml", "seek", { val: "464" }),
    "http://127.0.0.1:8080/requests/status.xml?command=seek&val=464",
  );
});

test("VS Code selection seek resolves nearest preceding SRT cue", () => {
  api.configureVlcTimecodeLinks({
    getSubtitleSeekCorpus: () => ({ allowPositional: true }),
  });
  const srtDocument = textDocument([
    "316",
    "00:18:29,400 --> 00:18:32,160",
    "обязательно исключить воспалительные заболевания",
    "",
    "317",
    "00:18:32,160 --> 00:18:35,500",
    "В крайнем случае это уже идет до колоноскопии.",
  ]);
  const originalGetText = srtDocument.getText;
  srtDocument.getText = function getText(range) {
    if (!range) {
      return typeof originalGetText === "function"
        ? originalGetText.call(this)
        : [
            "316",
            "00:18:29,400 --> 00:18:32,160",
            "обязательно исключить воспалительные заболевания",
            "",
            "317",
            "00:18:32,160 --> 00:18:35,500",
            "В крайнем случае это уже идет до колоноскопии.",
          ].join("\n");
    }
    const line = this.lineAt(range.start.line).text;
    return line.slice(range.start.character, range.end.character);
  };

  const emptySelection = api.resolveVlcSeekTargetForSelection(srtDocument, {
    start: { line: 6, character: 2 },
    end: { line: 6, character: 2 },
    isEmpty: true,
  });
  assert.equal(emptySelection, null);

  const shortSelection = api.resolveVlcSeekTargetForSelection(srtDocument, {
    start: { line: 6, character: 0 },
    end: { line: 6, character: 1 },
    isEmpty: false,
  });
  assert.equal(shortSelection, null);

  const target = api.resolveVlcSeekTargetForSelection(srtDocument, {
    start: { line: 6, character: 0 },
    end: { line: 6, character: 16 },
    isEmpty: false,
  });
  assert.ok(target);
  assert.equal(target.timecode, "00:18:32");
  assert.equal(target.seconds, 1112.16);
  assert.equal(target.seekSeconds, 1111.66);
  assert.ok(target.source === "srt" || target.source === "subtitle-text");
  assert.equal(api.formatSecondsAsVlcTimecode(1112.16), "00:18:32");

  const editorialDocument = textDocument(["Комментарий (00:07:45) и дальше текст"]);
  editorialDocument.getText = function getText(range) {
    if (!range) {
      return this.lineAt(0).text;
    }
    return this.lineAt(range.start.line).text.slice(range.start.character, range.end.character);
  };
  const editorial = api.resolveVlcSeekTargetForSelection(editorialDocument, {
    start: { line: 0, character: 24 },
    end: { line: 0, character: 30 },
    isEmpty: false,
  });
  assert.ok(editorial);
  assert.equal(editorial.timecode, "00:07:45");
  assert.equal(editorial.source, "editorial");
});

test("VS Code selection seek finds selected text in subtitle cues without nearby timing lines", () => {
  api.configureVlcTimecodeLinks({
    getSubtitleSeekCorpus: () => ({
      preferredTime: 1131,
      blocks: [
        {
          start: 1100,
          end: 1105,
          words: [{ text: "совсем" }, { text: "другое" }],
        },
        {
          start: 1131,
          end: 1136,
          words: [{ text: "Дальше" }, { text: "другие" }, { text: "препараты" }],
        },
        {
          start: 2000,
          end: 2005,
          words: [{ text: "другие" }, { text: "препараты" }, { text: "ещё" }],
        },
      ],
    }),
  });

  const proseDocument = textDocument([
    "Модератор: Получается, вы проводите дообследование?",
    "Респондент: Дальше другие препараты, которые терапевт не применял",
  ]);
  proseDocument.getText = function getText(range) {
    if (!range) {
      return this.lineAt(0).text + "\n" + this.lineAt(1).text;
    }
    return this.lineAt(range.start.line).text.slice(range.start.character, range.end.character);
  };

  const target = api.resolveVlcSeekTargetForSelection(proseDocument, {
    start: { line: 1, character: 19 },
    end: { line: 1, character: 35 },
    isEmpty: false,
  });
  assert.equal(proseDocument.getText({ start: { line: 1, character: 19 }, end: { line: 1, character: 35 } }), "другие препараты");
  assert.ok(target);
  assert.equal(target.source, "subtitle-text");
  assert.equal(target.timecode, "00:18:51");
  assert.equal(target.seconds, 1131);
  assert.equal(target.seekSeconds, 1130.5);
});

test("VS Code selection seek finds the best partial cue inside a large manual transcript selection", () => {
  api.configureVlcTimecodeLinks({
    getSubtitleSeekCorpus: () => ({
      preferredTime: 1209,
      blocks: [
        {
          start: 1000,
          end: 1005,
          text: "Совершенно другой фрагмент про анализы и шкалы тревоги",
        },
        {
          start: 1209,
          end: 1214,
          text: "Да, могут возвращаться, если эффекта нет.",
        },
        {
          start: 1800,
          end: 1805,
          text: "если эффекта нет в другом месте записи",
        },
      ],
    }),
  });

  const largeSelection = [
    "Модератор: Доктор, а когда они возвращаются обратно к терапевту, и возвращаются ли для долгосрочного ведения?",
    "Респондент: Да, могут возвращаться, если эффекта нет.",
  ].join("\n");

  const proseDocument = textDocument(largeSelection.split("\n"));
  proseDocument.getText = function getText(range) {
    if (!range) {
      return largeSelection;
    }
    if (range.start.line === range.end.line) {
      return this.lineAt(range.start.line).text.slice(range.start.character, range.end.character);
    }
    return largeSelection;
  };

  const target = api.resolveVlcSeekTargetForSelection(proseDocument, {
    start: { line: 0, character: 0 },
    end: { line: 1, character: proseDocument.lineAt(1).text.length },
    isEmpty: false,
  });
  assert.ok(target);
  assert.equal(target.source, "subtitle-text-partial");
  assert.equal(target.timecode, "00:20:09");
  assert.equal(target.seconds, 1209);
  assert.equal(target.seekSeconds, 1208.5);
  assert.ok(target.matchWords >= 5);
});

test("VLC selection finds the start of a phrase across adjacent cues despite manual punctuation and labels", () => {
  const subtitles = [
    { start: 22, end: 24, text: "Сначала мы посмотрели" },
    { start: 24, end: 26, text: "всё варианты доставки" },
  ];
  const match = api.findBestCueForSelectedText(subtitles, "Лейла: Мы посмотрели,\nТемирлан: все варианты");
  assert.equal(match.seconds, 22);
  assert.equal(match.source, "subtitle-text");
  assert.equal(match.matchWords, 4);

  const separated = [subtitles[0], { ...subtitles[1], start: 50, end: 52 }];
  assert.equal(api.findBestCueForSelectedText(separated, "мы посмотрели все варианты"), null);
});

test("VLC selection does not mistake substrings, weak words or distant repeated phrases for a unique fragment", () => {
  assert.equal(api.findBestCueForSelectedText([{ start: 20, text: "А также заказали" }], "так же"), null);
  assert.equal(api.findBestCueForSelectedText([{ start: 20, text: "Да" }], "да"), null);

  const repeated = [
    { start: 20, text: "Давайте обсудим условия доставки" },
    { start: 80, text: "Давайте обсудим условия доставки" },
  ];
  assert.equal(api.findBestCueForSelectedText(repeated, "обсудим условия доставки"), null);
  assert.equal(api.findBestCueForSelectedText(repeated, "обсудим условия доставки", 50), null);
  assert.equal(api.findBestCueForSelectedText(repeated, "обсудим условия доставки", 78).seconds, 80);
});

test("profile installer supports dashboard-managed VS Code user settings", () => {
  const profileInstaller = fs.readFileSync(
    path.resolve(__dirname, "../resources/vscode/install-profile-extension.ps1"),
    "utf8",
  );

  assert.match(profileInstaller, /\[switch\]\s*\$OnlyUserSettings/u);
  assert.match(
    profileInstaller,
    /ConvertTo-Json\s+-InputObject\s+@\(\$merged\.ToArray\(\)\)\s+-Depth\s+20/u,
  );
  assert.doesNotMatch(
    profileInstaller,
    /\$merged\s*\|\s*ConvertTo-Json/u,
  );
  assert.match(profileInstaller, /Get-VSCodeSettingsTargets/u);
  assert.match(profileInstaller, /"editor\.inlineSuggest\.enabled"\s*=\s*\$true/u);
  assert.match(profileInstaller, /"editor\.inlineSuggest\.showToolbar"\s*=\s*"never"/u);
  const { settings } = require("../resources/vscode/transcriber-profile.json");
  assert.equal(settings["editor.inlineSuggest.edits.enabled"], undefined);
  assert.equal(settings["inlineChat.lineNaturalLanguageHint"], undefined);
  assert.equal(settings["chat.disableAIFeatures"], true);
  assert.match(profileInstaller, /"editor\.suggest\.selectionMode"\s*=\s*"never"/u);
  assert.match(profileInstaller, /"editor\.snippetSuggestions"\s*=\s*"none"/u);
  assert.match(profileInstaller, /"accessibility\.signalOptions\.volume"\s*=\s*0/u);
  assert.match(profileInstaller, /"accessibility\.signals\.lineHasInlineSuggestion"[\s\S]*?sound\s*=\s*"off"/u);
  assert.doesNotMatch(profileInstaller, /"editor\.wordBasedSuggestionsMode"\s*=/u);
  assert.doesNotMatch(profileInstaller, /"editor\.screenReaderAnnounceInlineSuggestion"\s*=/u);
});

test("profile sync preserves personal JSONC, applies only supplied dashboard keys and skips unchanged writes", () => {
  const repoRoot = path.resolve(__dirname, "..");
  const tempAppData = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-vscode-settings-"));
  const codeUser = path.join(tempAppData, "Code", "User");
  const settingsPath = path.join(codeUser, "profiles", "editing", "settings.json");

  try {
    fs.mkdirSync(path.dirname(settingsPath), { recursive: true });
    fs.mkdirSync(path.join(codeUser, "globalStorage"), { recursive: true });
    fs.writeFileSync(path.join(codeUser, "globalStorage", "storage.json"), JSON.stringify({
      userDataProfiles: [{ name: "Transcriber", location: "editing" }, { name: "Code Work", location: "coding" }],
    }));
    const untouched = [path.join(codeUser, "settings.json"), path.join(codeUser, "profiles", "coding", "settings.json"),
      path.join(tempAppData, "Cursor", "User", "settings.json")];
    const personal = '{"editor.wordWrap":"off", "editor.accessibilitySupport":"on"}';
    for (const file of untouched) {
      fs.mkdirSync(path.dirname(file), { recursive: true });
      fs.writeFileSync(file, personal);
    }
    fs.writeFileSync(
      settingsPath,
      [
        "{",
        '    "liveWordCount.enabled": true,',
        '    "editor.accessibilitySupport": "on",',
        '    "typemate.inlineAutocompleteEnabled": false,',
        '    "typemate.sageModelId": "custom-model",',
        '    "inlineChat.lineNaturalLanguageHint": false,',
        '  "[markdown]": {',
        '    "editor.wordWrap": "off",',
        '    "editor.inlineSuggest.edits.enabled": false,',
        '    "typemate.hotstringHintMinPrefixLength": 7',
        '  },',
        '    "world-clock.timezones": [',
        '        { "timezone": "America/New_York" }',
        '    ],',
        ",",
        "    // <TypeMateExtensionUserSettings>",
        "    // Managed by TypeMate dashboard for typemate-vscode.",
        '    "typemate.repeatedWordIgnorePairs": ,',
        // VS Code inserts new settings before the closing comment of the last block.
        '    "typemate.typewriterScrollEnabled": true,',
        '    "typewriterAutoScroll.enable": false,',
        "    // </TypeMateExtensionUserSettings>,",
        "    // <TypeMatePerformanceSettings>",
        "    // Managed by TypeMate for the transcription profile: lower latency while typing.",
        '    "editor.wordWrap": "on",',
        '    "editor.hover.enabled": true,',
        '    "editor.inlineSuggest.edits.enabled": false,',
        '    "world-clock.position": "right",',
        '    "typemate.typewriterScrollOffset": -3,',
        '    "example.extra": { "editor.wordWrap": "off" },',
        "    // </TypeMatePerformanceSettings>",
        '    "files.autoSave": "off" // personal preference',
        "}",
        "// trailing comment with }",
      ].join("\r\n"),
      "utf8",
    );

    const dashboard = {
      "typemate.minAutocompletePrefixLength": 1,
      "typemate.hotstringHintStatusBarEnabled": false,
      "typemate.hotstringHintEditorBadgeEnabled": true,
      "typemate.hotstringHintMinPrefixLength": 2,
      "typemate.hotstringHintBadgeMaxMatches": 3,
      "typemate.sageCheckScope": "speakerTurn",
      "typemate.sageBatchSize": 7,
      "typemate.repeatedWordIgnorePairs": [],
      "typemate.sageCorrectionIgnoreWords": [],
      "typemate.capitalizationExceptions": ["iOS"],
      "typemate.doubleSpaceCommaEnabled": false,
      "typemate.speakerLabelHighlightEnabled": true,
      "typemate.staffSpeakerLabelColor": "#AB12EF",
      "typemate.respondentSpeakerLabelColor": "#ABCDEF",
    };
    const sync = (settings) => childProcess.execFileSync(
      "powershell",
      [
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        path.resolve(repoRoot, "resources/vscode/install-profile-extension.ps1"),
        "-ExtensionDir",
        path.resolve(repoRoot, "vscode-extension/typemate-vscode"),
        "-ExtensionId",
        "typemate.typemate-vscode",
        "-Version",
        "0.0.1",
        ...(settings ? ["-OnlyUserSettings", "-UserSettingsJson", JSON.stringify(settings)] : []),
      ],
      {
        windowsHide: true,
        cwd: repoRoot,
        env: { ...process.env, APPDATA: tempAppData },
        stdio: "pipe",
      },
    );

    sync(dashboard);
    const settings = fs.readFileSync(settingsPath, "utf8");
    const parsed = parseJsonc(settings);
    assert.match(settings, /"typemate\.repeatedWordIgnorePairs":\s*\[\]/u);
    assert.doesNotMatch(settings, /"typemate\.repeatedWordIgnorePairs":\s*,/u);
    assert.doesNotMatch(settings, /^\s*,\s*$/mu);
    assert.doesNotMatch(settings, /"world-clock\./u);
    assert.equal(parsed["liveWordCount.enabled"], true);
    assert.equal(parsed["editor.accessibilitySupport"], "on");
    assert.equal(parsed["editor.inlineSuggest.edits.enabled"], undefined);
    assert.equal(parsed["inlineChat.lineNaturalLanguageHint"], undefined);
    assert.deepEqual(parsed["[markdown]"], {
      "editor.wordWrap": "off", "editor.inlineSuggest.edits.enabled": false, "typemate.hotstringHintMinPrefixLength": 7,
    });
    assert.equal(parsed["files.autoSave"], "off");
    assert.equal(parsed["typewriterAutoScroll.enable"], false);
    assert.equal(parsed["typemate.typewriterScrollEnabled"], true);
    assert.equal(parsed["typemate.typewriterScrollOffset"], -3);
    assert.deepEqual(parsed["example.extra"], { "editor.wordWrap": "off" });
    assert.ok(settings.trimEnd().endsWith("// trailing comment with }"));
    assert.equal(parsed["editor.wordWrap"], "on");
    assert.equal(parsed["editor.hover.enabled"], undefined);
    assert.equal(parsed["typemate.inlineAutocompleteEnabled"], false);
    assert.equal(parsed["typemate.sageModelId"], "custom-model");
    for (const [key, value] of Object.entries(dashboard)) assert.deepEqual(parsed[key], value, key);
    fs.utimesSync(settingsPath, 1_600_000_000, 1_600_000_000);
    const modified = fs.statSync(settingsPath).mtimeMs;
    sync(dashboard);
    sync();
    assert.equal(fs.readFileSync(settingsPath, "utf8"), settings);
    assert.equal(fs.statSync(settingsPath).mtimeMs, modified);
    for (const file of untouched) assert.equal(fs.readFileSync(file, "utf8"), personal);
  } finally {
    fs.rmSync(tempAppData, { recursive: true, force: true });
  }
});

test("profile installer preserves VS Code profile theme settings", () => {
  const repoRoot = path.resolve(__dirname, "..");
  const tempAppData = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-vscode-theme-"));
  const profileSettingsPath = path.join(tempAppData, "Code", "User", "profiles", "legacy-profile", "settings.json");
  const storagePath = path.join(tempAppData, "Code", "User", "globalStorage", "storage.json");

  try {
    fs.mkdirSync(path.dirname(profileSettingsPath), { recursive: true });
    fs.mkdirSync(path.dirname(storagePath), { recursive: true });
    fs.writeFileSync(
      storagePath,
      JSON.stringify({ userDataProfiles: [{ location: "legacy-profile", name: "TypeMate" }] }),
      "utf8",
    );
    fs.writeFileSync(
      profileSettingsPath,
      [
        "{",
        '    "liveWordCount.enabled": true,',
        '    "workbench.colorTheme": "Tokyo Night Storm",',
        "    // <TypeMatePerformanceSettings>",
        "    // Managed by TypeMate for the transcription profile: lower latency while typing.",
        '    "editor.wordWrap": "on",',
        "    // </TypeMatePerformanceSettings>",
        "}",
      ].join("\r\n"),
      "utf8",
    );

    childProcess.execFileSync(
      "powershell",
      [
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        path.resolve(repoRoot, "resources/vscode/install-profile-extension.ps1"),
        "-ExtensionDir",
        path.resolve(repoRoot, "vscode-extension/typemate-vscode"),
        "-ExtensionId",
        "typemate.typemate-vscode",
        "-Version",
        "0.0.1",
        "-UserSettingsJson",
        JSON.stringify({ "typemate.repeatedWordIgnorePairs": [] }),
      ],
      {
        windowsHide: true,
        cwd: repoRoot,
        env: { ...process.env, APPDATA: tempAppData },
        stdio: "pipe",
      },
    );

    const parsed = parseJsonc(fs.readFileSync(profileSettingsPath, "utf8"));
    assert.equal(parsed["workbench.colorTheme"], "Tokyo Night Storm");
    assert.equal(parsed["liveWordCount.enabled"], true);
    assert.equal(parsed["editor.wordWrap"], "on");
    assert.deepEqual(parsed["typemate.repeatedWordIgnorePairs"], []);
  } finally {
    fs.rmSync(tempAppData, { recursive: true, force: true });
  }
});

test("centered layout startup is contributed and profile-managed", () => {
  const properties = packageJson.contributes.configuration.properties;
  const profileInstaller = fs.readFileSync(
    path.resolve(__dirname, "../resources/vscode/install-profile-extension.ps1"),
    "utf8",
  );

  assert.equal(properties["typemate.centeredLayoutOnStartup"].default, true);
  assert.equal(properties["typemate.doubleSpaceCommaEnabled"].default, true);
  const { settings } = require("../resources/vscode/transcriber-profile.json");
  assert.equal(settings["typemate.centeredLayoutOnStartup"], true);
  assert.equal(settings["typemate.doubleSpaceCommaEnabled"], true);
  assert.match(profileInstaller, /"editor\.wordWrap"\s*=\s*"on"/u);
  assert.doesNotMatch(profileInstaller, /"editor\.wordWrapColumn"\s*=\s*72/u);
  assert.match(profileInstaller, /Get-TypeMateLegacyPerformanceSettingKeys[\s\S]*"editor\.wordWrapColumn"/u);
  assert.match(profileInstaller, /"workbench\.editor\.centeredLayoutAutoResize"\s*=\s*\$true/u);
  assert.match(profileInstaller, /"workbench\.editor\.centeredLayoutFixedWidth"\s*=\s*\$false/u);
  assert.doesNotMatch(profileInstaller, /"editor\.hover\.enabled"\s*=/u);
  assert.match(profileInstaller, /"editor\.hover\.delay"\s*=\s*120/u);
  assert.match(profileInstaller, /"editor\.lightbulb\.enabled"\s*=\s*"off"/u);
});

test("workbench navigation menu uses default items and activitus-compatible targets", () => {
  const commandIds = new Set(packageJson.contributes.commands.map((entry) => entry.command));
  const typemateStatusBarSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/typemate-status-bar.js"),
    "utf8",
  );

  assert.ok(commandIds.has("typemate.showWorkbenchNavMenu"));
  assert.equal(
    sourceHasStatusBarCommand(typemateStatusBarSource, "typeMateWorkbenchNavStatusBar", "typemate.showWorkbenchNavMenu"),
    true,
  );
  assert.equal(packageJson.contributes.configuration.properties["typemate.workbenchNavMenuEnabled"].default, true);
  assert.deepEqual(
    api.resolveWorkbenchNavMenuItems(config()),
    api.DEFAULT_WORKBENCH_NAV_MENU_ITEMS.map((item) => ({ tooltip: "", ...item })),
  );
  const defaultItems = api.resolveWorkbenchNavMenuItems(config({ workbenchNavMenuItems: [] }));
  assert.equal(defaultItems[0].target, "explorer");
  for (const target of ["search", "command.workbench.actions.view.problems", "command.workbench.action.openGlobalKeybindings"]) {
    assert.ok(defaultItems.some((item) => item.target === target && item.group));
  }
  assert.equal(api.resolveWorkbenchNavCommandId("settings"), "workbench.action.openSettings");
  assert.equal(api.resolveWorkbenchNavCommandId("profiles"), "workbench.profiles.actions.manageProfiles");
  assert.equal(api.resolveWorkbenchNavCommandId("extensions"), "workbench.view.extensions");
  assert.equal(api.resolveWorkbenchNavCommandId("explorer"), "workbench.view.explorer");
  assert.deepEqual(
    api.resolveWorkbenchNavMenuItems(
      config({
        workbenchNavMenuItems: [{ label: "Поиск", target: "command.workbench.action.showCommands", tooltip: "Cmd" }],
      }),
    ),
    [{ label: "Поиск", target: "command.workbench.action.showCommands", tooltip: "Cmd" }],
  );
  assert.deepEqual(
    api.resolveWorkbenchNavMenuItems(
      config({
        workbenchNavMenuItems: [{ name: "explorer", tooltip: "Проводник" }],
      }),
    ),
    [{ label: "Проводник", target: "explorer", tooltip: "Проводник" }],
  );
});

test("VS Code extension installer targets VS Code only and removes Cursor leftovers", () => {
  const setupSource = fs.readFileSync(
    path.resolve(__dirname, "../includes/vscode_extension_setup.ahk"),
    "utf8",
  );

  assert.match(setupSource, /static ExtensionsDirs\(/u);
  assert.match(setupSource, /\\\.vscode\\extensions/u);
  assert.match(setupSource, /static RemoveCursorExtensionInstalls\(/u);
  assert.match(setupSource, /\\\.cursor\\extensions/u);
  assert.match(setupSource, /\\\.\.\\vscode-extension\\typemate-vscode/u);
  assert.match(setupSource, /static ExtensionInstallTargets\(/u);
  assert.match(setupSource, /static FindCursor\(/u);
  assert.match(setupSource, /static LibAssetFiles\(/u);
  assert.match(setupSource, /static RemoveOldExtensionVersions\(\)[\s\S]*?if ProcessExist\("Code\.exe"\)\s*return changed/u);
  assert.doesNotMatch(
    setupSource,
    /for relative in \["\\\.vscode\\extensions", "\\\.cursor\\extensions"\]/u,
  );
});

test("build syncs the installed VS Code extension folder and cleans Cursor", () => {
  const buildSource = fs.readFileSync(path.resolve(__dirname, "../scripts/build.ps1"), "utf8");
  const syncSource = fs.readFileSync(
    path.resolve(__dirname, "../scripts/sync-vscode-extension-install.ps1"),
    "utf8",
  );

  assert.match(buildSource, /sync-vscode-extension-install\.ps1/u);
  assert.match(buildSource, /& \$vscodeExtensionSync -SourceDir \$extensionSourceDir \| Out-Host/u);
  assert.match(syncSource, /\.vscode\\extensions/u);
  assert.match(syncSource, /Remove-TypeMateFromCursorExtensions/u);
  assert.match(syncSource, /Assert-ExpectedExtensionsRoot/u);
  assert.match(syncSource, /Remove-DirectoryInsideRoot/u);
  assert.match(syncSource, /Copy-Item -LiteralPath \$sourceFullPath -Destination \$stagingFullPath -Recurse -Force/u);
  assert.match(syncSource, /Move-Item -LiteralPath \$stagingFullPath -Destination \$targetFullPath/u);
  assert.match(syncSource, /Get-ChildItem -LiteralPath \$rootFullPath -Directory -Filter "\$extensionId-\*"/u);
  assert.doesNotMatch(
    syncSource,
    /\$ExtensionRoots = @\(\s*\(Join-Path \$userProfile "\.vscode\\extensions"\),\s*\(Join-Path \$userProfile "\.cursor\\extensions"\)\s*\)/u,
  );
});

test("package.json exposes transcript highlight color settings", () => {
  assert.equal(packageJson.contributes.configuration.properties["typemate.staffSpeakerLabelColor"].default, "#b8a4ee");
  assert.equal(packageJson.contributes.configuration.properties["typemate.timecodeHighlightColor"].default, "#f8cf6d");
  assert.equal(
    packageJson.contributes.configuration.properties["typemate.duplicateSpeakerParagraphFillColor"].default,
    "#E848C8",
  );
});
