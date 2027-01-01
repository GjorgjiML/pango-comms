// Icarus Pango addition — Apache-2.0
//
// Match Review's words. English only for now; they move into the app's ARB
// files when Pango is translated.

abstract final class PangoStrings {
  static const reviewMatch = 'Review a match';
  static const reviewMatchTooltip =
      'Load a match video: find its rounds and transcribe the comms, all on this PC';
  static const recordMatch = 'Record a match';
  static const recordMatchTooltip =
      'Pick the map and side, record the game, desktop audio and Discord, all on this PC';
  static const recordTitle = 'Record a match';
  static const recordHint =
      'Start VALORANT yourself in borderless windowed mode. Recording captures the VALORANT window only, so other windows on top of the game are not recorded. Exclusive fullscreen hides the captions.';
  static const recordingName = 'Recording name';
  static const recordingNameHint = 'Shown in the library. Leave blank to use the map and time.';
  static const spokenLanguage = 'Spoken language';
  static const spokenLanguageHint =
      'Captions and the review transcript are English. English speech is kept as spoken.';
  static const spokenLanguageOriginalHint =
      'Captions and the review transcript stay in the spoken language.';
  static const translateToEnglish = 'Translate to English';
  static const translateToEnglishHint =
      'On by default. Turn off to keep captions and the review transcript in the spoken language.';
  static const showLiveCaptions = 'Show live captions';
  static const showLiveCaptionsHint =
      'Turn off to hide the caption overlay while recording. The recording strip stays.';
  static const liveCaptionsEngine = 'Live captions engine';
  static const liveEngineAuto = 'Auto (GPU when available)';
  static const liveEngineGpu = 'GPU';
  static const liveEngineCpu = 'CPU (fast)';
  static const reanalyze = 'Re-analyze';
  static const reanalyzeTooltip = 'Re-run transcription and comms analysis with new language or translation settings';
  static const captureSource = 'Video source';
  static const valorantWindowFound = 'VALORANT window';
  static const valorantWindowMissing =
      'VALORANT window not found. Start VALORANT, then this screen will pick up its window. The desktop is not recorded.';
  static const valorantWindowMinimized =
      'VALORANT is minimized. Restore it so the game window is captured.';
  static const desktopAudio = 'Desktop audio';
  static const commsSource = 'Comms';
  static const discordFound = 'Discord';
  static const discordMissing =
      'Discord was not found. Comms will use the playback device, so game sound may mix in.';
  static const startRecording = 'Start recording';
  static const stopRecording = 'Stop';
  static const recordingNow = 'Recording';
  static const pickSide = 'Pick attack or defense';
  static const finnishCaptions =
      'Speech is shown as English on the overlay. The review transcript is translated the same way.';
  static const originalCaptions =
      'Speech is shown in the spoken language on the overlay. The review transcript stays in that language.';
  static const gameAudioSilent = 'Desktop audio is silent';
  static const commsSilent = 'No Discord audio yet';
  static const title = 'Match Review';
  static const back = 'Back to the library';

  static const dropTitle = 'Drop a match video here';
  static const dropHint =
      'Any video file: MP4, MKV, MOV, WebM, AVI, WMV, FLV, TS and more. Nothing leaves this PC: the video, its audio and the transcript stay here.';
  static const chooseVideo = 'Choose video';
  static const chooseOther = 'Choose another video';
  static const checking = 'Reading the video';

  static const map = 'Map';
  static const pickMap = 'Pick the map';
  static const audioTrack = 'Comms track';
  static const audioAuto = 'Auto (the track with the most speech)';
  static const startingSide = 'Your team started on';
  static const notSure = 'Not sure';
  static const attack = 'Attack';
  static const defense = 'Defense';
  static const startingSideHint =
      'Sides are only shown when you say which side your team started on.';
  static const transcription = 'Transcription';
  static const accurate = 'Accurate';
  static const fast = 'Fast';
  static String noGpu(String? why) =>
      '${why ?? 'No graphics card that can run the speech model was found.'} Comms will be transcribed on the processor with a smaller model. It is slower and less accurate.';
  static String untestedResolution(int height) =>
      'Round detection was tuned on 720p and 1080p video. ${height}p is untested, so rounds may be missed.';
  static String playbackCopy(String reason) =>
      'This video may play unevenly: $reason. Pango Comms makes a smooth 720p copy for playback in the background. The analysis reads the original.';
  static const playbackCopyReady =
      'Switched to the smooth playback copy.';
  static String modelDownload(String size) =>
      'The speech model ($size) downloads once from Hugging Face and is checked before use. Nothing is uploaded.';

