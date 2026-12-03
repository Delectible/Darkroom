# Lab only: a tiny app + widget extension + UI test, to see control symbols on a simulator.
require 'xcodeproj'
dir = File.expand_path('proj', __dir__)
project = Xcodeproj::Project.new(File.join(dir, 'Lab.xcodeproj'))
app = project.new_target(:application, 'Lab', :ios, '18.0', nil, :swift)
ext = project.new_target(:app_extension, 'LabWidgets', :ios, '18.0', nil, :swift)
ui = project.new_target(:ui_test_bundle, 'LabUITests', :ios, '18.0', nil, :swift)
g = project.main_group
cat = g.new_reference('Assets.xcassets')
app.add_file_references([g.new_reference('App.swift'), g.new_reference('Shared.swift')])
ext.add_file_references([g.new_reference('Widgets.swift'), g.files.find { |f| f.path == 'Shared.swift' }])
ui.add_file_references([g.new_reference('UITests.swift')])
app.add_resources([cat]); ext.add_resources([cat])
g.new_reference('Ext-Info.plist')
{ app => 'com.dingo.lab', ext => 'com.dingo.lab.widgets', ui => 'com.dingo.lab.uitests' }.each do |t, id|
  t.build_configurations.each do |c|
    s = c.build_settings
    s['PRODUCT_BUNDLE_IDENTIFIER'] = id
    s['PRODUCT_NAME'] = '$(TARGET_NAME)'
    s['GENERATE_INFOPLIST_FILE'] = 'YES'
    s['SWIFT_VERSION'] = '5.0'
    s['IPHONEOS_DEPLOYMENT_TARGET'] = '18.0'
    s['MARKETING_VERSION'] = '1.0'
    s['CURRENT_PROJECT_VERSION'] = '1'
    s['TARGETED_DEVICE_FAMILY'] = '1'
    s['CODE_SIGN_STYLE'] = 'Automatic'
    s['ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME'] = ''
    s['ASSETCATALOG_COMPILER_APPICON_NAME'] = ''
  end
end
app.build_configurations.each { |c| c.build_settings['INFOPLIST_KEY_UILaunchScreen_Generation'] = 'YES'; c.build_settings['INFOPLIST_KEY_CFBundleDisplayName'] = 'Lab' }
ext.build_configurations.each do |c|
  c.build_settings['INFOPLIST_FILE'] = 'Ext-Info.plist'
  c.build_settings['SKIP_INSTALL'] = 'YES'
  c.build_settings['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
end
ui.build_configurations.each { |c| c.build_settings['TEST_TARGET_NAME'] = 'Lab' }
ui.add_dependency(app)
app.add_dependency(ext)
embed = app.new_copy_files_build_phase('Embed Foundation Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
embed.add_file_reference(ext.product_reference, true).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(app)
scheme.add_test_target(ui)
scheme.set_launch_target(app)
scheme.save_as(project.path, 'Lab', true)
puts 'ok'
