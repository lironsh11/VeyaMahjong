# Prepares a Godot-exported iOS Xcode project for CocoaPods and localized Info.plist strings.
# Run by prepare_xcode_project.sh (uses the xcodeproj gem that ships with CocoaPods).
#
#   ruby prepare_xcode_project.rb <export_dir> <repo_root>
#
# 1. Prefixes $(inherited) to the app target's build settings that CocoaPods appends to (Godot
#    sets OTHER_LDFLAGS etc. directly, which would otherwise hide the Pods' libraries).
# 2. Adds <lang>.lproj/InfoPlist.strings (localized NSUserTrackingUsageDescription) from
#    native/levelplay/ios/InfoPlist as a localized resource. Godot itself only writes
#    InfoPlist.strings when the project uses Godot translations, which this game does not; if it
#    ever does, our lines are appended to Godot's files instead.
# 3. Shares a scheme for the app target so `xcodebuild -scheme` works from the command line.
# 4. Writes the Podfile.

require 'fileutils'
require 'xcodeproj'

export_dir = File.expand_path(ARGV[0] || abort('usage: prepare_xcode_project.rb <export_dir> <repo_root>'))
repo_root = File.expand_path(ARGV[1] || abort('usage: prepare_xcode_project.rb <export_dir> <repo_root>'))

proj_path = Dir[File.join(export_dir, '*.xcodeproj')].first || abort("No .xcodeproj in #{export_dir}")
project = Xcodeproj::Project.open(proj_path)
target = project.native_targets.find { |t| t.product_type == 'com.apple.product-type.application' } ||
         abort('No application target in the exported project')
puts "[prepare] project #{File.basename(proj_path)}, target #{target.name}"

# --- 1. $(inherited) ------------------------------------------------------------------------
INHERITED_KEYS = %w[
  OTHER_LDFLAGS FRAMEWORK_SEARCH_PATHS LIBRARY_SEARCH_PATHS HEADER_SEARCH_PATHS
  GCC_PREPROCESSOR_DEFINITIONS OTHER_SWIFT_FLAGS LD_RUNPATH_SEARCH_PATHS OTHER_CFLAGS
  SWIFT_INCLUDE_PATHS
].freeze

target.build_configurations.each do |config|
  INHERITED_KEYS.each do |key|
    value = config.build_settings[key]
    next if value.nil?
    if value.is_a?(Array)
      config.build_settings[key] = ['$(inherited)'] + value unless value.include?('$(inherited)')
    elsif !value.to_s.include?('$(inherited)')
      config.build_settings[key] = "$(inherited) #{value}"
    end
  end

end

# Godot's iOS export sets "FRAMEWORK_SEARCH_PATHS[arch=*]" = ("$(PROJECT_DIR)/**") on the
# project configs and LIBRARY_SEARCH_PATHS = ("$(inherited)", "$(PROJECT_DIR)/**") on target
# configs. When Pods/ lives inside the export dir, Xcode expands /** into
# Pods/**/*.xcframework/ios-arm64 before XCFrameworkIntermediates, breaking arm64 simulator
# links. ProcessXCFramework already copies Godot/plugin libs to $(BUILT_PRODUCTS_DIR).
if ENV['LISHI_SIMULATOR_ARM64'].to_s == '1'
  (project.build_configurations + target.build_configurations).each do |config|
    config.build_settings.keys.grep(/\A(FRAMEWORK_SEARCH_PATHS|LIBRARY_SEARCH_PATHS)(\[.*\])?\z/).each do |key|
      value = config.build_settings[key]
      next if value.nil?
      items = value.is_a?(Array) ? value : value.to_s.split(/\s+/)
      remaining = items.reject do |item|
        clean = item.gsub(/\A"|"\z/, '')
        clean == '$(inherited)' || clean =~ /\A(\.|\*\*|(\.|\$\((SRCROOT|PROJECT_DIR)\))\/\*\*)\z/
      end
      if key.include?('[') && remaining.empty?
        puts "[prepare] #{config.name}: deleted #{key} (was #{items.inspect})"
        config.build_settings.delete(key)
      else
        rewritten = (['$(inherited)'] + remaining).uniq
        puts "[prepare] #{config.name} #{key}: #{items.inspect} -> #{rewritten.inspect}"
        config.build_settings[key] = value.is_a?(Array) ? rewritten : rewritten.join(' ')
      end
    end
  end
end

# --- 2. localized InfoPlist.strings ---------------------------------------------------------
strings_root = File.join(repo_root, 'native/levelplay/ios/InfoPlist')
languages = Dir[File.join(strings_root, '*.lproj')].map { |d| File.basename(d, '.lproj') }.sort

variant = project.main_group.recursive_children.find do |c|
  c.isa == 'PBXVariantGroup' && c.display_name == 'InfoPlist.strings'
end
if variant.nil?
  variant = project.main_group.new_variant_group('InfoPlist.strings')
  target.resources_build_phase.add_file_reference(variant, true)