  static const analyze = 'Analyze';
  static const downloadAndAnalyze = 'Download model and analyze';
  static const cancel = 'Cancel';
  static const retry = 'Try again';
  static const showDetails = 'Show details';
  static const hideDetails = 'Hide details';
  static const noDetails = 'The analysis engine wrote nothing.';

  static const stageIngest = 'Read the video';
  static const stageRounds = 'Find the rounds';
  static const stageAudio = 'Find the comms track';
  static const stageModel = 'Load the speech model';
  static const stageAsr = 'Transcribe the comms';
  static const stageComms = 'Score the comms';
  static const stageExport = 'Save';

  static const rounds = 'Rounds';
  static const comms = 'Comms';
  static const noRounds =
      'No rounds were found. Round detection reads the score at the top of the screen, so it needs the in-game HUD visible.';
  static const noComms = 'No comms in this round.';
  static const commsPending = 'Transcribing…';
  static const commsMissing = 'Comms were not transcribed.';
  static const lowConfidence = 'Low confidence';
  static String roundConfidence(double c) =>
      'Detected from the HUD, ${(c * 100).round()}% confident';
  static String heard(String raw) => 'Heard “$raw”';
  static const unsureLine = 'The speech model was unsure of this line';
  static String round(int number) => 'Round $number';
  static const won = 'Won';
  static const lost = 'Lost';
  static const play = 'Play (Space)';
  static const pause = 'Pause (Space)';

  static const video = 'Video';
  static const commsDashboard = 'Comms';
  static const whatWeSaid = 'What the team said';
  static const focusNote =
      'Counted from the words in the transcript. A position is a callout or a site. An ability is utility by name. Where to play is a plan, such as default or play A.';
  static const callScoreNote =
      'The score is out of 100. Where to play is worth 40, positions 30, an agent on a place 15, and abilities 15. A couple of calls fill a part. Repeating a call does not raise it further.';
  static const positions = 'Positions';
  static const abilities = 'Abilities';
  static const whereToPlay = 'Where to play';
  static const agentAndPlace = 'Agent and place';
  static const focusEmpty =
      'No position, ability, or play call in this transcript.';
  static const focusFilterEmpty = 'Nothing in this filter.';
  static const allCalls = 'All';
  static const betweenRounds = 'Between rounds';
  static const scoreComms = 'Score comms';
  static const commsNotScored = 'Comms have not been scored.';
  static const commsQueued =
      'The comms model is still downloading. Scoring starts when it finishes.';
  static const commsSkipped = 'There is no transcript to score yet.';
  static const average = 'Average';
  static const coach = 'Practise';
  static const speakers = 'Speakers';
  static const issues = 'Issues';
  static const exportMarkdown = 'Markdown';
  static const exportJson = 'JSON';
  static const exportPdf = 'PDF';
  static const saveCommsPdf = 'Save the comms PDF';
  static const weeklyReview = 'Weekly review';
  static const weeklyReviewPdf = 'Weekly PDF';
  static const saveWeeklyPdf = 'Save the weekly review';
  static const exportFailed = 'Could not save that report.';
  static const noModelScore = 'No model score for this round.';
  static const openReport = 'Open PDF';
  static const openReportFile = 'Open';
  static const openReportFolder = 'Open folder';
  static String savedReport(String name) => 'Saved $name.';
  static String betterCall(String call) => 'Better: $call';
  static const anySide = 'Any side';
  static const anyIssue = 'Any issue';
  static const anySpeaker = 'Any speaker';
  static const worstFirst = 'Worst first';
  static const roundOrder = 'Round order';
  static const goodMoment = 'Good moment';
  static String issueType(String type) => switch (type) {
        'late_call' => 'Late call',
        'vague_call' => 'Vague call',
        'wrong_callout' => 'Wrong callout',
        'no_plan' => 'No plan',
        'overlapping_talk' => 'Talking over',
        'toxic_or_tilt' => 'Toxic',
        'silence_in_key_moment' => 'Silence',
        'info_overload' => 'Too much talk',
        'dead_player_chatter' => 'Dead player',
        'unacknowledged_call' => 'Unacked call',
        'conflicting_calls' => 'Conflicting calls',
        'late_mid_round_call' => 'Late mid-round call',
        'clear_info' => 'Clear info',
        'early_call' => 'Early call',
        'good_plan' => 'Good plan',
        'calm_reset' => 'Calm reset',
        'teamwork' => 'Teamwork',
        'mid_round_adaptation' => 'Mid-round call',
        'util_sync' => 'Util sync',
        'clean_trade_call' => 'Clean trade',
        'clarity' => 'Clarity',
        'infoTiming' => 'Timing',
        'callAccuracy' => 'Call accuracy',
        'noise' => 'Noise',
        'leadership' => 'Leadership',
        _ => type,
      };
  static const forgetVoices = 'Forget voices';

