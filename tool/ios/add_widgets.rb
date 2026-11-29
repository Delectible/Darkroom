# Adds the iPhone widgets (ios/DarkroomWidgets) to the Xcode project that
# `flutter create` makes fresh on every build (build-apk.yml), with the App
# Group both share (Runner.entitlements, DarkroomWidgets.entitlements).
#
#   ruby tool/ios/add_widgets.rb VERSION BUILD
#
# Needs the xcodeproj gem (ships with CocoaPods on the macOS runners; else
# `gem install xcodeproj`). Idempotent: does nothing if the target is there.
require 'xcodeproj'

version, build = ARGV
abort 'usage: add_widgets.rb VERSION BUILD' unless version && build

project_path = File.expand_path('../../ios/Runner.xcodeproj', __dir__)
project = Xcodeproj::Project.open(project_path)
runner = project.targets.find { |t| t.name == 'Runner' } or abort 'no Runner target'
if project.targets.any? { |t| t.name == 'DarkroomWidgets' }
  puts 'DarkroomWidgets already in the project'
  exit 0
end

BUNDLE = 'com.dingo.darkroom.widgets'
widget = project.new_target(:app_extension, 'DarkroomWidgets', :ios, '17.0', nil, :swift)
# (Flutter's projects have a Profile configuration too)
widget.add_build_configuration('Profile', :release) unless widget.build_configurations.any? { |c| c.name == 'Profile' }

group = project.main_group.find_subpath('DarkroomWidgets', true)
group.set_source_tree('<group>')
group.set_path('DarkroomWidgets')
widget.add_file_references([group.new_reference('DarkroomWidgets.swift')])
widget.add_resources([
  group.new_reference('Assets.xcassets'),
  group.new_reference('Fonts/BarlowCondensed-SemiBold.ttf'),
  group.new_reference('Fonts/BarlowSemiCondensed-Medium.ttf'),
])
group.new_reference('Info.plist')
group.new_reference('DarkroomWidgets.entitlements')

team = runner.build_configurations.first.build_settings['DEVELOPMENT_TEAM']
widget.build_configurations.each do |c|
  s = c.build_settings
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['PRODUCT_BUNDLE_IDENTIFIER'] = BUNDLE
  s['INFOPLIST_FILE'] = 'DarkroomWidgets/Info.plist'
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['CODE_SIGN_ENTITLEMENTS'] = 'DarkroomWidgets/DarkroomWidgets.entitlements'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['DEVELOPMENT_TEAM'] = team if team
  s['MARKETING_VERSION'] = version
  s['CURRENT_PROJECT_VERSION'] = build
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '17.0'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['SWIFT_VERSION'] = '5.0'
  s['SKIP_INSTALL'] = 'YES'
  s['ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME'] = ''
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['ENABLE_BITCODE'] = 'NO'
end

# The app: the same keychain group, and the widgets built and embedded with it.
runner.build_configurations.each do |c|
  c.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
end
runner_group = project.main_group.find_subpath('Runner', false)
runner_group&.new_reference('Runner.entitlements')

runner.add_dependency(widget)
embed = runner.new_copy_files_build_phase('Embed Foundation Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
file = embed.add_file_reference(widget.product_reference, true)
file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }

# Flutter's "Thin Binary" script reads the built app; embedding the widgets
# after it makes a build cycle, so they're embedded before any script runs.
phases = runner.build_phases
phases.delete(embed)
first_script = phases.index { |p| p.is_a?(Xcodeproj::Project::Object::PBXShellScriptBuildPhase) && p.name.to_s.include?('Thin') }
phases.insert(first_script || phases.length, embed)

project.save
puts "Added DarkroomWidgets (#{BUNDLE}) #{version} (#{build})"
