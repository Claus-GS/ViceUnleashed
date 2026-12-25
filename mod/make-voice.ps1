# ViceUnleashed: puts a voice that is installed in Windows in place of the co-driver's recorded voice.
#
# The mod comes with a recorded voice, so there is no need to run this. It leaves the recorded voice alone unless it is
# told to write over it, with -Replace. Installing the mod again brings the recorded voice back.
#
# Run it once, in the mod's folder (mods\scripts\viceunleashed): open PowerShell in this folder and type:
#   powershell -ExecutionPolicy Bypass -File make-voice.ps1 -Replace
# It writes one small sound file for every word of the pace notes (v-left-4.wav, v-crest.wav, ...) and voice.lua,
# which tells the mod they are there. Delete voice.lua to have the notes shown and not spoken.
#
#   -Replace         writes over the recorded voice
#   -List            shows the voices Windows has, and stops
#   -Voice "name"    uses that voice (one of -List's names) and not Windows' own choice
#   -Rate 3          how fast it speaks, -10 to 10 (3 is brisk, as a co-driver is)
#
# A voice of your own works as well: record each word to a file with the same name (WAV, MP3 or FLAC), and list the
# names in voice.lua as this script does.
param(
  [string]$Voice = "",
  [int]$Rate = 3,
  [switch]$List,
  [switch]$Replace
)
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path

# The silence at both ends of a 16-bit mono WAV file is cut down to $keepMs, so the words follow each other closely.
function Trim-Wav([string]$path, [int]$keepMs) {
  $bytes = [System.IO.File]::ReadAllBytes($path)
  $pos = 12
  $dataAt = -1
  $dataLen = 0
  $rate = 22050
  while ($pos + 8 -le $bytes.Length) {
    $id = [System.Text.Encoding]::ASCII.GetString($bytes, $pos, 4)
    $len = [System.BitConverter]::ToInt32($bytes, $pos + 4)
    if ($id -eq "fmt ") { $rate = [System.BitConverter]::ToInt32($bytes, $pos + 12) }
    if ($id -eq "data") {
      $dataAt = $pos + 8
      $dataLen = [Math]::Min($len, $bytes.Length - $dataAt)
      break
    }
    $pos += 8 + $len + ($len % 2)
  }
  if ($dataAt -lt 0) { return }
  $samples = [int][Math]::Floor($dataLen / 2)
  $quiet = 400
  $first = 0
  $last = $samples - 1
  while ($first -lt $samples -and [Math]::Abs([int][System.BitConverter]::ToInt16($bytes, $dataAt + 2 * $first)) -lt $quiet) { $first++ }
  if ($first -ge $samples) { return }
  while ($last -gt $first -and [Math]::Abs([int][System.BitConverter]::ToInt16($bytes, $dataAt + 2 * $last)) -lt $quiet) { $last-- }
  $keep = [int]($rate * $keepMs / 1000)
  $first = [Math]::Max(0, $first - $keep)
  $last = [Math]::Min($samples - 1, $last + $keep)
  $count = ($last - $first + 1) * 2
  $ms = New-Object System.IO.MemoryStream
  $w = New-Object System.IO.BinaryWriter($ms)
  $ascii = [System.Text.Encoding]::ASCII
  $w.Write($ascii.GetBytes("RIFF"))
  $w.Write([int](36 + $count))
  $w.Write($ascii.GetBytes("WAVE"))
  $w.Write($ascii.GetBytes("fmt "))
  $w.Write([int]16)
  $w.Write([int16]1)
  $w.Write([int16]1)
  $w.Write([int]$rate)
  $w.Write([int]($rate * 2))
  $w.Write([int16]2)
  $w.Write([int16]16)
  $w.Write($ascii.GetBytes("data"))
  $w.Write([int]$count)
  $w.Write($bytes, $dataAt + 2 * $first, $count)
  $w.Flush()
  [System.IO.File]::WriteAllBytes($path, $ms.ToArray())
}

