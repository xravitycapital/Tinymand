#!/bin/sh
# Title: 文件分类整理
# Sort copies into Reports/Sorted. Keep originals.
# Only local Input and Reports folders. Existing reports are backed up on change.
set -eu
unset RUBYOPT RUBYLIB GEM_HOME GEM_PATH
if [ ! -x /usr/bin/ruby ]; then
  echo '请用 START.html 离线试用。 / System Ruby unavailable. Open START.html instead.' >&2
  exit 1
fi
exec /usr/bin/ruby --disable-gems -EUTF-8:UTF-8 - "$0" <<'RUBY'
require 'tempfile'
require 'securerandom'
def check(ok, text)
  raise ArgumentError, text unless ok
end
def directory(path, create=false)
  Dir.mkdir(path,0700) if create && !File.exist?(path)
  check(File.lstat(path).directory?, '请选择正常文件夹。 / Folder links are not supported.')
end
def regular(path)
  item = File.lstat(path)
  check(item.file? && item.nlink == 1, '请使用普通文件。 / Use regular, unlinked files.')
  item
end
def report(source,target)
  require 'fileutils'
  groups = {
    'Documents'=>%w[txt md pdf rtf doc docx ppt pptx pages key],
    'Tables'=>%w[csv tsv xls xlsx numbers],
    'Pictures'=>%w[jpg jpeg png gif heic webp tif tiff bmp],
    'Media'=>%w[m4a mp3 wav mp4 mov m4v],
    'Archives'=>%w[zip 7z tar gz]
  }
  # Treat rules as data. Only mapped extensions and a single safe folder name are valid.
  custom = {}
  path = File.join(File.dirname(source),'rules.txt')
  if File.exist?(path) || File.symlink?(path)
    check(regular(path).size <= 16384, '规则文件过大。 / rules.txt is too large.')
    raw = File.binread(path).force_encoding('UTF-8')
    check(raw.valid_encoding? && !raw.include?("\0"), '规则需要 UTF-8 文本。 / Use UTF-8 in rules.txt.')
    raw.sub(/\A\uFEFF/,'').split(/\r\n|\n|\r/).each_with_index do |line,i|
      line = line.strip
      next if line.empty? || line.start_with?('#')
      ext,folder = line.split('=',2).map(&:strip)
      ext = ext.downcase
      check(groups.values.flatten.include?(ext) && !custom.key?(ext) && folder &&
            folder.match?(/\A[A-Za-z0-9_\-\u3400-\u9fff\u3040-\u30ff\uac00-\ud7a3][ A-Za-z0-9_\-\u3400-\u9fff\u3040-\u30ff\uac00-\ud7a3]{0,23}\z/) &&
            !folder.match?(/\A(?:con|prn|aux|nul|com[0-9]|lpt[0-9])\z/i),
            "rules.txt 第 #{i+1} 行无效。 / Invalid rule at line #{i+1}.")
      custom[ext] = folder
    end
  end
  files = []
  bytes = 0
  Dir.children(source).sort.each do |name|
    next if name.start_with?('.', '~$')
    type = File.extname(name).delete_prefix('.').downcase
    label = groups.find { |_,ext| ext.include?(type) }
    next unless label
    src = File.join(source,name)
    next if File.lstat(src).directory?
    check(!name.match?(/[[:cntrl:]]|[\\:*?"<>|]/), '文件名不适用。 / Please use simple file names.')
    check(!name.match?(/\A(con|prn|aux|nul|com[0-9]|lpt[0-9])\./i), '文件名不适用。 / Please use simple file names.')
    bytes += regular(src).size
    files << [custom.fetch(type,label[0]), name, src]
    check(bytes <= 50*1024*1024 && files.length <= 100,'上限 100 份、合计 50 MiB。 / Maximum 100 files and 50 MiB total.')
  end
  check(!files.empty?, '请在 Input 放入支持的文件。 / No supported files in Input.')
  root = File.join(target,'Sorted')
  directory(root,true)
  rows = files.map do |group,name,src|
    folder = File.join(root,group)
    directory(folder,true)
    ext = File.extname(name)
    chosen = nil
    1.upto(100) do |i|
      leaf = i == 1 ? name : "#{name.delete_suffix(ext)} (#{i})#{ext}"
      dst = File.join(folder,leaf)
      if File.exist?(dst) || File.symlink?(dst)
        regular(dst)
        next unless FileUtils.compare_file(src,dst)
      else
        regular(src)
        check(system('/bin/cp','-pn',src,dst), '无法复制。 / Copy failed.')
        regular(dst)
        check(FileUtils.compare_file(src,dst),'文件正在变化。 / File changed while copying.')
      end
      chosen = "Sorted/#{group}/#{leaf}"
      break
    end
    check(chosen, '同名文件过多。 / Too many versions of this name.')
    chosen
  end
  ["文件数 / Files  #{files.size}",''] + rows.sort
end

begin
  base = File.dirname(File.expand_path(ARGV.fetch(0)))
  source = File.join(base,'Input')
  target = File.join(base,'Reports')
  directory(source)
  directory(target,true)
  receipt = ENV['TINYMAND_RESULT_FILE']
  if receipt || ENV['TINYMAND_RESULT_DIR']
    check(receipt && File.identical?(target,ENV.fetch('TINYMAND_RESULT_DIR','')), '结果目录请选择 Reports。 / Select Reports for output.')
  end
  File.open(target) do |lock|
    check(lock.flock(File::LOCK_EX | File::LOCK_NB), '请等上次完成。 / Another run is active.')
    file = File.join(target,'index.txt')
    header = "\uFEFF小令 Tinymand · 文件分类整理 / Sort copies\r\n".b
    old = nil
    if File.exist?(file) || File.symlink?(file)
      check(regular(file).size <= 1024*1024, '请先移走原有结果。 / Move the old report aside.')
      old = File.binread(file)
      check(old.start_with?(header), '原文件无法识别，已保留。 / Unrecognized report left untouched.')
    end
    lines = report(source,target)
    data = header + (lines.join("\r\n")+"\r\n").b
    unless old == data
      Tempfile.create(['.tinymand-', '.tmp'], target) do |tmp|
        tmp.binmode
        tmp.write(data)
        tmp.flush
        tmp.fsync
        if old
          history = File.join(target,'History')
          directory(history,true)
          copy = File.join(history,"index-#{Time.now.strftime('%Y%m%d-%H%M%S')}-#{SecureRandom.hex(4)}.txt")
          File.open(copy,File::WRONLY | File::CREAT | File::EXCL,0600) { |f| f.binmode.write(old) }
          regular(file)
          check(File.binread(file) == old, '文件被其他程序修改。 / Report changed while writing.')
          File.rename(tmp.path,file)
        else
          File.link(tmp.path,file)
        end
      end
    end
    File.open(receipt,File::WRONLY | File::CREAT | File::EXCL,0600) { |f| f.write("index.txt\n") } if receipt
    puts(old == data ? '结果未变化。 / No report update.' : '已保存 / Saved · Reports/index.txt')
  end
rescue ArgumentError => e
  warn e.message
  exit 1
rescue StandardError
  warn '请检查 Input 中的文件，关闭报表，确认 Reports 可写。 / Check Input, close the report and verify that Reports is writable.'
  exit 1
end
RUBY
