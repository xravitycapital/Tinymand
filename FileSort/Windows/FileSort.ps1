# Title: 文件分类整理
# Sort copies into Reports/Sorted. Keep originals.
# Reads only local inputs. Previous report versions go to Reports/History.
Set-StrictMode -Version 3
$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false,$true)
$inv = [Globalization.CultureInfo]::InvariantCulture
function Require-Valid([bool]$condition,[string]$hint) {
    if (-not $condition) { throw [IO.InvalidDataException]::new($hint) }
}
function Assert-LocalItem([string]$path,[bool]$folder) {
    $attrs = [IO.File]::GetAttributes($path)
    Require-Valid (-not ($attrs -band [IO.FileAttributes]::ReparsePoint) -and
        [bool]($attrs -band [IO.FileAttributes]::Directory) -eq $folder) '请使用普通文件和文件夹。 / Links are not supported.'
}
function Write-Exclusive([string]$path,[string]$value) {
    $stream=[IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {
        $buf=$utf8.GetBytes($value)
        $stream.Write($buf,0,$buf.Length)
        $stream.Flush($true)
    } finally { $stream.Dispose() }
}
function Get-Report {
    $groups = @{
        Documents='txt md pdf rtf doc docx ppt pptx pages key'
        Tables='csv tsv xls xlsx numbers'
        Pictures='jpg jpeg png gif heic webp tif tiff bmp'
        Media='m4a mp3 wav mp4 mov m4v'
        Archives='zip 7z tar gz'
    }
    # Rules are plain data. Do not load expressions, programs or paths from this file.
    $rules=[IO.Path]::Combine($PSScriptRoot,'rules.txt')
    $custom=@{}
    if ([IO.File]::Exists($rules)) {
        Assert-LocalItem $rules $false
        Require-Valid ([IO.FileInfo]::new($rules).Length -le 16384) '规则文件过大。 / rules.txt is too large.'
        $text=$utf8.GetString([IO.File]::ReadAllBytes($rules)).TrimStart([char]0xFEFF)
        Require-Valid (-not $text.Contains([char]0)) '规则需要 UTF-8 文本。 / Use UTF-8 in rules.txt.'
        $lineNo=0
        foreach ($line in ($text -split '\r\n|\n|\r')) {
            $lineNo++
            if (!$line.Trim() -or $line.Trim().StartsWith('#')) { continue }
            $pair=$line -split '=',2
            $hint="rules.txt 第 $lineNo 行无效。 / Invalid rule at line $lineNo."
            Require-Valid ($pair.Count -eq 2) $hint
            $extKey=$pair[0].Trim().ToLowerInvariant()
            $groupName=$pair[1].Trim()
            Require-Valid ((($groups.Values -join ' ') -split ' ') -ccontains $extKey -and !$custom.ContainsKey($extKey) -and
                $groupName -cmatch '^[A-Za-z0-9_\-\u3400-\u9fff\u3040-\u30ff\uac00-\ud7a3][ A-Za-z0-9_\-\u3400-\u9fff\u3040-\u30ff\uac00-\ud7a3]{0,23}$' -and
                $groupName -notmatch '^(con|prn|aux|nul|com[0-9]|lpt[0-9])$') $hint
            $custom[$extKey]=$groupName
        }
    }
    function Get-FileDigest([string]$path) {
        $hash=[Security.Cryptography.SHA256]::Create()
        $stream=[IO.File]::OpenRead($path)
        try { return [Convert]::ToBase64String($hash.ComputeHash($stream)) }
        finally { $stream.Dispose(); $hash.Dispose() }
    }
    $list=@()
    [long]$size=0
    foreach ($path in [IO.Directory]::EnumerateFiles($source)) {
        $leaf=[IO.Path]::GetFileName($path)
        if ($leaf -match '^(\.|~\$)') { continue }
        $type=[IO.Path]::GetExtension($leaf).TrimStart('.').ToLowerInvariant()
        foreach ($key in $groups.Keys) {
            if (($groups[$key] -split ' ') -notcontains $type) { continue }
            Assert-LocalItem $path $false
            $info=[IO.FileInfo]::new($path)
            if ($info.Attributes -band [IO.FileAttributes]::Hidden) { continue }
            $size+=$info.Length
            $category=if ($custom.ContainsKey($type)) { $custom[$type] } else { $key }
            $list+=@(@{Source=$path; Leaf=$leaf; Group=$category})
            Require-Valid ($list.Count -le 100 -and $size -le 50MB) '上限 100 份、合计 50 MiB。 / Maximum 100 files and 50 MiB total.'
            break
        }
    }
    Require-Valid ($list.Count -gt 0) '请在 Input 放入支持的文件。 / No supported files in Input.'
    $root=[IO.Path]::Combine($target,'Sorted')
    [void][IO.Directory]::CreateDirectory($root)
    Assert-LocalItem $root $true
    [string[]]$lines=@()
    foreach ($item in $list) {
        $folder=[IO.Path]::Combine($root,$item.Group)
        [void][IO.Directory]::CreateDirectory($folder)
        Assert-LocalItem $folder $true
        $base=[IO.Path]::GetFileNameWithoutExtension($item.Leaf)
        $ext=[IO.Path]::GetExtension($item.Leaf)
        $digest=Get-FileDigest $item.Source
        $found=$false
        for ($i=1;$i -le 100;$i++) {
            $name=if($i -eq 1){$item.Leaf}else{"$base ($i)$ext"}
            $dest=[IO.Path]::Combine($folder,$name)
            if ([IO.File]::Exists($dest)) {
                Assert-LocalItem $dest $false
                if ([IO.FileInfo]::new($dest).Length -ne [IO.FileInfo]::new($item.Source).Length -or
                    (Get-FileDigest $dest) -cne $digest) { continue }
            } else {
                Assert-LocalItem $item.Source $false
                [IO.File]::Copy($item.Source,$dest,$false)
                Assert-LocalItem $dest $false
                Require-Valid ((Get-FileDigest $dest) -ceq $digest) '文件正在变化。 / File changed while copying.'
            }
            $lines+="Sorted/$($item.Group)/$name"
            $found=$true
            break
        }
        Require-Valid $found '同名文件过多。 / Too many versions of this name.'
    }
    [Array]::Sort($lines,[StringComparer]::Ordinal)
    "文件数 / Files  $($list.Count)"
    ''
    $lines
}
$lock = $null
$tempFile = $null
try {
    $source = [IO.Path]::Combine($PSScriptRoot,'Input')
    $target = [IO.Path]::Combine($PSScriptRoot,'Reports')
    Assert-LocalItem $source $true
    [void][IO.Directory]::CreateDirectory($target)
    Assert-LocalItem $target $true
    if ($env:TINYMAND_RESULT_FILE -or $env:TINYMAND_RESULT_DIR) {
        Require-Valid ($env:TINYMAND_RESULT_FILE -and $env:TINYMAND_RESULT_DIR -and
            [IO.Path]::GetFullPath($env:TINYMAND_RESULT_DIR).TrimEnd('\') -eq $target) '结果目录请选择 Reports。 / Select Reports for output.'
    }
    $lock=[IO.FileStream]::new([IO.Path]::Combine($target,'.tinymand.lock'),[IO.FileMode]::CreateNew,
        [IO.FileAccess]::ReadWrite,[IO.FileShare]::None,512,[IO.FileOptions]::DeleteOnClose)
    $outputPath = [IO.Path]::Combine($target,'index.txt')
    $header = [string][char]0xFEFF + "小令 Tinymand · 文件分类整理 / Sort copies`r`n"
    $old=$null
    if ([IO.File]::Exists($outputPath)) {
        Assert-LocalItem $outputPath $false
        Require-Valid ([IO.FileInfo]::new($outputPath).Length -le 1MB) '请先移走原有结果。 / Move the old report aside.'
        $old=$utf8.GetString([IO.File]::ReadAllBytes($outputPath))
        Require-Valid ($old.StartsWith($header,[StringComparison]::Ordinal)) '原文件无法识别，已保留。 / Unrecognized report left untouched.'
    }
    $rows = @(Get-Report)
    $value = $header + ($rows -join "`r`n") + "`r`n"
    if (-not [string]::Equals($old,$value,[StringComparison]::Ordinal)) {
        $id = [guid]::NewGuid().ToString('N')
        $tempFile = [IO.Path]::Combine($target,".report-$id.tmp")
        Write-Exclusive $tempFile $value
        if ($null -eq $old) { [IO.File]::Move($tempFile,$outputPath) }
        else {
            $history = [IO.Path]::Combine($target,'History')
            [void][IO.Directory]::CreateDirectory($history)
            Assert-LocalItem $history $true
            $stamp=[datetime]::Now.ToString('yyyyMMdd-HHmmss',$inv)
            $copy=[IO.Path]::Combine($history,"index-$stamp-$($id.Substring(0,8)).txt")
            Assert-LocalItem $outputPath $false
            Require-Valid ([string]::Equals($old,$utf8.GetString([IO.File]::ReadAllBytes($outputPath)),[StringComparison]::Ordinal)) '文件被其他程序修改。 / Report changed while writing.'
            [IO.File]::Replace($tempFile,$outputPath,$copy)
        }
        $tempFile=$null
        Write-Output '已保存 / Saved · Reports/index.txt'
    } else { Write-Output '结果未变化。 / No report update.' }
    if ($env:TINYMAND_RESULT_FILE) { Write-Exclusive $env:TINYMAND_RESULT_FILE "index.txt`n" }
} catch [IO.InvalidDataException] {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
} catch {
    [Console]::Error.WriteLine('请检查 Input 中的文件，关闭报表，确认 Reports 可写。 / Check Input, close the report and verify that Reports is writable.')
    exit 1
} finally {
    if ($tempFile -and [IO.File]::Exists($tempFile)) { [IO.File]::Delete($tempFile) }
    if ($null -ne $lock) { $lock.Dispose() }
}
