#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html
#
Pod::Spec.new do |s|
  s.name             = 'fiskindal_tts'
  s.version          = '4.2.5'
  s.summary          = 'A flutter text to speech plugin.'
  s.description      = <<-DESC
A flutter text to speech plugin
                       DESC
  s.homepage         = 'https://fiskindal.com'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Mehmet Fiskindal' => 'https://fiskindal.com' }
  s.source           = { :path => '.' }
  s.source_files = 'Classes/**/*'
  s.public_header_files = 'Classes/**/*.h'
  s.resource_bundles = { 'fiskindal_tts_privacy' => ['Resources/PrivacyInfo.xcprivacy'] }
  s.dependency 'Flutter'
  s.ios.deployment_target = '12.0'
  s.swift_version = '5.0'
  s.static_framework = true

  s.test_spec 'Tests' do |test_spec|
    test_spec.source_files = 'Tests/**/*'
  end
end

