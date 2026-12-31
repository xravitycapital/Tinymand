#!/bin/sh
# Title: 每周汇总 CSV
# Read local CSVs in Input. Write Reports/weekly.csv and preserve earlier versions in History.
set -eu
unset RUBYOPT RUBYLIB GEM_HOME GEM_PATH
if [ ! -x /usr/bin/ruby ]; then
  echo '请使用离线页 START.html。 / System Ruby unavailable. Open START.html instead.' >&2
  exit 1
fi
exec /usr/bin/ruby --disable-gems -EUTF-8:UTF-8 - "$0" <<'RUBY'
require 'csv'
require 'date'
require 'tempfile'
require 'securerandom'

def check(ok, message)
  raise ArgumentError, message unless ok
end

def regular(path)
  item = File.lstat(path)
  check(item.file? && item.nlink == 1, '请选择普通文件。 / Use regular, unlinked files.')
  item
end

def directory(path, create = false)
  Dir.mkdir(path, 0700) if create && !File.exist?(path)
  check(File.lstat(path).directory?, '请保留原文件夹。 / Use the original folders, not links.')
end

def weekly(source)
  names = Dir.children(source).select { |n| n.downcase.end_with?('.csv') && !n.start_with?('.', '~$') }.sort
  check(names.size.between?(1,50), 'Input 需要 1–50 份 CSV。 / Put 1–50 CSV files in Input.')
  bytes = count = 0
  rows = Hash.new { |h,k| h[k] = [0,0] }
  names.each do |name|
    path = File.join(source, name)
    bytes += regular(path).size
    check(bytes <= 5*1024*1024, '文件合计超过 5 MiB。 / Maximum 5 MiB total.')
    text = File.binread(path).force_encoding('UTF-8')
    check(text.valid_encoding? && !text.include?("\0"), '请另存为 UTF-8 CSV。 / Save as UTF-8 CSV.')
    csv = CSV.new(text.sub(/\A\uFEFF/, ''), skip_blanks: true)
    header = (csv.shift || []).map { |v| v.to_s.strip.downcase }
    check([%w[date item amount],%w[日期 项目 金额]].include?(header), "#{name} · 首行 / Header: date,item,amount")
    n = 0
    csv.each do |line|
      n += 1
      count += 1
      check(count <= 50000, '数据超过 50000 行。 / Maximum 50,000 entries.')
      label = "#{name} · 第 #{n} 笔 / entry #{n}"
      check(line.length == 3, label + ' · 需要三列。 / Expected three columns.')
      day, _, amount = line.map { |v| v.to_s.strip }
      check(day =~ /\A(?:19|20)[0-9]{2}-[0-9]{2}-[0-9]{2}\z/, label + ' · 日期示例 / Date example: 2026-12-21')
      date = Date.iso8601(day) rescue nil
      check(date, label + ' · 无效日期。 / Invalid date.')
      check(amount =~ /\A-?[0-9]{1,9}(?:\.[0-9]{1,2})?\z/, label + ' · 金额示例 / Amount: 12.50')
      whole, fraction = amount.delete_prefix('-').split('.')
      cents = whole.to_i*100 + fraction.to_s.ljust(2, '0').to_i
      week = rows[date - (date.cwday - 1)]
      week[0] += 1
      week[1] += amount.start_with?('-') ? -cents : cents
    end
    check(n > 0, name + ' · 没有数据。 / Empty table.')
  end
  output = +"\uFEFF周一 (Mon),周日 (Sun),笔数 (Count),合计 (Total)\r\n"
  rows.keys.sort.each do |monday|
    entries, total = rows[monday]
    money = format('%s%d.%02d', total.negative? ? '-' : '',total.abs/100,total.abs%100)
    output << [monday, monday+6, entries, money].join(',') << "\r\n"
  end
  [output.b, count, rows.size]
end

begin
  base = File.dirname(File.expand_path(ARGV.fetch(0)))
  source, target = %w[Input Reports].map { |n| File.join(base, n) }
  directory(source)
  directory(target,true)
  receipt = ENV['TINYMAND_RESULT_FILE']
  if receipt || ENV['TINYMAND_RESULT_DIR']
    check(receipt && File.identical?(target, ENV.fetch('TINYMAND_RESULT_DIR','')), '结果目录请选择 Reports。 / Select Reports for output.')
  end
  File.open(target) do |lock|
    check(lock.flock(File::LOCK_EX | File::LOCK_NB), '请等上次完成。 / Another run is active.')
    data, entries, weeks = weekly(source)
    file = File.join(target,'weekly.csv')
    old = nil
    if File.exist?(file) || File.symlink?(file)
      check(regular(file).size <= 5*1024*1024, '请先移走原有的 weekly.csv。 / Move the existing weekly.csv aside.')
      old = File.binread(file)
      check(old.start_with?(data.lines.first), '原文件无法识别，已保留。 / Unknown weekly.csv left untouched.')
    end
    unless data == old
      Tempfile.create(['.weekly-', '.tmp'], target) do |tmp|
        tmp.binmode
        tmp.write(data)
        tmp.flush
        tmp.fsync
        if old
          history = File.join(target,'History')
          directory(history,true)
          archived = File.join(history,"weekly-#{Time.now.strftime('%Y%m%d-%H%M%S')}-#{SecureRandom.hex(4)}.csv")
          File.open(archived, File::WRONLY | File::CREAT | File::EXCL, 0600) { |f| f.binmode.write(old) }
          regular(file)
          check(File.binread(file) == old, '文件正在变化。 / File changed while writing.')
          File.rename(tmp.path, file)
        else
          File.link(tmp.path, file)
        end
      end
    end
    File.open(receipt, File::WRONLY | File::CREAT | File::EXCL, 0600) { |f| f.write("weekly.csv\n") } if receipt
    puts "#{entries} 笔 / entries · #{weeks} 周 / weeks · Reports/weekly.csv"
    puts '汇总未变化。 / Totals unchanged.' if old == data
  end
rescue ArgumentError => e
  warn e.message
  exit 1
rescue CSV::MalformedCSVError
  warn 'CSV 引号或分隔符有误。 / Check quoting and commas in the CSV files.'
  exit 1
rescue StandardError
  warn '请检查 Input 和 Reports 文件夹，关闭已打开的报表后重试。 / Check Input, close the report and verify that Reports is writable.'
  exit 1
end
RUBY
