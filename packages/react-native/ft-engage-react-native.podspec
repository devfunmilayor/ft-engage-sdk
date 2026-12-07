require "json"

package = JSON.parse(File.read(File.join(__dir__, "package.json")))

Pod::Spec.new do |s|
  s.name         = "ft-engage-react-native"
  s.version      = package["version"]
  s.summary      = "Masked screen capture for FT.Engage replay in React Native."
  s.homepage     = "https://github.com/devfunmilayor/ft-engage-sdk"
  s.license      = package["license"]
  s.authors      = "FT.Engage"
  s.platforms    = { :ios => "14.0" }
  s.source       = { :git => "https://github.com/devfunmilayor/ft-engage-sdk.git", :tag => "v#{s.version}" }
  s.source_files = "ios/**/*.{h,m,swift}"
  s.swift_version = "5.9"
  s.frameworks   = "Vision", "DeviceCheck", "CryptoKit"
  s.weak_frameworks = "AdServices"
  s.dependency "React-Core"
end