  // Downloads
  static const downloads = 'Downloads';
  static const downloadsIntro =
      'Everything runs on this PC. These files download once, are checked against their published checksums, and nothing is uploaded.';
  static const pillDownload = 'Download AI models';
  static String pillDownloadSize(String size) => 'Download $size';
  static const pillSetUp = 'Set up AI features';
  static const pillAttention = 'Downloads need attention';
  static String pillProgress(int pct) => 'AI models $pct%';
  static String pillLeft(String left) => '$left left';
  static String pillSettingUp(String message) => message;
  static String readyToast(String title) => '$title is ready.';
  static const downloadRecommended = 'Download recommended';
  static const download = 'Download';
  static const resume = 'Resume';
  static const pauseDownload = 'Pause';
  static const cancelDownload = 'Cancel';
  static const retryDownload = 'Retry';
  static const recommendedForThisPc = 'Recommended for this PC';
  static const otherDownloads = 'Other models';
  static const installed = 'Installed';
  static const queued = 'Queued';
  static const paused = 'Paused';
  static const waitingForNetwork = "Can't reach the server. Trying again soon.";
  static const notPublished = 'Not published yet';
  static const needsToken = 'Needs a Hugging Face token';
  static const notDownloaded = 'Not downloaded';
  static String sizeOf(String done, String total) => '$done of $total';
  static String bytesLeft(String left) => '$left left';
  static String downloadLeft(String left, String total) => '$left left of $total';
  static String neededToWork(String size) =>
      'These files download once so analysis can run. $size still needed.';
  static const neededToWorkUnknown =
      'These files download once so analysis can run. Nothing is uploaded.';
  static String speedEta(String speed, String eta) => '$speed, $eta left';
  static String filesOf(int done, int total) => '$done of $total files';
  static String gpuLine(String name, int gb) =>
      '$name, $gb GB. Picks suit GPUs with ${gb >= 6 ? '6 GB or more' : '3 to 6 GB'}.';
  static const noGpuLine =
      'No graphics chip was found. Transcription and the comms model run on the processor, which is slower.';
  static String graphicsLine(String name) =>
      '$name. The comms model runs on this chip. Transcription runs on the processor, with the small speech model.';
  static String radeonLine(
          String name, int gb, String speech, String reason) =>
      '${gb > 0 ? '$name, $gb GB' : name}. ${switch (speech) {
        'ready' => 'Speech and the comms model run on this card.',
        'untested' =>
          'The comms model runs on this card. Pango tests speech on it before the first match.',
        'restart' => 'Restart Pango Comms to use the AMD speech engine.',
        'failed' =>
          '$reason Speech runs on the processor. A newer AMD driver may help.',
        'unsupported' =>
          "The comms model runs on this card. AMD's speech engine doesn't support it, so speech runs on the processor.",
        _ =>
          'The comms model runs on this card. Speech does too once the AMD speech engine below is downloaded.',
      }}';
  static const unpacking = 'Unpacking';
  static const setupNeeded =
      'The analysis engine needs uv and its Python packages first. They come from pinned sources and install into the sidecar folder.';
  static const storage = 'Storage';
  static String storageLine(String path, String free, String used) =>
      '$path. $free free. Pango Comms uses $used.';
  static const changeFolder = 'Change folder';
  static const checkFiles = 'Check files';
  static String checkedFiles(int broken) => broken == 0
      ? 'Every file matches its checksum.'
      : '$broken ${broken == 1 ? 'download was' : 'downloads were'} damaged and will download again.';
  static const autoDownload = 'Download automatically';
  static const autoDownloadHint =
      'Resume and finish downloads when Pango Comms starts.';
  static const moveFailed = "The files couldn't be moved.";
  static const pauseBeforeMoving = 'Pause the downloads before moving them.';

  // Settings card
  static const pangoSettings = 'Match Review';
  static const commsModel = 'Comms analysis model';
  static const commsModelHint =
      'Qwen2.5 is the default (Apache-2.0). Llama is downloaded only if you pick it here.';
  static const qwen = 'Qwen2.5';
  static const llama = 'Llama 3.1';
  static const builtWithLlama = 'Built with Llama';
  static const llamaLicence = 'Llama 3.1 Community License';
  static const llamaLicenceUrl =
      'https://www.llama.com/llama3_1/license/';
  static const weakRound = 'Weak round score';
  static String weakRoundHint(int score) =>
      'Rounds scoring under $score are marked red on the comms dashboard. Amber runs 15 points above that.';
  static const openDownloads = 'Open downloads';

  // App updates (Windows installer feed)
  static const checkForUpdates = 'Check for updates';
  static const updateChecking = 'Checking…';
  static const updateUpToDate = 'Pango Comms is up to date.';
  static String updateAvailable(String version) =>
      'Pango Comms $version is ready to install.';
  static String updateDownloading(int pct) => 'Downloading update… $pct%';
  static const updateApplying = 'Installing update…';
  static const updateNow = 'Update now';
  static const updateLater = 'Later';
  static const updateNoNotes = 'A newer build is available.';
  static const updateFailed = 'The update could not finish.';

  static const videos = 'Videos';
  static const videoMissing = 'That video file is no longer where it was.';
  static const removeVideo = 'Remove';
  static const removeVideoTitle = 'Remove from Replays';
  static const removeVideoBody =
      'This deletes the saved analysis and the copy Pango Comms kept. The original video file stays where it is.';
  static const removeVideoFailed = 'Could not remove that video.';
  static const newFolder = 'New folder';
  static const folderName = 'Folder name';
  static const createFolder = 'Create';
  static const renameFolder = 'Rename';
  static const renameFolderTitle = 'Rename folder';
  static const unfiled = 'Not in a folder';
  static const moveVideo = 'Move';
  static const moveVideoTitle = 'Move to a folder';
  static const noFolder = 'No folder';
  static const teamPlayers = 'Players';
  static const teamPlayersHint =
      'One name per line. Saved on this folder only.';
  static const saveProfile = 'Save';
  static const saveFolderFailed = 'Could not save that folder.';
  static const addVideo = 'Add a video';
  static const folderEmpty =
      'No videos in this folder yet. Drag one onto the folder from Replays.';
  static const dragOntoFolder = 'Drag a video onto a folder.';
  static const removeFolder = 'Delete folder';
  static const removeFolderTitle = 'Delete this folder?';
  static const removeFolderBody =
      'The videos stay in Replays. They leave this folder.';
  static const reviewedNote =
      'Weeks are when the video was reviewed, not when the match was played.';
  static const backToVideos = 'Videos';
  static const callScore = 'Call score';
  static String weekOf(String date) => 'Week of $date';
  static String weekVideos(int count) =>
      count == 1 ? '1 video' : '$count videos';
  static String teamOnVideo(String name, List<String> players) =>
      players.isEmpty ? name : '$name · ${players.join(', ')}';
  static const noCommsShort = 'No comms';
  static String vodRounds(int rounds) =>
      rounds == 1 ? '1 round' : '$rounds rounds';
  static String vodLines(int lines) => lines == 1 ? '1 line' : '$lines lines';
}
