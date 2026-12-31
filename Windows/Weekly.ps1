# Title: 每周汇总 CSV
# Read local CSVs in Input. Write Reports/weekly.csv and preserve earlier versions in History.
Set-StrictMode -Version 3
$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$calendar = [Globalization.CultureInfo]::InvariantCulture
$header = [string][char]0xFEFF + "周一 (Mon),周日 (Sun),笔数 (Count),合计 (Total)`r`n"

function Require-Weekly([bool]$condition, [string]$hint) {
    if (-not $condition) { throw [IO.InvalidDataException]::new($hint) }
}
function Assert-WeeklyPath([string]$path, [bool]$folder) {
    $attr = [IO.File]::GetAttributes($path)
    Require-Weekly (-not ($attr -band [IO.FileAttributes]::ReparsePoint) -and
        [bool]($attr -band [IO.FileAttributes]::Directory) -eq $folder) '请使用原始文件和文件夹。 / Links are not supported.'
}
function Write-WeeklyNew([string]$path, [string]$value) {
    $stream = [IO.File]::Open($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try {
        $data = $utf8.GetBytes($value)
        $stream.Write($data,0,$data.Length)
        $stream.Flush($true)
    } finally { $stream.Dispose() }
}
$lock = $null
$tempFile = $null
try {
    Add-Type -AssemblyName Microsoft.VisualBasic
    $source = [IO.Path]::Combine($PSScriptRoot, 'Input')
    $target = [IO.Path]::Combine($PSScriptRoot, 'Reports')
    Assert-WeeklyPath $source $true
    [void][IO.Directory]::CreateDirectory($target)
    Assert-WeeklyPath $target $true
    if ($env:TINYMAND_RESULT_FILE -or $env:TINYMAND_RESULT_DIR) {
        Require-Weekly ($env:TINYMAND_RESULT_FILE -and $env:TINYMAND_RESULT_DIR -and
            [IO.Path]::GetFullPath($env:TINYMAND_RESULT_DIR).TrimEnd('\') -eq $target) '结果目录请选择 Reports。 / Select Reports for output.'
    }
    $lock = [IO.FileStream]::new([IO.Path]::Combine($target,'.weekly.lock'), [IO.FileMode]::CreateNew,
        [IO.FileAccess]::ReadWrite, [IO.FileShare]::None, 512, [IO.FileOptions]::DeleteOnClose)
    $files = @([IO.Directory]::EnumerateFiles($source) | Where-Object {
        $leaf = [IO.Path]::GetFileName($_)
        $leaf -notmatch '^(\.|~\$)' -and [IO.Path]::GetExtension($leaf) -eq '.csv'
    } | Select-Object -First 51)
    Require-Weekly ($files.Count -ge 1 -and $files.Count -le 50) 'Input 需要 1–50 份 CSV。 / Put 1–50 CSV files in Input.'
    $weeks = @{}
    $count = 0
    [int64]$bytes = 0
    foreach ($file in $files) {
        Assert-WeeklyPath $file $false
        $bytes += [IO.FileInfo]::new($file).Length
        Require-Weekly ($bytes -le 5MB) '文件合计超过 5 MiB。 / Maximum 5 MiB total.'
        $leaf = [IO.Path]::GetFileName($file)
        $text = $utf8.GetString([IO.File]::ReadAllBytes($file)).TrimStart([char]0xFEFF)
        Require-Weekly (-not $text.Contains([char]0)) '请另存为 UTF-8 CSV。 / Save as UTF-8 CSV.'
        $csv = [Microsoft.VisualBasic.FileIO.TextFieldParser]::new([IO.StringReader]::new($text))
        try {
            $csv.SetDelimiters(',')
            $csv.HasFieldsEnclosedInQuotes = $true
            $csv.TrimWhiteSpace = $true
            $fields = $csv.ReadFields()
            Require-Weekly ($null -ne $fields -and $fields.Length -eq 3 -and
                ($fields -join ',') -in @('date,item,amount','日期,项目,金额')) "$leaf · 首行 / Header: date,item,amount"
            $n = 0
            while (-not $csv.EndOfData) {
                $row = $csv.ReadFields()
                if ($null -eq $row) { continue }
                $count++; $n++
                Require-Weekly ($count -le 50000) '数据超过 50000 行。 / Maximum 50,000 entries.'
                $label = "$leaf · 第 $n 笔 / entry $n"
                Require-Weekly ($row.Length -eq 3) "$label · 需要三列。 / Expected three columns."
                $day = $row[0].Trim()
                $amount = $row[2].Trim()
                $date = [datetime]::MinValue
                Require-Weekly ($day -cmatch '^(19|20)[0-9]{2}-[0-9]{2}-[0-9]{2}$' -and
                    [datetime]::TryParseExact($day, 'yyyy-MM-dd', $calendar, [Globalization.DateTimeStyles]::None, [ref]$date)) "$label · 日期 / Date: YYYY-MM-DD"
                Require-Weekly ($amount -cmatch '^-?[0-9]{1,9}(\.[0-9]{1,2})?$') "$label · 金额示例 / Amount: 12.50"
                $cents = [int64]([decimal]::Parse($amount,$calendar) * 100)
                $monday = $date.AddDays(-(([int]$date.DayOfWeek + 6) % 7))
                $key = $monday.ToString('yyyy-MM-dd',$calendar)
                if (-not $weeks.ContainsKey($key)) {
                    $weeks[$key] = @{ End=$monday.AddDays(6).ToString('yyyy-MM-dd',$calendar); N=0; Cents=[int64]0 }
                }
                $weeks[$key].N++
                $weeks[$key].Cents += $cents
            }
            Require-Weekly ($n -gt 0) "$leaf · 没有数据。 / Empty table."
        } finally { $csv.Dispose() }
    }
    $summary = [Text.StringBuilder]::new($header)
    foreach ($start in ($weeks.Keys | Sort-Object)) {
        $week = $weeks[$start]
        $total = ([decimal]$week.Cents / 100).ToString('F2',$calendar)
        [void]$summary.Append("$start,$($week.End),$($week.N),$total`r`n")
    }
    $data = $summary.ToString()
    $out = [IO.Path]::Combine($target,'weekly.csv')
    $old = $null
    if ([IO.File]::Exists($out)) {
        Assert-WeeklyPath $out $false
        Require-Weekly ([IO.FileInfo]::new($out).Length -le 5MB) '请先移走原有的 weekly.csv。 / Move the existing weekly.csv aside.'
        $old = $utf8.GetString([IO.File]::ReadAllBytes($out))
        Require-Weekly ($old.StartsWith($header,[StringComparison]::Ordinal)) '原文件无法识别，已保留。 / Unknown weekly.csv left untouched.'
    }
    if (-not [string]::Equals($old,$data,[StringComparison]::Ordinal)) {
        $id = [guid]::NewGuid().ToString('N')
        $tempFile = [IO.Path]::Combine($target,".weekly-$id.tmp")
        Write-WeeklyNew $tempFile $data
        if ($null -eq $old) {
            [IO.File]::Move($tempFile,$out)
        } else {
            $history = [IO.Path]::Combine($target,'History')
            [void][IO.Directory]::CreateDirectory($history)
            Assert-WeeklyPath $history $true
            $stamp = [datetime]::Now.ToString('yyyyMMdd-HHmmss',$calendar)
            $copy = [IO.Path]::Combine($history, "weekly-$stamp-$($id.Substring(0,8)).csv")
            Assert-WeeklyPath $out $false
            Require-Weekly ([string]::Equals($old,$utf8.GetString([IO.File]::ReadAllBytes($out)),[StringComparison]::Ordinal)) '文件正在变化。 / File changed while writing.'
            [IO.File]::Replace($tempFile,$out,$copy)
        }
        $tempFile = $null
    } else { Write-Output '汇总未变化。 / Totals unchanged.' }
    if ($env:TINYMAND_RESULT_FILE) { Write-WeeklyNew $env:TINYMAND_RESULT_FILE "weekly.csv`n" }
    Write-Output "$count 笔 / entries · $($weeks.Count) 周 / weeks · Reports/weekly.csv"
} catch [IO.InvalidDataException] {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
} catch {
    [Console]::Error.WriteLine('请检查 CSV 格式，关闭报表，检查 Reports 写入权限后重试。 / Check CSV format, close the report and verify that Reports is writable.')
    exit 1
} finally {
    if ($tempFile -and [IO.File]::Exists($tempFile)) { [IO.File]::Delete($tempFile) }
    if ($null -ne $lock) { $lock.Dispose() }
}
