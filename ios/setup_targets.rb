# Yayın uzantısını, canlı etkinliği ve ortak kaynakları Xcode projesine ekler. Bir kez çalıştırılır; hedefler varsa dokunmaz.
require 'xcodeproj'
pr = Xcodeproj::Project.open('Runner.xcodeproj')
exit if pr.targets.any? { |t| t.name == 'Broadcast' }
runner = pr.targets.find { |t| t.name == 'Runner' }
TEAM = '54AZVKBQQ5'; IOS = '17.0'
def group(pr, path) = pr.main_group.find_subpath(path, true).tap { |g| g.set_source_tree('<group>'); g.set_path(path) }
files = ->(dir) { g = group(pr, dir); Dir.children(dir).sort.select { |f| f.end_with?('.swift') }.map { |f| g.new_file(f) } }
core = files.('OfferCore'); shared = files.('Shared'); cast = files.('Broadcast'); widget = files.('OfferWidget')
patterns = group(pr, 'Shared').new_file('../../engine/shared/patterns.json')
%w[Broadcast/Info.plist Broadcast/Broadcast.entitlements OfferWidget/Info.plist].each { |f| pr.main_group.find_subpath(File.dirname(f)).new_file(File.basename(f)) }
rg = pr.main_group.find_subpath('Runner')
mine = %w[HudWindow.swift ShiftManager.swift NativeBridge.swift].map { |f| rg.new_file(f) }
rg.new_file('Runner.entitlements')
privacy = rg.new_file('PrivacyInfo.xcprivacy')
strings = rg.new_variant_group('InfoPlist.strings')
%w[en tr es].each { |l| strings.new_file("#{l}.lproj/InfoPlist.strings").name = l; pr.root_object.known_regions |= [l] }
runner.add_file_references(core + shared + mine)
runner.add_resources([patterns, privacy, strings])
gen = pr.files.find { |f| f.path&.end_with?('Generated.xcconfig') } || pr.main_group.find_subpath('Flutter').new_file('Flutter/Generated.xcconfig')
mk = lambda do |name, id, sources, plist, ent|
  t = pr.new_target(:app_extension, name, :ios, IOS, nil, :swift)
  t.add_file_references(sources)
  # Şablon yalnız Debug/Release açar; Flutter'ın Profile yapılandırması da gerekir.
  unless t.build_configurations.any? { |c| c.name == 'Profile' }
    c = pr.new(Xcodeproj::Project::Object::XCBuildConfiguration); c.name = 'Profile'
    c.build_settings = t.build_configurations.find { |x| x.name == 'Release' }.build_settings.dup
    t.build_configuration_list.build_configurations << c
  end
  t.build_configurations.each do |c|
    c.base_configuration_reference = gen
    c.build_settings.merge!('PRODUCT_BUNDLE_IDENTIFIER' => id, 'INFOPLIST_FILE' => plist, 'GENERATE_INFOPLIST_FILE' => 'YES', 'SWIFT_VERSION' => '5.0',
      'IPHONEOS_DEPLOYMENT_TARGET' => IOS, 'DEVELOPMENT_TEAM' => TEAM, 'CODE_SIGN_STYLE' => 'Automatic', 'TARGETED_DEVICE_FAMILY' => '1,2', 'SKIP_INSTALL' => 'YES',
      'PRODUCT_NAME' => '$(TARGET_NAME)', 'APPLICATION_EXTENSION_API_ONLY' => 'YES', 'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks'])
    c.build_settings['CODE_SIGN_ENTITLEMENTS'] = ent if ent
    c.build_settings['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = 'DEBUG' if c.name == 'Debug'
    c.build_settings['SWIFT_OPTIMIZATION_LEVEL'] = c.name == 'Debug' ? '-Onone' : '-O'
  end
  runner.add_dependency(t)
  t
end
bid = 'com.onaysoft.greenfare'
b = mk.('Broadcast', "#{bid}.broadcast", cast + core + shared.reject { |f| f.path == 'ShiftAttributes.swift' }, 'Broadcast/Info.plist', 'Broadcast/Broadcast.entitlements')
b.add_resources([patterns])
w = mk.('OfferWidget', "#{bid}.widget", widget + shared.select { |f| f.path == 'ShiftAttributes.swift' }, 'OfferWidget/Info.plist', nil)
embed = runner.new_copy_files_build_phase('Embed App Extensions'); embed.symbol_dst_subfolder_spec = :plug_ins
[b, w].each { |t| embed.add_file_reference(t.product_reference).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] } }
# "Thin Binary" gömme aşamasından önce çalışırsa Xcode bağımlılık döngüsü bulur.
thin = runner.build_phases.find { |p| p.respond_to?(:name) && p.name == 'Thin Binary' }
runner.build_phases.delete(embed); runner.build_phases.insert(runner.build_phases.index(thin), embed)
runner.build_configurations.each do |c|
  c.build_settings.merge!('CODE_SIGN_ENTITLEMENTS' => 'Runner/Runner.entitlements', 'DEVELOPMENT_TEAM' => TEAM, 'CODE_SIGN_STYLE' => 'Automatic', 'IPHONEOS_DEPLOYMENT_TARGET' => IOS, 'PRODUCT_BUNDLE_IDENTIFIER' => bid)
end
pr.build_configurations.each { |c| c.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = IOS }
pr.save
