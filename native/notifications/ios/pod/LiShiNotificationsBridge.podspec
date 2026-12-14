Pod::Spec.new do |s|
  # Not "LiShiNotifications": that is the Godot xcframework (libLiShiNotifications.a), which only
  # calls lishi_notif_*. Keeping a separate pod name prevents ld from resolving against the stub archive.
  s.name             = 'LiShiNotificationsBridge'
  s.version          = '1.0.0'
  s.summary          = 'Local notifications bridge used by the LiShiNotifications Godot iOS plugin.'
  s.description      = 'Swift UNUserNotificationCenter bridge exposed as C functions (lishi_notif_*) to the Godot glue in ios/plugins/LiShiNotifications.'
  s.homepage         = 'https://mahjong.bylishi.com/'
  s.license          = { :type => 'Proprietary', :text => 'Part of LiShi Mahjong.' }
  s.author           = 'LiShi Mahjong'
  s.source           = { :path => '.' }
  s.platform         = :ios, '15.0'
  s.swift_version    = '5.0'
  s.source_files     = 'Sources/**/*.swift'
  s.frameworks       = 'UserNotifications', 'Foundation'
  s.static_framework = true
end
