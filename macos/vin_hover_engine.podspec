Pod::Spec.new do |s|
  s.name             = 'vin_hover_engine'
  s.version          = '0.0.1'
  s.summary          = 'The macOS side of the vin_hover_engine Flutter plugin.'
  s.homepage         = 'https://github.com/playboi007/vin_hover_engine'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.author           = 'playboi007'
  s.source           = { :path => '.' }
  s.source_files     = 'vin_hover_engine/Sources/vin_hover_engine/**/*'
  s.dependency 'FlutterMacOS'
  s.platform = :osx, '10.15'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