# The name of each clip and the words it says.
$clips = @(
  @("left-hairpin", "left hairpin"),
  @("hairpin-left", "hairpin left"),
  @("left-square", "left square"),
  @("square-left", "square left"),
  @("left-1", "left one"),
  @("1-left", "one left"),
  @("left-2", "left two"),
  @("2-left", "two left"),
  @("left-3", "left three"),
  @("3-left", "three left"),
  @("left-4", "left four"),
  @("4-left", "four left"),
  @("left-5", "left five"),
  @("5-left", "five left"),
  @("left-6", "left six"),
  @("6-left", "six left"),
  @("left-flat", "left flat"),
  @("flat-left", "flat left"),
  @("right-hairpin", "right hairpin"),
  @("hairpin-right", "hairpin right"),
  @("right-square", "right square"),
  @("square-right", "square right"),
  @("right-1", "right one"),
  @("1-right", "one right"),
  @("right-2", "right two"),
  @("2-right", "two right"),
  @("right-3", "right three"),
  @("3-right", "three right"),
  @("right-4", "right four"),
  @("4-right", "four right"),
  @("right-5", "right five"),
  @("5-right", "five right"),
  @("right-6", "right six"),
  @("6-right", "six right"),
  @("right-flat", "right flat"),
  @("flat-right", "flat right"),
  @("left", "left"),
  @("right", "right"),
  @("hairpin", "hairpin"),
  @("square", "square"),
  @("1", "one"),
  @("2", "two"),
  @("3", "three"),
  @("4", "four"),
  @("5", "five"),
  @("6", "six"),
  @("flat", "flat"),
  @("plus", "plus"),
  @("minus", "minus"),
  @("into", "into"),
  @("and", "and"),
  @("30", "thirty"),
  @("40", "forty"),
  @("50", "fifty"),
  @("60", "sixty"),
  @("70", "seventy"),
  @("80", "eighty"),
  @("100", "one hundred"),
  @("120", "one twenty"),
  @("150", "one fifty"),
  @("200", "two hundred"),
  @("250", "two fifty"),
  @("300", "three hundred"),
  @("350", "three fifty"),
  @("400", "four hundred"),
  @("450", "four fifty"),
  @("500", "five hundred"),
  @("600", "six hundred"),
  @("700", "seven hundred"),
  @("800", "eight hundred"),
  @("900", "nine hundred"),
  @("1000", "one thousand"),
  @("badcamber", "bad camber"),
  @("bigjump", "big jump"),
  @("brake", "brake"),
  @("bridge", "bridge"),
  @("bump", "bump"),
  @("bumps", "bumps"),
  @("bumpy", "bumpy"),
  @("caution", "caution"),
  @("crest", "crest"),
  @("cut", "cut"),
  @("dip", "dip"),
  @("ditch", "ditch"),
  @("dontcut", "don't cut"),
  @("doublecaution", "double caution"),
  @("early", "early"),
  @("fence", "fence"),
  @("finish", "finish"),
  @("gate", "gate"),
  @("jump", "jump"),
  @("junction", "junction"),
  @("keepin", "keep in"),
  @("keepleft", "keep left"),
  @("keepmiddle", "keep middle"),
  @("keepout", "keep out"),
  @("keepright", "keep right"),
  @("late", "late"),
  @("logs", "logs"),
  @("long", "long"),
  @("mud", "mud"),
  @("narrows", "narrows"),
  @("opens", "opens"),
  @("overcrest", "over crest"),
  @("rocks", "rocks"),
  @("short", "short"),
  @("slippy", "slippy"),
  @("smalljump", "small jump"),
  @("straight", "straight"),
  @("tightens", "tightens"),
  @("tree", "tree"),
  @("triplecaution", "triple caution"),
  @("verylong", "very long"),
  @("water", "water"),
  @("wide", "wide")
)

if ($env:VICERALLY_VOICE_TEST -eq "1") { return }  # (the functions and the list only: for the mod's own tests)

Add-Type -AssemblyName System.Speech
$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
if ($List) {
  $synth.GetInstalledVoices() | ForEach-Object { $_.VoiceInfo.Name }
  $synth.Dispose()
  return
}
$listed = Join-Path $here "voice.lua"
if (-not $Replace -and (Test-Path -LiteralPath $listed) -and
    [System.IO.File]::ReadAllText($listed).Contains("from a recording")) {
  $synth.Dispose()
  Write-Host "ViceUnleashed: the recorded co-driver's voice is in place, and nothing was changed."
  Write-Host "To write the Windows voice over it: make-voice.ps1 -Replace"
  Read-Host "Press Enter to close" | Out-Null
  return
}
if ($Voice -ne "") { $synth.SelectVoice($Voice) }
$synth.Rate = [Math]::Max(-10, [Math]::Min(10, $Rate))
$used = $synth.Voice.Name
$format = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(22050,
  [System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen, [System.Speech.AudioFormat.AudioChannel]::Mono)
$names = @()
foreach ($c in $clips) {
  $path = Join-Path $here ("v-" + $c[0] + ".wav")
  $synth.SetOutputToWaveFile($path, $format)
  $synth.Speak($c[1])
  $synth.SetOutputToNull()
  Trim-Wav $path 20
  $names += '"' + $c[0] + '"'
}
$synth.Dispose()

$lua = "-- The co-driver's voice: made by make-voice.ps1 with the voice " + $used + ".`r`n" +
  "-- Each name is a file v-<name>.wav in this folder. Delete this file to have the notes shown and not spoken.`r`n" +
  "return { ext = `"wav`", clips = { " + ($names -join ", ") + " } }`r`n"
[System.IO.File]::WriteAllText((Join-Path $here "voice.lua"), $lua, (New-Object System.Text.ASCIIEncoding))
Write-Host ("ViceUnleashed: " + $clips.Count + " clips made with the voice " + $used + ". The mod loads them by itself.")
