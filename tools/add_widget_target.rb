#!/usr/bin/env ruby
# Adiciona ao projeto Xcode a extensão de widget (ios/CaminhoWidget) e os
# entitlements de App Group. Roda no CI (macOS ou Linux) ANTES do build, para
# que o projeto commitado continue simples e o build "sem widget" nunca quebre.
#
# Uso:  gem install xcodeproj && ruby tools/add_widget_target.rb [ios/Runner.xcodeproj]
require 'xcodeproj'

path = ARGV[0] || 'ios/Runner.xcodeproj'
proj = Xcodeproj::Project.open(path)
abort('já tem o alvo CaminhoWidget') if proj.targets.any? { |t| t.name == 'CaminhoWidget' }

runner = proj.targets.find { |t| t.name == 'Runner' } or abort('alvo Runner não encontrado')
base_id = runner.build_configurations.first.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] or abort('sem bundle id')

ext = proj.new_target(:app_extension, 'CaminhoWidget', :ios, '15.0')
group = proj.main_group.new_group('CaminhoWidget', 'CaminhoWidget')
swift = group.new_file('CaminhoWidget.swift')
group.new_file('Info.plist')
group.new_file('CaminhoWidget.entitlements')
ext.add_file_references([swift])

ext.build_configurations.each do |c|
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = "#{base_id}.widget"
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = 'CaminhoWidget/Info.plist'
  s['CODE_SIGN_ENTITLEMENTS'] = 'CaminhoWidget/CaminhoWidget.entitlements'
  s['SWIFT_VERSION'] = '5.0'
  s['TARGETED_DEVICE_FAMILY'] = '1'
  s['SKIP_INSTALL'] = 'YES'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
  s['LD_RUNPATH_SEARCH_PATHS'] = '$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks'
  s['FLUTTER_BUILD_NAME'] = '1.0.0'
  s['FLUTTER_BUILD_NUMBER'] = '1'
  s['ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME'] = 'AccentColor'
  s['CODE_SIGN_STYLE'] = 'Automatic'
end

# App Group também no app principal.
runner_group = proj.main_group.find_subpath('Runner', false) || proj.main_group
runner_group.new_file('Runner.entitlements') unless runner_group.files.any? { |f| f.path == 'Runner.entitlements' }
runner.build_configurations.each { |c| c.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements' }

# Embute a extensão no app.
runner.add_dependency(ext)
embed = proj.new(Xcodeproj::Project::Object::PBXCopyFilesBuildPhase)
embed.name = 'Embed Foundation Extensions'
embed.symbol_dst_subfolder_spec = :plug_ins
bf = embed.add_file_reference(ext.product_reference, true)
bf.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
runner.build_phases << embed

# Evita o ciclo de dependência conhecido do Flutter: a fase de embed precisa vir
# antes de "Thin Binary".
thin = runner.build_phases.find { |p| p.respond_to?(:name) && p.name.to_s =~ /Thin Binary/ }
if thin
  runner.build_phases.delete(embed)
  runner.build_phases.insert(runner.build_phases.index(thin), embed)
end

proj.save
puts "Widget adicionado: #{base_id}.widget"
