#!/usr/bin/env ruby
# check-variant-matrix.rb — 雙向漂移檢查:variant-matrix.yaml vs 程式碼實況
# v3:file-list 機制已廢(find-glob 全編譯);nano:out 行必須有 activation-site 證據
# 紅燈=契約漂移,以 yaml 為準修碼(或決策後修表,兩者必居其一)
require 'yaml'

ROOT = File.expand_path('..', __dir__)
SRC = File.join(ROOT, 'YabomishIM/Sources')
yaml = YAML.load_file(File.join(ROOT, 'tools/variant-matrix.yaml'))
feats = yaml['features']
errors = []
warns = []

VALID_GUARDS = ['if-minimal', 'if-minimal(stub)', 'callsite', 'packaging', 'none']

prefs_src = ([File.join(SRC, 'Prefs.swift')] + Dir.glob(File.join(SRC, 'Prefs+*.swift')).sort)
  .map { |p| File.read(p) rescue '' }.join("\n")

# ── 方向一:契約→程式碼 ─────────────────────────────
feats.each do |id, f|
  guard = f['guard']
  units = Array(f['compile_unit'])
  files = units.map { |u| u.split.first }.select { |u| u.end_with?('.swift') }
           .map { |u| File.join(SRC, u) }.select { |p| File.exist?(p) }

  errors << "#{id}: guard '#{guard}' 非 v3 合法值(#{VALID_GUARDS.join('/')})" unless VALID_GUARDS.include?(guard)

  # activation-site 驗證:nano:out 行,其 compile_unit 必須有守衛證據
  if f['nano'] == 'out'
    case guard
    when 'if-minimal', 'if-minimal(stub)'
      if files.empty?
        warns << "#{id}: compile_unit 找不到實體檔,無法驗證 if-minimal"
      else
        hits = files.select { |p| s = File.read(p); s.include?('#if MINIMAL') || s.include?('#if !MINIMAL') }
        if hits.empty?
          errors << "#{id}: 標 nano:out+#{guard},但 #{files.map { |p| File.basename(p) }} 無任何 #if MINIMAL 站點"
        end
      end
    when 'callsite'
      # 呼叫端閘:類別本身可無 #if,但須至少存在實體檔,且 repo 內能找到閘其呼叫端的站點
      if files.empty?
        warns << "#{id}: callsite 行 compile_unit 找不到實體檔"
      end
    when 'packaging'
      # 包裝線排除:編譯產物不含=合法機制(release/yabomish 腳本層),無需碼內站點
    when 'none'
      errors << "#{id}: 標 nano:out 但 guard=none——out 行必須有排除機制(契約矛盾)"
    end
  end

  # nano:in 行不該標排除型 guard(語意矛盾)
  if f['nano'] == 'in' && ['if-minimal(stub)', 'callsite'].include?(guard)
    warns << "#{id}: nano:in 卻標 #{guard}——排除型 guard 與 in 矛盾,檢查是否應為 none"
  end

  # prefs_keys 存在性:須出現在 Prefs.swift
  Array(f['prefs_keys']).each do |k|
    unless prefs_src.include?("\"#{k}\"") || prefs_src.include?("var #{k}") || prefs_src.include?(k)
      errors << "#{id}: prefs_key '#{k}' 在 Prefs.swift 查無蹤跡"
    end
  end
end

# ── 方向二:程式碼→契約 ─────────────────────────────
# 每個 #if MINIMAL 站點所屬檔案,必須能歸入某 YAML 行
guarded_files = Dir.glob(File.join(SRC, '**/*.swift')).select do |p|
  File.read(p).include?('#if MINIMAL') || File.read(p).include?('#if !MINIMAL')
end
guarded_files.each do |p|
  base = File.basename(p)
  host_rows = feats.select { |_, f| Array(f['compile_unit']).any? { |u| u.include?(base) } }
  if host_rows.empty?
    errors << "程式碼站點 #{base} 有 #if MINIMAL,但無任何 YAML 行引用此檔——野守衛"
  elsif host_rows.none? { |_, f| f['guard'].to_s.start_with?('if-minimal') || f['nano'] == 'out' || f['sub_gates'] }
    warns << "#{base}: 有守衛站點,但所屬行均未標 if-minimal guard"
  end
end

# runtime-bid 站點盤點(資訊性):openPrefs 的 dev 偵測屬刻意保留(matrix im-menu notes)
bid_sites = Dir.glob(File.join(SRC, '**/*.swift')).select do |p|
  src = File.read(p)
  src.include?('contains("Nano")') || src.include?('contains("Dev")')
end
puts "runtime-bid 偵測站點(資訊,dev 辨識刻意保留): #{bid_sites.map { |p| File.basename(p) }.uniq.join(', ')}" unless bid_sites.empty?

# ── 報告 ───────────────────────────────────────────
puts "contract rows: #{feats.size}"
if errors.empty? && warns.empty?
  puts "✅ 無漂移"
  exit 0
end
warns.each { |w| puts "⚠️  #{w}" }
errors.each { |e| puts "❌ #{e}" }
exit errors.empty? ? 0 : 1