end
# The variant group sits in a path-less "Supporting Files" group under the
# LiShiMahjong resource folder. real_path is that folder; dirname would strip
# it and Xcode would look for <lang>.lproj one directory too high.
resource_dir = variant.real_path.to_s
app_resource_dir = File.join(export_dir, target.name)

def write_info_plist_strings(dest, source_text)
  FileUtils.mkdir_p(File.dirname(dest))
  if File.exist?(dest)
    existing = File.read(dest, encoding: 'UTF-8')
    return if existing.include?('NSUserTrackingUsageDescription')
    File.write(dest, "#{existing.rstrip}\n#{source_text}", encoding: 'UTF-8')
  else
    File.write(dest, source_text, encoding: 'UTF-8')
  end
  puts "[prepare] wrote #{dest}"
end

languages.each do |lang|
  source = File.join(strings_root, "#{lang}.lproj", 'InfoPlist.strings')
  relative = "#{lang}.lproj/InfoPlist.strings"
  ours = File.read(source, encoding: 'UTF-8')
  # Godot's archive copies from <target>/<lang>.lproj. Write both that path and
  # the variant group's resolved path (they match when the group is set up).
  [File.join(app_resource_dir, relative), File.join(resource_dir, relative)].uniq.each do |dest|
    write_info_plist_strings(dest, ours)
  end
  unless variant.children.any? { |f| f.path == relative || f.name == lang }
    ref = variant.new_reference(relative)
    ref.name = lang
    ref.path = relative
    ref.source_tree = '<group>'
    ref.last_known_file_type = 'text.plist.strings'
  end
end
missing = languages.reject { |lang| File.exist?(File.join(app_resource_dir, "#{lang}.lproj", 'InfoPlist.strings')) }
abort("[prepare] InfoPlist.strings missing: #{missing.join(', ')} under #{app_resource_dir}") unless missing.empty?
project.root_object.known_regions = (project.root_object.known_regions + languages + ['Base']).uniq
puts "[prepare] InfoPlist.strings for #{languages.join(', ')}"

project.save

# --- 3. shared scheme -----------------------------------------------------------------------
scheme_path = File.join(Xcodeproj::XCScheme.shared_data_dir(proj_path), "#{target.name}.xcscheme")
unless File.exist?(scheme_path)
  scheme = Xcodeproj::XCScheme.new
  scheme.configure_with_targets(target, nil, launch_target: true)
  scheme.save_as(proj_path, target.name, true)
  puts "[prepare] shared scheme #{target.name}"
end

# --- 4. Podfile -----------------------------------------------------------------------------
# LISHI_APPETIZE_STUB_ADS=1: no IronSource / Meta (they lack x86_64 simulator slices). Used by
# the Appetize pipeline so the stock Godot x86_64 simulator template can still link.
stub_ads = ENV['LISHI_APPETIZE_STUB_ADS'].to_s == '1'
# Optional escape hatch. The arm64 Appetize build keeps Meta and instead drops the
# device slice from the simulator framework search path (prepare_xcode_project.sh).
skip_meta = ENV['LISHI_APPETIZE_SKIP_META'].to_s == '1'
levelplay_pod = File.join(repo_root, stub_ads ? 'native/levelplay/ios/pod-stub' : 'native/levelplay/ios/pod')
meta_line = if stub_ads
  '    # Meta / IronSource / Unity Ads omitted (Appetize stub ads).'
elsif skip_meta
  '    # Meta omitted: FBAudienceNetwork has no iOS Simulator slice.'
else
  "    pod 'IronSourceFacebookAdapter', '~> 5.5'"
end
unity_line = if stub_ads
  '    # Unity Ads omitted (Appetize stub ads).'
else
  "    pod 'IronSourceUnityAdsAdapter', '5.9.0.0'"
end

podfile = <<~RUBY
  # Generated by native/levelplay/ios/scripts/prepare_xcode_project.rb - do not edit by hand.
  # Appetize stub ads: #{stub_ads}
  platform :ios, '15.0'
  project '#{File.basename(proj_path)}'
  install! 'cocoapods', :warn_for_unused_master_specs_repo => false

  target '#{target.name}' do
    # LevelPlay (IronSourceSDK 9.x) + ATT bridge for the LevelPlayBanner plugin.
    pod 'LiShiLevelPlay', :path => '#{levelplay_pod}'
#{meta_line}
#{unity_line}
    # StoreKit 2 bridge. Pod name must stay LiShiStoreKitBridge: the Godot
    # plugin already ships LiShiStoreKit.xcframework.
    pod 'LiShiStoreKitBridge', :path => '#{File.join(repo_root, 'native/storekit/ios/pod')}'
    # Local notifications bridge for LiShiNotifications.xcframework.
    pod 'LiShiNotificationsBridge', :path => '#{File.join(repo_root, 'native/notifications/ios/pod')}'
  end

  post_install do |installer|
    installer.pods_project.targets.each do |t|
      t.build_configurations.each do |c|
        c.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
      end
    end
  end
RUBY
File.write(File.join(export_dir, 'Podfile'), podfile)
puts "[prepare] Podfile written (stub_ads=#{stub_ads} skip_meta=#{skip_meta})"
