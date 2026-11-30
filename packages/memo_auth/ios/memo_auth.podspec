Pod::Spec.new do |s|
  s.name             = 'memo_auth'
  s.version          = '1.0.0'
  s.summary          = 'Carrier authentication and Alipay sign-in for ViiTorCam.'
  s.description      = 'Carrier authentication and Alipay sign-in for ViiTorCam.'
  s.homepage         = 'https://viitor.memo'
  s.license          = { :type => 'MIT' }
  s.author           = { 'ViiTor' => 'memo@viitor.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '15.0'
  s.static_framework = true
  # 真机 vendored；模拟器 OTHER_LDFLAGS 由 ios/Podfile post_install 剔除。
  s.vendored_frameworks = 'Frameworks/AlicomFusionAuth.framework', 'Frameworks/AFServiceSDK.framework'
  s.frameworks = 'AuthenticationServices', 'UIKit', 'Foundation', 'Security', 'CoreTelephony', 'Network', 'CFNetwork', 'SystemConfiguration'
  s.libraries = 'c++', 'z', 'resolv'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386',
    'OTHER_LDFLAGS' => '-ObjC',
  }
  s.swift_version = '5.0'
end
