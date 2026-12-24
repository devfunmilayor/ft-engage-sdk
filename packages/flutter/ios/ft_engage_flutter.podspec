Pod::Spec.new do |s|
  s.name             = 'ft_engage_flutter'
  s.version          = File.read(File.join(__dir__, '..', 'pubspec.yaml'))[/^version:\s*(\S+)/, 1]
  s.summary          = 'FT.Engage for Flutter: reads the Apple Search Ads install token.'
  s.homepage         = 'https://github.com/devfunmilayor/ft-engage-sdk'
  s.license          = { :file => '../LICENSE' }
  s.authors          = 'FT.Engage'
  s.source           = { :path => '.' }
  s.source_files     = 'ft_engage_flutter/Sources/ft_engage_flutter/**/*.swift'
  s.resource_bundles = { 'ft_engage_flutter_privacy' => ['ft_engage_flutter/Sources/ft_engage_flutter/PrivacyInfo.xcprivacy'] }
  s.dependency 'Flutter'
  s.platform         = :ios, '13.0'
  s.weak_frameworks  = 'AdServices'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version    = '5.0'
end
