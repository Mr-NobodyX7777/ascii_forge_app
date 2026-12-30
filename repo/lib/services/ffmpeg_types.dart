class FfmpegResult {
  final bool ok;
  final bool cancelled;
  final String log; // tail of ffmpeg's log, only filled when it failed
  const FfmpegResult(this.ok, this.cancelled, this.log);
}
